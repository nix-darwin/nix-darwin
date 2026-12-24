{
  config,
  lib,
  pkgs,
  ...
}:

{
  config = {
    system.checks.text = lib.mkAfter ''
      ensureAppManagement() {
        for appBundle in /Applications/Nix\ Apps/*.app; do
          if [[ -d "$appBundle" ]]; then
            if ! touch "$appBundle/.DS_Store" &> /dev/null; then
              return 1
            fi
          fi
        done

        return 0
      }

      if ! ensureAppManagement; then
        if [[ "$(launchctl managername)" != Aqua ]]; then
          # It is possible to grant the App Management permission to `sshd-keygen-wrapper`, however
          # there are many pitfalls like requiring the primary user to grant the permission and to
          # be logged in when `darwin-rebuild` is run over SSH and it will still fail sometimes...
          printf >&2 '\e[1;31merror: permission denied when trying to update apps over SSH, aborting activation\e[0m\n'
          printf >&2 'Apps could not be updated as `darwin-rebuild` requires Full Disk Access to work over SSH.\n'
          printf >&2 'You can either:\n'
          printf >&2 '\n'
          printf >&2 '  grant Full Disk Access to all programs run over SSH\n'
          printf >&2 '\n'
          printf >&2 'or\n'
          printf >&2 '\n'
          printf >&2 '  run `darwin-rebuild` in a graphical session.\n'
          printf >&2 '\n'
          printf >&2 'The option "Allow full disk access for remote users" can be found by\n'
          printf >&2 'navigating to System Settings > General > Sharing > Remote Login\n'
          printf >&2 'and then pressing on the i icon next to the switch.\n'
          exit 1
        else
          # The TCC service required to modify notarised app bundles is `kTCCServiceSystemPolicyAppBundles`
          # and we can reset it to ensure the user gets another prompt
          tccutil reset SystemPolicyAppBundles > /dev/null

          if ! ensureAppManagement; then
            printf >&2 '\e[1;31merror: permission denied when trying to update apps, aborting activation\e[0m\n'
            printf >&2 '`darwin-rebuild` requires permission to update your apps, please accept the notification\n'
            printf >&2 'and grant the permission for your terminal emulator in System Settings.\n'
            printf >&2 '\n'
            printf >&2 'If you did not get a notification, you can navigate to System Settings > Privacy & Security > App Management.\n'
            exit 1
          fi
        fi
      fi
    '';

    system.build.applications = pkgs.buildEnv {
      name = "system-applications";
      paths = config.environment.systemPackages;
      pathsToLink = [ "/Applications" ];
    };

    system.build.copyApplications = pkgs.writeShellScript "copy-applications" ''
      set -eu

      source=$1
      destination=$2

      rsyncFlags=(
        # Nix normalizes store mtimes, so rsync's default check can miss changes
        # to same-size files. Checksums cost an extra read but catch them.
        --checksum

        # Follow links outside the copied tree so store bundles become real
        # directories. The nixpkgs setup hook make-symlinks-relative.sh makes
        # links within an output relative, so rsync preserves those that stay
        # inside the bundle.
        --copy-unsafe-links

        --archive
        # Let LaunchServices detect upgrades by the new executable's mtime.
        --no-times
        --delete
        --chmod=-w
        --no-group
        --no-owner
      )

      ${lib.getExe pkgs.rsync} "''${rsyncFlags[@]}" "$source" "$destination"

      # LaunchServices detects upgrades by checking the modification dates of
      # the bundle and its executable. It skips the executable check if the
      # previously registered timestamp is at or before 2001-01-01 00:00:00 UTC.
      #
      # Nix sets mtime = 1 (1970-01-01 00:00:01 UTC) in the store. Earlier
      # activations preserved this timestamp because --archive implies --times.
      # --no-times prevents this on new copies but doesn't repair existing ones
      # when rsync skips unchanged files and directories.
      #
      # Touch affected bundles, including nested helpers, to force re-registration.
      # Touch their executables too so subsequent upgrades are detected.
      find "$destination" \
        \( -type d -name '*.app' \
           -o -type f -path '*.app/Contents/MacOS/*' -perm -100 \) \
        ! -newermt '1970-01-01 00:00:01 UTC' \
        -exec touch -hm {} +
    '';

    system.activationScripts.applications.text = ''
      # Set up applications.
      echo "setting up /Applications/Nix Apps..." >&2

      ourLink () {
        local link
        link=$(readlink "$1")
        [ -L "$1" ] && [ "''${link#*-}" = 'system-applications/Applications' ]
      }

      targetFolder='/Applications/Nix Apps'

      # Clean up old style symlink to nix store
      if [ -e "$targetFolder" ] && ourLink "$targetFolder"; then
        rm "$targetFolder"
      fi

      mkdir -p "$targetFolder"

      ${config.system.build.copyApplications} ${config.system.build.applications}/Applications/ "$targetFolder"
    '';
  };
}
