#!/bin/sh
# Run on the disposable macOS runner after installing nix-darwin.
set -eu

switch_rules() {
    darwin-rebuild switch --no-flake --arg configuration "{
        imports = [ <darwin-config> ];
        networking.pf.enable = true;
        networking.pf.rules = \"block drop in quick on lo0 $1\";
    }"
}

check_ping() {
    status=0
    "$2" -n -q -c 1 "$3" || status=$?
    # Both macOS ping commands return 2 for no reply.
    case "$1:$status" in
        pass:0|block:2) ;;
        *) echo "Expected $1 for $3, got $2 exit status $status" >&2; exit 1 ;;
    esac
}

check_loopback() {
    check_ping "$1" ping 127.0.0.1
    check_ping "$2" ping6 ::1
}

check_loopback pass pass
trap 'darwin-rebuild switch --no-flake' EXIT

switch_rules 'inet proto icmp to 127.0.0.1 icmp-type echoreq'
check_loopback block pass
switch_rules 'inet6 proto icmp6 to ::1 icmp6-type echoreq'
check_loopback pass block

darwin-rebuild switch --no-flake
trap - EXIT
check_loopback pass pass
