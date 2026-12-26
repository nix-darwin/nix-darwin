{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.system) openAtLogin primaryUser;
  inherit (config) homebrew;
  casks = lib.optionals homebrew.enable (
    lib.catAttrs "name" (lib.filter (c: c.openAtLogin) homebrew.casks)
  );
  enabled = primaryUser != null && (openAtLogin != [ ] || casks != [ ]);
  user = lib.escapeShellArg (if enabled then primaryUser else "");

  listItems = pkgs.writeShellScript "list-login-items" ''
    set -eo pipefail
    paths=(${lib.escapeShellArgs openAtLogin})
    ${lib.optionalString (casks != [ ]) ''
      apps=$(sudo --user=${lib.escapeShellArg homebrew.user} --set-home -- \
        ${lib.escapeShellArg homebrew.prefix}/bin/brew info --cask --json=v2 -- ${lib.escapeShellArgs casks} |
        ${pkgs.jq}/bin/jq -er --arg mode "$1" '
          .casks[] | [.artifacts[] | select(.app) | .target] as $apps |
          if (.installed or $mode == "-m") and ($apps | length == 1) and ($apps[0] // "" | endswith(".app"))
          then $apps[0] else error("Expected one app for \(.token). Use system.openAtLogin instead.") end')
      mapfile -O "''${#paths[@]}" -t paths <<< "$apps"
    ''}
    realpath "$1" -- "''${paths[@]}" | sort -u
  '';
in
{
  meta.maintainers = [ lib.maintainers.scriptogre or "scriptogre" ];

  options.system.openAtLogin = lib.mkOption {
    type = lib.types.listOf lib.types.path;
    default = [ ];
    example = [ "/System/Applications/Calendar.app" ];
    description = ''
      Paths to open when {option}`system.primaryUser` logs in.
      Removing a path removes it from Open at Login, even if originally added manually.
      Activation requires a logged-in user and permission to control System Events.
    '';
  };

  config = {
    system.requiresPrimaryUser =
      lib.optional (openAtLogin != [ ]) "system.openAtLogin"
      ++ lib.optional (casks != [ ]) "homebrew.casks.*.openAtLogin";

    system.systemBuilderCommands = lib.mkIf enabled ''
      ln -s ${listItems} "$out/user/login-items-"${user}
    '';

    # Read old paths before Homebrew moves or removes applications.
    system.activationScripts.previousLoginItems.text = ''
      oldUser=
      oldItems=
      for file in /run/current-system/user/login-items-*; do
        [[ -x "$file" ]] || continue
        oldUser=''${file##*/login-items-}
        oldItems=$("$file" -m)
      done
    '';

    system.activationScripts.loginItems.text = ''
      updateLoginItems() {
        local uid
        uid=$(id -u -- "$1")
        if ! launchctl print "gui/$uid" >/dev/null 2>&1; then
          echo "Cannot manage login items while $1 is logged out" >&2
          [[ -z "$2" || "$2" == "$3" ]] || return 1
          return 0
        fi
        launchctl asuser "$uid" sudo --user="$1" --set-home -- osascript - "$2" "$3" <<'APPLESCRIPT'
      on run {oldPaths, newPaths}
        set wanted to paragraphs of newPaths
        tell application "System Events"
          set existing to path of every login item
          repeat with p in wanted
            if p is not in existing then make login item at end with properties {path:p as text, hidden:false}
          end repeat
          repeat with p in paragraphs of oldPaths
            if p is not in wanted and p is in existing then delete first login item whose path is (p as text)
          end repeat
        end tell
      end run
      APPLESCRIPT
      }

      newUser=${user}
      ${lib.optionalString enabled "newItems=$(${listItems} -e)"}
      if [[ -n "$oldUser" && "$oldUser" != "$newUser" ]]; then
        updateLoginItems "$oldUser" "$oldItems" ""
        oldItems=
      fi
      ${lib.optionalString enabled ''updateLoginItems "$newUser" "$oldItems" "$newItems"''}
    '';
  };
}
