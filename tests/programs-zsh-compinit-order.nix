{ config, ... }:

let
  zshrcInit = "compdef _files nix-darwin-test";
  globalInit = "compdef _files nix-darwin-global-test";
  compinit = "autoload -U compinit && compinit";
  bashcompinit = "autoload -U bashcompinit && bashcompinit";
in
{
  programs.zsh.enable = true;
  programs.zsh.enableBashCompletion = true;
  programs.zsh.interactiveShellInit = zshrcInit;
  environment.interactiveShellInit = globalInit;

  test = ''
    lineOf() {
      grep -n -m1 -F "$1" ${config.out}/etc/zshrc | cut -d: -f1
    }

    echo >&2 "checking compinit runs before bashcompinit"
    test "$(lineOf '${compinit}')" -lt "$(lineOf '${bashcompinit}')"
    echo >&2 "checking bashcompinit runs before environment.interactiveShellInit"
    test "$(lineOf '${bashcompinit}')" -lt "$(lineOf '${globalInit}')"
    echo >&2 "checking bashcompinit runs before programs.zsh.interactiveShellInit"
    test "$(lineOf '${bashcompinit}')" -lt "$(lineOf '${zshrcInit}')"
  '';
}
