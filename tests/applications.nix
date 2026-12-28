{ config, pkgs, ... }:

let
  app = pkgs.runCommand "example" { } ''
    main=$out/Example.app/Contents
    helper="$main/Frameworks/Example Helper.app/Contents"
    mkdir -p "$main/MacOS" "$helper/MacOS"
    touch "$main/MacOS/example" "$helper/MacOS/helper"
    chmod +x "$main/MacOS/example" "$helper/MacOS/helper"
  '';
in
{
  test = ''
    # Simulate an older installation whose contents are already up to date.
    sourceApp=${app}/Example.app
    cp -Rp "$sourceApp" Example.app
    helper="Example.app/Contents/Frameworks/Example Helper.app"

    ${config.system.build.copyApplications} "$sourceApp/" Example.app

    for path in Example.app Example.app/Contents/MacOS/example "$helper" "$helper/Contents/MacOS/helper"; do
      if [[ ! "$path" -nt "$sourceApp" ]]; then
        echo "Expected a fresh modification date on $path" >&2
        exit 1
      fi
    done

    # A subsequent activation must leave an unchanged helper alone.
    expected=$(date -u -d '2024-01-01' +%s)
    touch -d "@$expected" "$helper" "$helper/Contents/MacOS/helper"

    ${config.system.build.copyApplications} "$sourceApp/" Example.app

    for path in "$helper" "$helper/Contents/MacOS/helper"; do
      test "$(stat -c %Y "$path")" = "$expected"
    done
  '';
}
