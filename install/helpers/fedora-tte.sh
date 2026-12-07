#!/bin/bash
# Fedora: make sure terminaltexteffects (tte) runs on the current system python.
#
# pip --user puts the module in ~/.local/lib/pythonX.Y/site-packages and writes ~/.local/bin/tte with a
# #!/usr/bin/python3 shebang. A Fedora release upgrade that bumps python (44 -> 45 went 3.14 -> 3.15)
# leaves the old site-packages behind, so tte dies with ModuleNotFoundError and the screensaver, the
# install animations and the about screen all break. `command -v tte` still succeeds in that state, so
# presence is not a health check. This runs tte itself, and reinstalls for the current python when it
# fails. It runs from the installer and from omarchy-update-manual-pkgs, so a python bump repairs itself
# on the next update. Fedora-only: it is a no-op elsewhere.

OMARCHY_INSTALL="${OMARCHY_INSTALL:-$HOME/.local/share/omarchy/install}"
source "$OMARCHY_INSTALL/helpers/distro.sh"

if ! is_fedora; then
  exit 0
fi

# pip --user installs the tte script here, which is not on PATH in every shell that runs this.
export PATH="$HOME/.local/bin:$PATH"

tte_works() {
  python3 -c 'import terminaltexteffects' &>/dev/null && tte --version &>/dev/null
}

if tte_works; then
  echo "[Omarchy] terminaltexteffects (tte) is working."
  exit 0
fi

echo "Installing terminaltexteffects (pip, $(python3 --version 2>&1))..."
python3 -m pip install --user terminaltexteffects

if tte_works; then
  echo "[Omarchy] terminaltexteffects (tte) is working."
else
  echo "[WARN] terminaltexteffects (tte) still does not run after reinstall, the screensaver will not start"
  exit 1
fi
