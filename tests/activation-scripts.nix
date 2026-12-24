{ lib, ... }:

{
  system.activationScripts.preActivation.text = "echo hook preActivation";
  system.activationScripts.checks.text = lib.mkAfter "echo hook checks";
  system.activationScripts.extraActivation.text = "echo hook extraActivation";
  system.activationScripts.postActivation.text = "echo hook postActivation";
}
