{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Make activation use "$testRoot/etc" instead of the machine's /etc.
  # "$systemConfig/etc" already points into the test directory; leave it unchanged.
  activation = pkgs.writeText "etc-test-activation" (
    lib.replaceStrings [ "$systemConfig/etc" "/etc" ] [ "$systemConfig/etc" "$testRoot/etc" ]
      config.system.activationScripts.etc.text
  );
in
{
  test = ''
    export testRoot="$TMPDIR/etc-test"
    export systemConfig="$testRoot/generation"
    mkdir -p "$systemConfig/etc/nut" "$testRoot/etc/nut" "$testRoot/secrets"
    ln -s "$testRoot/secrets/upsmon.conf" "$systemConfig/etc/nut/upsmon.conf"

    activate() {
      ${pkgs.bash}/bin/bash -e ${activation}
    }

    assertConfiguredLink() {
      test -L "$testRoot/etc/nut/upsmon.conf"
      test "$(readlink "$testRoot/etc/nut/upsmon.conf")" = "$testRoot/etc/static/nut/upsmon.conf"
    }

    # Boot activation may run before a service installs its runtime secrets.
    activate
    assertConfiguredLink
    test ! -e "$testRoot/etc/nut/upsmon.conf"

    activate
    assertConfiguredLink

    printf 'test secret\n' > "$testRoot/secrets/upsmon.conf"
    activate
    assertConfiguredLink
    test "$(cat "$testRoot/etc/nut/upsmon.conf")" = "test secret"

    rm "$testRoot/secrets/upsmon.conf"
    activate
    assertConfiguredLink

    # Removing the configuration entry makes the link stale.
    rm "$systemConfig/etc/nut/upsmon.conf"
    activate
    test ! -L "$testRoot/etc/nut/upsmon.conf"
  '';
}
