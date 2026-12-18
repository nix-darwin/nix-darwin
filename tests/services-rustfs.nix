{ config, lib, pkgs, ... }:

let
  rustfs = pkgs.runCommand "rustfs-0.0.0" { meta.mainProgram = "rustfs"; } "mkdir -p $out/bin";
in

{
  system.primaryUser = "test-rustfs-user";

  services.rustfs.enable = true;
  services.rustfs.package = rustfs;
  services.rustfs.environmentFile = "/run/secrets/rustfs.env";
  services.rustfs.settings = {
    RUSTFS_CONSOLE_ENABLE = "true";
    RUSTFS_ADDRESS = ":9000";
    RUSTFS_OBS_LOG_KEEP_FILES = 3;
  };

  test = ''
    plist=${config.out}/user/Library/LaunchAgents/org.nixos.rustfs.plist

    echo >&2 "checking rustfs service in ~/Library/LaunchAgents"
    grep "org.nixos.rustfs" $plist

    echo >&2 "checking environment variables"
    grep -A1 "<key>RUSTFS_VOLUMES</key>" $plist | grep "<string>/var/lib/rustfs</string>"
    grep -A1 "<key>RUSTFS_CONSOLE_ENABLE</key>" $plist | grep "<string>true</string>"
    grep -A1 "<key>RUSTFS_ADDRESS</key>" $plist | grep "<string>:9000</string>"
    grep -A1 "<key>RUSTFS_OBS_LOG_KEEP_FILES</key>" $plist | grep "<string>3</string>"

    echo >&2 "checking start script"
    script=$(grep -o '/nix/store/[a-z0-9]*-rustfs-start' $plist)
    grep "/run/secrets/rustfs.env" $script
    grep "exec ${rustfs}/bin/rustfs" $script
  '';
}
