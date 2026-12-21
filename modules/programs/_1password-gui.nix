{
  config,
  pkgs,
  lib,
  ...
}:

let
  cfg = config.programs._1password-gui;
in
{
  options = {
    programs._1password-gui = {
      enable = lib.mkEnableOption "the 1Password GUI application";

      package = lib.mkPackageOption pkgs "1Password GUI" {
        default = [ "_1password-gui" ];
      };
    };
  };

  config = lib.mkIf cfg.enable {
    # Based on https://github.com/reckenrode/nixos-configs/blob/22b8357fc6ffbd0df5ce50dc417c23a807a268a2/modules/by-name/1p/1password/darwin-module.nix
    system.activationScripts.applications.text = lib.mkAfter ''
      install -o root -g wheel -m0555 -d "/Applications/1Password.app"

      ${config.system.build.copyApplications} \
        ${cfg.package}/Applications/1Password.app/ /Applications/1Password.app
    '';
  };
}
