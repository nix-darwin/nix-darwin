{
  nixpkgs ? <nixpkgs>,
  # Adapted from https://github.com/NixOS/nixpkgs/blob/e818264fe227ad8861e0598166cf1417297fdf54/pkgs/top-level/release.nix#L11
  nix-darwin ? { },
  system ? builtins.currentSystem,
  supportedSystems ? [ "aarch64-darwin" ],
  scrubJobs ? true,
}:

let
  sharedPkgs = import nixpkgs { inherit system; };

  buildFromConfig =
    configuration: sel:
    sel
      (import ./. {
        inherit nixpkgs configuration system;
        inherit (sharedPkgs) lib;
      }).config;

  makeSystem = configuration: buildFromConfig configuration (config: config.system.build.toplevel);

  makeTest = makeTestWith { };

  makeTestWith =
    {
      useSharedPkgs ? true,
    }:
    test:
    let
      testName = builtins.replaceStrings [ ".nix" ] [ "" ] (builtins.baseNameOf test);

      configuration =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        with lib;
        {
          imports = [ test ];

          options = {
            out = mkOption {
              type = types.package;
            };

            test = mkOption {
              type = types.lines;
            };
          };

          config = {
            nixpkgs = mkIf useSharedPkgs {
              pkgs = sharedPkgs;
              source = nixpkgs;
            };

            system.stateVersion = lib.mkDefault config.system.maxStateVersion;

            system.build.run-test =
              pkgs.runCommand "darwin-test-${testName}"
                {
                  allowSubstitutes = false;
                  preferLocalBuild = true;
                }
                ''
                  #! ${pkgs.stdenv.shell}
                  set -e

                  echo >&2 "running tests for system ${config.out}"
                  echo >&2
                  ${config.test}
                  echo >&2 ok
                  touch $out
                '';

            out = config.system.build.toplevel;
          };
        };
    in
    buildFromConfig configuration (config: config.system.build.run-test);

  manual = buildFromConfig ({ lib, config, ... }: {
    system.stateVersion = lib.mkDefault config.system.maxStateVersion;

    system.darwinVersionSuffix =
      let
        shortRev = nix-darwin.shortRev or nix-darwin.dirtyShortRev or null;
      in
      lib.mkIf (shortRev != null) ".${shortRev}";
    system.darwinRevision =
      let
        rev = nix-darwin.rev or nix-darwin.dirtyRev or null;
      in
      lib.mkIf (rev != null) rev;
  }) (config: config.system.build.manual);

in
{
  docs = {
    inherit (manual) manualHTML manpages optionsJSON;
  };

  checks.nix-fmt =
    sharedPkgs.runCommand "nix-fmt-check"
      {
        nativeBuildInputs = [ sharedPkgs.nixfmt-tree ];
        src = sharedPkgs.lib.fileset.toSource {
          root = ./.;
          fileset = sharedPkgs.lib.fileset.fileFilter (file: file.hasExt "nix") ./.;
        };
      }
      ''
        # Even in CI mode, treefmt rewrites files to detect changes.
        cp -R "$src" source
        chmod -R u+w source
        treefmt --tree-root source --ci
        touch "$out"
      '';

  examples.hydra = makeSystem ./modules/examples/hydra.nix;
  examples.lnl = makeSystem ./modules/examples/lnl.nix;
  examples.simple = makeSystem ./modules/examples/simple.nix;

  tests.activation-scripts = makeTest ./tests/activation-scripts.nix;
  tests.autossh = makeTest ./tests/autossh.nix;
  tests.environment-apple-developer-tools = makeTest ./tests/environment-apple-developer-tools.nix;
  tests.environment-path = makeTest ./tests/environment-path.nix;
  tests.environment-terminfo = makeTest ./tests/environment-terminfo.nix;
  tests.homebrew = makeTest ./tests/homebrew.nix;
  tests.homebrew-cleanup-check = makeTest ./tests/homebrew-cleanup-check.nix;
  tests.homebrew-shell-integration = makeTest ./tests/homebrew-shell-integration.nix;
  tests.launchd-daemons = makeTest ./tests/launchd-daemons.nix;
  tests.launchd-daemons-cleanup = makeTest ./tests/launchd-daemons-cleanup.nix;
  tests.launchd-setenv = makeTest ./tests/launchd-setenv.nix;
  tests.networking-firewall = makeTest ./tests/networking-firewall.nix;
  tests.networking-hostname = makeTest ./tests/networking-hostname.nix;
  tests.networking-hosts = makeTest ./tests/networking-hosts.nix;
  tests.networking-hosts-cleanup = makeTest ./tests/networking-hosts-cleanup.nix;
  tests.networking-hosts-disabled = makeTest ./tests/networking-hosts-disabled.nix;
  tests.networking-hosts-empty = makeTest ./tests/networking-hosts-empty.nix;
  tests.networking-hosts-incomplete = makeTest ./tests/networking-hosts-incomplete.nix;
  tests.networking-hosts-metadata = makeTest ./tests/networking-hosts-metadata.nix;
  tests.networking-hosts-migration = makeTest ./tests/networking-hosts-migration.nix;
  tests.networking-hosts-no-warning = makeTest ./tests/networking-hosts-no-warning.nix;
  tests.networking-hosts-restore = makeTest ./tests/networking-hosts-restore.nix;
  tests.networking-hosts-warning = makeTest ./tests/networking-hosts-warning.nix;
  tests.networking-networkservices = makeTest ./tests/networking-networkservices.nix;
  tests.networking-networkservices-no-dhcp-client-id = makeTest ./tests/networking-networkservices-no-dhcp-client-id.nix;
  tests.nix-enable = makeTest ./tests/nix-enable.nix;
  tests.nixpkgs-overlays = makeTestWith { useSharedPkgs = false; } ./tests/nixpkgs-overlays.nix;
  tests.nixpkgs-config-allow-unfree = makeTestWith {
    useSharedPkgs = false;
  } ./tests/nixpkgs-config-allow-unfree.nix;
  tests.programs-1password = makeTest ./tests/programs-1password.nix;
  tests.programs-devenv = makeTest ./tests/programs-devenv.nix;
  tests.programs-direnv = makeTest ./tests/programs-direnv.nix;
  tests.programs-gnupg = makeTest ./tests/programs-gnupg.nix;
  tests.programs-mas = makeTest ./tests/programs-mas.nix;
  tests.programs-mas-no-cleanup = makeTest ./tests/programs-mas-no-cleanup.nix;
  tests.programs-nh = makeTest ./tests/programs-nh.nix;
  tests.programs-ssh = makeTest ./tests/programs-ssh.nix;
  tests.programs-tmux = makeTest ./tests/programs-tmux.nix;
  tests.programs-vim = makeTest ./tests/programs-vim.nix;
  tests.programs-zsh = makeTest ./tests/programs-zsh.nix;
  tests.programs-ssh-empty-known-hosts = makeTest ./tests/programs-ssh-empty-known-hosts.nix;
  tests.security-pki = makeTest ./tests/security-pki.nix;
  tests.security-sudo-admin-no-password = makeTest ./tests/security-sudo-admin-no-password.nix;
  tests.services-activate-system = makeTest ./tests/services-activate-system.nix;
  tests.services-activate-system-changed-label-prefix = makeTest ./tests/services-activate-system-changed-label-prefix.nix;
  tests.services-buildkite-agent = makeTest ./tests/services-buildkite-agent.nix;
  tests.services-github-runners = makeTest ./tests/services-github-runners.nix;
  tests.services-lorri = makeTest ./tests/services-lorri.nix;
  tests.services-nix-daemon = makeTest ./tests/services-nix-daemon.nix;
  tests.sockets-nix-daemon = makeTest ./tests/sockets-nix-daemon.nix;
  tests.services-aerospace = makeTest ./tests/services-aerospace.nix;
  tests.services-dnsmasq = makeTest ./tests/services-dnsmasq.nix;
  tests.services-dnscrypt-proxy = makeTest ./tests/services-dnscrypt-proxy.nix;
  tests.services-emacs = makeTest ./tests/services-emacs.nix;
  tests.services-emacs-custom-executable = makeTest ./tests/services-emacs-custom-executable.nix;
  tests.services-eternal-terminal = makeTest ./tests/services-eternal-terminal.nix;
  tests.services-nix-gc = makeTest ./tests/services-nix-gc.nix;
  tests.services-nix-optimise = makeTest ./tests/services-nix-optimise.nix;
  tests.services-nextdns = makeTest ./tests/services-nextdns.nix;
  tests.services-netdata = makeTest ./tests/services-netdata.nix;
  tests.services-ofborg = makeTest ./tests/services-ofborg.nix;
  tests.services-offlineimap = makeTest ./tests/services-offlineimap.nix;
  tests.services-openssh = makeTest ./tests/services-openssh.nix;
  tests.services-openssh-allowusers-null = makeTest ./tests/services-openssh-allowusers-null.nix;
  tests.services-openssh-allowusers-all = makeTest ./tests/services-openssh-allowusers-all.nix;
  tests.services-openssh-allowusers-list = makeTest ./tests/services-openssh-allowusers-list.nix;
  tests.services-privoxy = makeTest ./tests/services-privoxy.nix;
  tests.services-redis = makeTest ./tests/services-redis.nix;
  tests.services-skhd = makeTest ./tests/services-skhd.nix;
  tests.services-spacebar = makeTest ./tests/services-spacebar.nix;
  tests.services-spotifyd = makeTest ./tests/services-spotifyd.nix;
  tests.services-synapse-bt = makeTest ./tests/services-synapse-bt.nix;
  tests.services-synergy = makeTest ./tests/services-synergy.nix;
  tests.services-synergy-client = makeTest ./tests/services-synergy-client.nix;
  tests.services-synergy-server = makeTest ./tests/services-synergy-server.nix;
  tests.services-xquartz = makeTest ./tests/services-xquartz.nix;
  tests.services-yabai = makeTest ./tests/services-yabai.nix;
  tests.services-jankyborders = makeTest ./tests/services-jankyborders.nix;
  tests.services-sketchybar = makeTest ./tests/services-sketchybar.nix;
  tests.services-tailscale = makeTest ./tests/services-tailscale.nix;
  tests.services-rayfish = makeTest ./tests/services-rayfish.nix;
  tests.system-defaults-write = makeTest ./tests/system-defaults-write.nix;
  tests.system-environment = makeTest ./tests/system-environment.nix;
  tests.system-keyboard-mapping = makeTest ./tests/system-keyboard-mapping.nix;
  tests.system-packages = makeTest ./tests/system-packages.nix;
  tests.system-path = makeTest ./tests/system-path.nix;
  tests.system-shells = makeTest ./tests/system-shells.nix;
  tests.system-newsyslog = makeTest ./tests/system-newsyslog.nix;
  tests.users-groups = makeTest ./tests/users-groups.nix;
  tests.users-packages = makeTest ./tests/users-packages.nix;
  tests.fonts = makeTest ./tests/fonts.nix;
}
