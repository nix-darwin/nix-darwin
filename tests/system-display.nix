{ config, pkgs, ... }:

{
  system.display.autoBrightness = false;

  test = ''
    echo checking display autoBrightness setting in /activate >&2
    grep "/bin/autobright-ctl 0" ${config.out}/activate
  '';
}
