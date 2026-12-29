{ config, pkgs, ... }:

{
  power.dimDisplayOnBattery = false;

  test = ''
    echo checking dimDisplayOnBattery power setting in /activate >&2
    grep "pmset -b lessbright 0" ${config.out}/activate
  '';
}
