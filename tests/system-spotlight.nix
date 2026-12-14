{ config, ... }:

{
  system.spotlight.exclusions = [
    "/Users/test/Library/Caches"
    "/Users/test/Library/Application Support/MobileSync"
  ];

  test = ''
    echo checking managed Spotlight exclusions are recorded >&2
    grep -F '["/Users/test/Library/Caches","/Users/test/Library/Application Support/MobileSync"]' \
      ${config.out}/spotlight-exclusions.json

    echo checking Spotlight exclusions are applied in /activate >&2
    grep "configuring Spotlight exclusions" ${config.out}/activate
    grep "plutil -replace Exclusions -json" ${config.out}/activate
    grep "/run/current-system/spotlight-exclusions.json" ${config.out}/activate

    echo checking Full Disk Access is verified before activation >&2
    grep "cannot read the Spotlight configuration" ${config.out}/activate
  '';
}
