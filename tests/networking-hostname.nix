{ lib, config, ... }:

{
  networking.hostName = "EVE";
  networking.computerName = "EVE’s MacBook Pro";

  test = ''
    echo checking hostname in /activate >&2
    grep "scutil --set ComputerName 'EVE’s MacBook Pro'" ${config.out}/activate
    grep "scutil --set LocalHostName ${lib.escapeShellArg "EVE"}" ${config.out}/activate
    grep "scutil --set HostName ${lib.escapeShellArg "EVE"}" ${config.out}/activate

    echo checking that names are only set when they differ in /activate >&2
    grep -F "if [ \"\$(scutil --get ComputerName 2> /dev/null)\" != 'EVE’s MacBook Pro' ]; then" ${config.out}/activate
    grep -F "if [ \"\$(scutil --get LocalHostName 2> /dev/null)\" != ${lib.escapeShellArg "EVE"} ]; then" ${config.out}/activate
    grep -F "if [ \"\$(scutil --get HostName 2> /dev/null)\" != ${lib.escapeShellArg "EVE"} ]; then" ${config.out}/activate
  '';
}
