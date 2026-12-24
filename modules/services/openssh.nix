{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.openssh;

  hostKeyOpts = {
    options = {
      type = lib.mkOption {
        type = lib.types.enum [
          "dsa"
          "ecdsa"
          "ed25519"
          "rsa"
          "mldsa44-ed25519"
        ];
        description = ''
          Key type passed to `ssh-keygen -t`.
        '';
      };

      path = lib.mkOption {
        type = lib.types.str;
        description = ''
          Path to the private key file.
        '';
      };

      bits = lib.mkOption {
        type = lib.types.nullOr lib.types.int;
        default = null;
        description = ''
          Key size in bits. If `null`, `ssh-keygen` uses the default
          for the given key type (RSA=3072, ECDSA=256, ED25519=fixed).
        '';
      };

      comment = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = ''
          Comment for the key, passed to `ssh-keygen -C`.

          Defaults to an empty string to match Apple's built-in host key
          generation and avoid leaking the hostname.
        '';
      };
    };
  };

  hostKeysConfig = lib.concatMapStringsSep "\n" (k: "HostKey ${k.path}") cfg.hostKeys;

  keygenScript = lib.concatMapStrings (
    k:
    let
      escapedPath = lib.escapeShellArg k.path;
    in
    ''
      if ! [[ -s ${escapedPath} ]]; then
        if ! [[ -L ${escapedPath} ]]; then
          rm -f ${escapedPath}
        fi

        keygenArgs=(
          -t ${lib.escapeShellArg k.type}
          ${lib.optionalString (k.bits != null) "-b ${toString k.bits}"}
          -C ${lib.escapeShellArg k.comment}
          -f ${escapedPath}
          -N ""
        )

        mkdir -p "$(dirname ${escapedPath})"
        chmod 0755 "$(dirname ${escapedPath})"
        ${lib.getExe' pkgs.openssh "ssh-keygen"} "''${keygenArgs[@]}"
      fi
    ''
  ) cfg.hostKeys;

  allowAllUsers = cfg.allowUsers == "all";
in
{
  options = {
    services.openssh = {
      enable = lib.mkOption {
        type = lib.types.nullOr lib.types.bool;
        default = null;
        description = ''
          Whether to enable Apple's built-in OpenSSH server.

          The default is null which means let macOS manage the OpenSSH server.
        '';
      };

      prependConfig = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = ''
          SSH server configuration loaded before macOS's
          {file}`100-macos.conf` and {option}`services.openssh.extraConfig`.
          Use this to override system defaults for options where
          {manpage}`sshd_config(5)` uses the first value it reads.
        '';
      };

      extraConfig = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = ''
          Extra SSH server configuration loaded after macOS's {file}`100-macos.conf`.
          NixOS appends this option to its generated {file}`sshd_config`.
          On nix-darwin, use {option}`services.openssh.prependConfig` for settings
          that need to take precedence over macOS defaults.
          See {manpage}`sshd_config(5)` for help.
        '';
      };

      hostKeys = lib.mkOption {
        type = lib.types.listOf (lib.types.submodule hostKeyOpts);
        default = [
          {
            type = "rsa";
            path = "/etc/ssh/ssh_host_rsa_key";
          }
          {
            type = "ecdsa";
            path = "/etc/ssh/ssh_host_ecdsa_key";
          }
          {
            type = "ed25519";
            path = "/etc/ssh/ssh_host_ed25519_key";
          }
        ];
        description = ''
          SSH host key declarations. Each entry specifies a key type and path.
          `HostKey` directives are written to the sshd configuration for each
          entry.

          The default matches the keys that macOS automatically generates.
        '';
      };

      allowUsers = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.either (lib.types.enum [ "all" ]) (lib.types.listOf lib.types.str)
        );
        default = null;
        description = ''
          List of users to allow SSH access for or "all" to allow access for
          all users.

          Note that this option only manipulates users that are given SSH
          access directly. macOS also supports giving such access to groups,
          and by default allows access to "Administrators" group (UNIX name
          `admin`).

          Defaults to `null` that lets the system manage this setting.

          `"all"` matches the default macOS behaviour when Remote Login is
          enabled.
        '';
      };
    };
  };

  config = {
    # We don't use `systemsetup -setremotelogin` as it requires Full Disk Access
    system.activationScripts.launchd.text = lib.mkIf (cfg.enable != null) (
      if cfg.enable then
        ''
          if [[ "$(systemsetup -getremotelogin | sed 's/Remote Login: //')" == "Off" ]]; then
            launchctl enable system/com.openssh.sshd
            launchctl bootstrap system /System/Library/LaunchDaemons/ssh.plist
          fi
        ''
      else
        ''
          if [[ "$(systemsetup -getremotelogin | sed 's/Remote Login: //')" == "On" ]]; then
            launchctl bootout system/com.openssh.sshd
            launchctl disable system/com.openssh.sshd
          fi
        ''
    );

    environment.etc."ssh/sshd_config.d/050-nix-darwin.conf" = lib.mkIf (cfg.prependConfig != "") {
      text = cfg.prependConfig;
    };

    environment.etc."ssh/sshd_config.d/099-host-keys.conf" = lib.mkIf (cfg.hostKeys != [ ]) {
      text = hostKeysConfig;
    };

    environment.etc."ssh/sshd_config.d/100-nix-darwin.conf".text = cfg.extraConfig;

    system.activationScripts.openssh.text = lib.mkIf (cfg.hostKeys != [ ]) keygenScript;

    # Rename com.apple.access_ssh group to com.apple.access_ssh-disabled to allow all users
    # and back to allow only a limited list of users.
    system.activationScripts.groups.text = lib.mkIf (cfg.allowUsers != null) (
      let
        groupName = "com.apple.access_ssh";
        fromGroup = rec {
          name = if allowAllUsers then groupName else groupName + "-disabled";
          path = lib.escapeShellArg "/Groups/${name}";
        };
        toGroup = rec {
          name = if allowAllUsers then groupName + "-disabled" else groupName;
          path = lib.escapeShellArg "/Groups/${name}";
        };
      in
      lib.mkBefore ''
        if ! dscl . -read ${toGroup.path} PrimaryGroupID 2> /dev/null; then
          echo "${if allowAllUsers then "enabling" else "disabling"} SSH access for all users" >&2
          # SSH access must be enabled for all users, check the back up group
          if ! dscl . -read ${fromGroup.path} PrimaryGroupID 2> /dev/null; then
            echo "neither ${toGroup.name} nor ${fromGroup.name} group found, don't know what to do" >&2
            exit 1
          fi
          if dscl . -read ${toGroup.path} > /dev/null 2> /dev/null; then
            echo "deleting stub ${toGroup.name} group" >&2
            dscl . -delete ${toGroup.path}
          fi
          dscl . -change ${fromGroup.path} RecordName ${fromGroup.name} ${toGroup.name}
        fi
      ''
    );

    users = lib.mkIf (cfg.allowUsers != null && !allowAllUsers) {
      groups."com.apple.access_ssh" = {
        gid = 399;
        members = cfg.allowUsers;
      };
      knownGroups = [ "com.apple.access_ssh" ];
    };
  };
}
