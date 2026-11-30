echo "Remove optional COPR repositories that have no chroot for this Fedora release"

OMARCHY_PATH="${OMARCHY_PATH:-$HOME/.local/share/omarchy}"
OMARCHY_INSTALL="${OMARCHY_INSTALL:-$OMARCHY_PATH/install}"

source "$OMARCHY_INSTALL/helpers/fedora-copr-protect.sh"

# nclundell/fedora-extras stops at Fedora 44. Its repo file survives the system upgrade, and on
# Fedora 45 every dnf call prints a 404 for the missing chroot. The migration that removed the
# other dead COPRs ran before the upgrade, so this needs its own pass.
fedora_remove_dead_copr_repos

sudo dnf makecache --refresh >/dev/null || true
