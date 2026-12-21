# Run from the root of the Nix volume. At mount time, no_log takes
# precedence over ignore and leaves live FSEvents enabled.
# https://sandydoo.me/writing/2026-12-finder-on-macos-is-slowing-down-your-nix-builds/
disable:
if disable then
  ''
    if [[ ! -e .fseventsd/ignore || -e .fseventsd/no_log ]]; then
      mkdir -p -m 0700 .fseventsd
      if [[ ! -e .fseventsd/ignore ]]; then
        install -m 0600 /dev/null .fseventsd/ignore
      fi
      rm -f .fseventsd/no_log
      echo "Reboot to disable FSEvents on /nix." >&2
    fi
  ''
else
  ''
    if [[ -e .fseventsd/ignore ]]; then
      rm .fseventsd/ignore
      echo "Reboot to enable FSEvents on /nix." >&2
    fi
  ''
