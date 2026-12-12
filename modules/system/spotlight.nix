{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.system.spotlight;

  jq = lib.getExe pkgs.jq;

  plist = "/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist";

  # `/run/current-system` still points at the previous generation while
  # `activate` runs; it is switched over at the very end.
  oldList = "/run/current-system/spotlight-exclusions.json";
  newList = "$systemConfig/spotlight-exclusions.json";

  # Whether this activation has anything to add or remove.
  hasWork = "{ [[ $(${jq} length ${newList}) -gt 0 ]] || { [[ -e ${oldList} ]] && [[ $(${jq} length ${oldList}) -gt 0 ]]; }; }";
in

{
  options = {
    system.spotlight.exclusions = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "/.*");
      default = [ ];
      example = [
        "/Users/alice/Library/Caches"
        "/Users/alice/Library/Application Support/MobileSync/Backup"
      ];
      description = ''
        Absolute paths that Spotlight should not index, as listed under
        System Settings > Spotlight > Search Privacy.

        Paths added in System Settings are left alone. A path removed from
        this option is removed from the list on the next activation, even if
        it was also added in System Settings.

        The list is stored in
        {file}`${plist}`,
        which is undocumented and can only be changed by a process with Full
        Disk Access. Activation is aborted if `darwin-rebuild` does not have it.
        Spotlight is restarted after the list changes.
      '';
    };
  };

  config = {
    system.systemBuilderCommands = ''
      echo ${lib.escapeShellArg (builtins.toJSON cfg.exclusions)} > $out/spotlight-exclusions.json
    '';

    system.checks.text = lib.mkAfter ''
      if ${hasWork}; then
        if ! /usr/bin/plutil -p ${plist} &> /dev/null; then
          printf >&2 '\e[1;31merror: cannot read the Spotlight configuration, aborting activation\e[0m\n'
          printf >&2 '`system.spotlight.exclusions` needs `darwin-rebuild` to run with Full Disk Access.\n'
          printf >&2 '\n'
          printf >&2 'Grant Full Disk Access to your terminal emulator in\n'
          printf >&2 'System Settings > Privacy & Security > Full Disk Access.\n'
          printf >&2 '\n'
          printf >&2 'Over SSH, enable "Allow full disk access for remote users" in\n'
          printf >&2 'System Settings > General > Sharing > Remote Login (the i icon).\n'
          exit 1
        fi
      fi
    '';

    system.activationScripts.spotlight.text = ''
      if ${hasWork}; then
        echo "configuring Spotlight exclusions..." >&2

        current=$(/usr/bin/plutil -extract Exclusions json -o - ${plist} 2> /dev/null || echo '[]')
        current=$(${jq} -c . <<< "$current")

        # Drop what the previous generation managed and this one does not,
        # then append what is missing.
        updated=$(${jq} -c \
          --slurpfile old <(cat ${oldList} 2> /dev/null || echo '[]') \
          --slurpfile new ${newList} \
          '(. - ($old[0] - $new[0])) + ($new[0] - .)' <<< "$current")

        if [[ "$updated" != "$current" ]]; then
          ${jq} -rn --argjson cur "$current" --argjson upd "$updated" \
            '(($upd - $cur)[] | "excluding \(.) from Spotlight"),
             (($cur - $upd)[] | "no longer excluding \(.) from Spotlight")' >&2

          /usr/bin/plutil -replace Exclusions -json "$updated" ${plist}

          # mds reads the list only at startup; launchd restarts it.
          killall mds &> /dev/null || true
        fi
      fi
    '';
  };
}
