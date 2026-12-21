{ config, ... }:

let
  configure = import ../modules/nix/store-fsevents.nix;
in
{
  system.stateVersion = 7;

  test =
    assert config.nix.disableStoreFSEvents == null;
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
