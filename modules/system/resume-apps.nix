{ config, lib, ... }:

let
  cfg = config.system.resumeApps;
in

{
  options.system.resumeApps.enable = lib.mkOption {
    type = lib.types.nullOr lib.types.bool;
    default = null;
    example = false;
    description = ''
      Whether to reopen apps when logging back in after a logout, restart,
      or shutdown. This sets `NSGlobalDomain.ApplePersistence` and
      `com.apple.loginwindow.TALLogoutSavesState`, which macOS uses to
      decide whether to save and reopen apps.

      Applies to {option}`system.primaryUser`. When null, this option leaves
      the preferences unmanaged. The macOS default is true.
      The user can change this setting in the logout, restart, and shutdown
      dialogs after activation.
    '';
  };

  config = lib.mkIf (cfg.enable != null) {
    system = {
      requiresPrimaryUser = [ "system.resumeApps.enable" ];
      defaults.CustomUserPreferences."NSGlobalDomain".ApplePersistence = cfg.enable;
      defaults.CustomUserPreferences."com.apple.loginwindow".TALLogoutSavesState = cfg.enable;
    };
  };
}
