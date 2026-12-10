echo "Protect installed base packages from dnf autoremove"

OMARCHY_PATH="${OMARCHY_PATH:-$HOME/.local/share/omarchy}"
OMARCHY_INSTALL="${OMARCHY_INSTALL:-$OMARCHY_PATH/install}"

source "$OMARCHY_INSTALL/helpers/distro.sh"
is_fedora || exit 0

source "$OMARCHY_INSTALL/helpers/packages.sh"

package_file="$OMARCHY_INSTALL/omarchy-base.packages.fedora"
[[ -f "$package_file" ]] || exit 0

# Packages that were already present when Omarchy was installed (for example, ones the Fedora
# Asahi image pulled in as dependencies) stayed marked as dependencies. `dnf autoremove` then
# removed them, which is how pulseaudio-utils disappeared on Fedora 45. Re-assert the whole
# base set as user-installed; the rpm check inside the helper skips packages that are absent.
mapfile -t base_packages < <(grep -vE '^[[:space:]]*(#|$)' "$package_file" | grep -v '^OPTIONAL:$')

if ((${#base_packages[@]} > 0)); then
  omarchy_mark_packages_installed "${base_packages[@]}" ||
    echo "[WARN] Could not mark the base package set as user-installed"
fi
