{ config, extendModules, ... }:

let
  configure = import ../modules/nix/store-fsevents.nix;
  legacy = extendModules {
    modules = [ { system.stateVersion = 7; } ];
  };
in
{
  test =
    assert legacy.config.nix.disableStoreFSEvents == null;
    assert config.nix.disableStoreFSEvents;
    ''
      mkdir .fseventsd
      touch .fseventsd/no_log

      ${configure true}
      test -f .fseventsd/ignore
      test ! -e .fseventsd/no_log

      ${configure false}
      test ! -e .fseventsd/ignore
      test ! -e .fseventsd/no_log

      touch .fseventsd/ignore .fseventsd/no_log
      ${configure false}
      test ! -e .fseventsd/ignore
      test -f .fseventsd/no_log
    '';
}
