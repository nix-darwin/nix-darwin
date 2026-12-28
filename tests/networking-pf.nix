{
  config,
  extendModules,
  lib,
  pkgs,
  ...
}:
let
  empty = extendModules {
    modules = [ { networking.pf.rules = lib.mkForce "  \n"; } ];
  };
  apply = "${lib.getExe config.system.build.pf} ref";
  load = "${apply} ${config.environment.etc."pf.anchors/nix-darwin".source}";
  token = "9223372036854775809";

  # Exercise the activation helper's error handling without access to /dev/pf.
  pfctl = pkgs.writeShellScriptBin "pfctl" ''
    set -eu
    case "$*" in
      "''${FAIL_PFCTL:-}") echo "Simulating pfctl $* failure" >&2; exit 1 ;;
      "-s rules") cat main ;;
      "-s References") cat refs ;;
      "-a com.apple/000.nix-darwin -R -o none -f "*)
        cat "$7" > next
        mv next active ;;
      "-a com.apple/000.nix-darwin -F rules") rm -f active ;;
      "-E")
        echo "$$ pfctl ${token} 0 days 00:00:00" >> refs
        printf 'pf enabled\nToken : ${token}\n' >&2 ;;
      "-X "*) sed -i "/ pfctl $2 /d" refs ;;
      *) echo "Unexpected pfctl invocation: $*" >&2; exit 1 ;;
    esac
  '';
  sleep = pkgs.writeShellScriptBin "sleep" "exit 0";
in
{
  networking.pf.enable = true;
  networking.pf.rules = "block drop in quick inet6 from 2001:db8::/32";

  test =
    assert !(builtins.tryEval empty.config.system.build.toplevel.drvPath).success;
    ''
      export PATH=${pfctl}/bin:${sleep}/bin:$PATH
      echo '123 socketfilterfw 456 0 days 00:00:00' > refs
      cp refs original

      echo "missing filter anchor leaves PF untouched" >&2
      echo 'scrub-anchor "com.apple/*" all fragment reassemble' > main
      (! ${load})
      test ! -e active
      cmp original refs

      echo "repeated activation keeps the same reference" >&2
      echo 'anchor "com.apple/*" all' >> main
      ${load}
      test "$(wc -l < refs)" -eq 2
      cp refs enabled
      ${load}
      cmp enabled refs

      echo "failed updates preserve the active rules and reference" >&2
      cp active previous
      (! FAIL_PFCTL="-s References" ${load})
      (! ${apply} missing-rules)
      cmp previous active
      cmp enabled refs

      echo "activation reacquires a lost reference" >&2
      cp original refs
      ${load}
      test "$(wc -l < refs)" -eq 2

      echo "failed release can be retried without affecting other users" >&2
      (! FAIL_PFCTL="-X ${token}" ${apply})
      ${apply}
      ${apply}
      cmp original refs
      test ! -e active
      test ! -e ref

      echo "failure to enable PF rolls back the initial load" >&2
      (! FAIL_PFCTL=-E ${load})
      test ! -e active
      test ! -e ref
      cmp original refs

      echo "cleanup leaves a reused token with its new owner" >&2
      echo '111 ${token}' > ref
      echo '222 pfctl ${token} 0 days 00:00:00' >> refs
      cp refs original
      ${apply}
      cmp original refs
    '';
}
