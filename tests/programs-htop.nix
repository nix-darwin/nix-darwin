{ config, pkgs, ... }:

let
  htop = pkgs.runCommand "htop-0.0.0" { meta.mainProgram = "htop"; } ''
    mkdir -p $out/bin
    cat <<'EOF' > $out/bin/htop
    #!/bin/sh
    exit 0
    EOF
    chmod +x $out/bin/htop
  '';
in

{
  programs.htop.enable = true;
  programs.htop.package = htop;
  programs.htop.settings = {
    hide_kernel_threads = true;
    delay = 15;
    column_meters_0 = [
      "AllCPUs"
      "Memory"
    ];
  };

  test = ''
    echo "checking htop in systemPackages" >&2
    test -x ${config.out}/sw/bin/htop

    echo "checking htop configuration in /etc/htoprc" >&2
    grep -x 'hide_kernel_threads=1' ${config.out}/etc/htoprc
    grep -x 'delay=15' ${config.out}/etc/htoprc
    grep -x 'column_meters_0=AllCPUs Memory' ${config.out}/etc/htoprc
  '';
}
