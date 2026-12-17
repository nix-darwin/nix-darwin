{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.system.display;

  setAutoBrightness =
    pkgs.runCommand "set-auto-brightness"
      {
        src = pkgs.writeText "set-auto-brightness.c" ''
          #include <dlfcn.h>
          #include <stdbool.h>
          #include <stdint.h>
          #include <stdio.h>
          #include <stdlib.h>
          #include <string.h>

          typedef int (*CGGetActiveDisplayListFn)(uint32_t, uint32_t *, uint32_t *);
          typedef bool (*DisplayServicesHasALCFn)(uint32_t);
          typedef int (*DisplayServicesEnableALCFn)(uint32_t, bool);

          int main(int argc, char **argv) {
            if (argc != 2 || (strcmp(argv[1], "0") != 0 && strcmp(argv[1], "1") != 0)) {
              fprintf(stderr, "usage: %s <0|1>\n", argv[0]);
              return 2;
            }

            bool enable = strcmp(argv[1], "1") == 0;

            void *cg = dlopen(
                "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
                RTLD_LAZY);
            void *ds = dlopen(
                "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                RTLD_LAZY);
            if (!cg || !ds) {
              fprintf(stderr, "warning: failed to load CoreGraphics or DisplayServices framework\n");
              return 0;
            }

            CGGetActiveDisplayListFn get_displays =
                (CGGetActiveDisplayListFn)dlsym(cg, "CGGetActiveDisplayList");
            DisplayServicesHasALCFn has_alc =
                (DisplayServicesHasALCFn)dlsym(ds, "DisplayServicesHasAmbientLightCompensation");
            DisplayServicesEnableALCFn enable_alc =
                (DisplayServicesEnableALCFn)dlsym(ds, "DisplayServicesEnableAmbientLightCompensation");

            if (!get_displays || !enable_alc) {
              fprintf(stderr, "warning: required display brightness symbols not found\n");
              return 0;
            }

            uint32_t count = 0;
            if (get_displays(0, NULL, &count) != 0 || count == 0) {
              return 0;
            }

            uint32_t *displays = calloc(count, sizeof(uint32_t));
            if (!displays) {
              return 1;
            }

            if (get_displays(count, displays, &count) == 0) {
              for (uint32_t i = 0; i < count; i++) {
                if (has_alc && !has_alc(displays[i])) {
                  continue;
                }
                int rc = enable_alc(displays[i], enable);
                if (rc != 0) {
                  fprintf(stderr,
                          "warning: failed to set auto-brightness for display %u (rc=%d)\n",
                          displays[i], rc);
                }
              }
            }

            free(displays);
            return 0;
          }
        '';
      }
      ''
        mkdir -p "$out/bin"
        ${pkgs.stdenv.cc}/bin/cc -O2 -Wall -Wextra -o "$out/bin/set-auto-brightness" "$src"
      '';
in

{
  options = {
    system.display.autoBrightness = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = null;
      example = false;
      description = ''
        Whether to automatically adjust display brightness based on ambient light.

        Applies to all active displays that support ambient light compensation
        using macOS's `DisplayServices` framework. When `null`, this option leaves
        the setting unmanaged.
      '';
    };
  };

  config = {
    system.activationScripts.display.text = lib.optionalString (cfg.autoBrightness != null) ''
      echo "configuring display..." >&2
      ${setAutoBrightness}/bin/set-auto-brightness ${if cfg.autoBrightness then "1" else "0"}
    '';
  };
}
