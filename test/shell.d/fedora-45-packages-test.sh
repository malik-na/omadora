#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

# ---------------------------------------------------------------------------
# Base packages that are already installed must be marked user-installed.
# Otherwise dnf keeps them as dependencies and `dnf autoremove` removes them.
# ---------------------------------------------------------------------------

fake_install="$test_tmp/install"
mkdir -p "$fake_install/helpers"

cat >"$fake_install/helpers/packages.sh" <<'SH'
omarchy_package_installed() {
  case "$1" in
  pulseaudio-utils | wlr-randr | gtk-layer-shell) return 0 ;;
  *) return 1 ;;
  esac
}

omarchy_install_package() {
  printf 'INSTALL %s\n' "$1" >>"$OMARCHY_TEST_LOG"
}

omarchy_mark_packages_installed() {
  printf 'MARK %s\n' "$*" >>"$OMARCHY_TEST_LOG"
}
SH

cat >"$fake_install/omarchy-base.packages.fedora" <<'PKGS'
pulseaudio-utils
wlr-randr
gtk-layer-shell
some-missing-package
PKGS

log="$test_tmp/base.log"
: >"$log"
OMARCHY_INSTALL="$fake_install" OMARCHY_TEST_LOG="$log" \
  bash "$ROOT/install/packaging/base.sh" </dev/null >/dev/null

grep -qxF 'MARK pulseaudio-utils wlr-randr gtk-layer-shell' "$log" ||
  fail "already-installed base packages are marked user-installed" "$(cat "$log")"
pass "already-installed base packages are marked user-installed"

grep -qxF 'INSTALL some-missing-package' "$log" ||
  fail "missing base packages are still installed" "$(cat "$log")"
pass "missing base packages are still installed"

# The helper filters to installed RPMs and marks them in one dnf call, so a package that is
# not installed and a first-party tool in /usr/local never reach dnf mark.
mark_bin="$test_tmp/mark-bin"
mkdir -p "$mark_bin"

cat >"$mark_bin/rpm" <<'SH'
#!/bin/bash
case "$2" in
pulseaudio-utils | wlr-randr) exit 0 ;;
*) exit 1 ;;
esac
SH

cat >"$mark_bin/sudo" <<'SH'
#!/bin/bash
printf '%s\n' "$*" >"$OMARCHY_TEST_MARK_LOG"
SH

chmod +x "$mark_bin"/*

source "$ROOT/install/helpers/packages-fedora.sh"

mark_log="$test_tmp/mark.log"
PATH="$mark_bin:$PATH" OMARCHY_TEST_MARK_LOG="$mark_log" \
  fedora_mark_packages_installed pulseaudio-utils missing-package wlr-randr omacalc

[[ $(<"$mark_log") == "dnf -y mark user pulseaudio-utils wlr-randr" ]] ||
  fail "only installed RPMs are marked user-installed" "$(cat "$mark_log")"
pass "only installed RPMs are marked user-installed"

# ---------------------------------------------------------------------------
# nclundell/fedora-extras has no Fedora 45 chroot. Its repo file must be
# removed from 45 onwards, but kept on 44 where it still works.
# ---------------------------------------------------------------------------

mock_bin="$test_tmp/bin"
mkdir -p "$mock_bin"

cat >"$mock_bin/sudo" <<'SH'
#!/bin/bash
"$@"
SH

cat >"$mock_bin/rpm" <<'SH'
#!/bin/bash
if [[ $1 == -E && $2 == %fedora ]]; then
  printf '%s\n' "${OMARCHY_TEST_FEDORA:-45}"
  exit 0
fi
exit 1
SH

chmod +x "$mock_bin"/*

source "$ROOT/install/helpers/fedora-copr-protect.sh"

dead_repo="$test_tmp/dead.repo"
nclundell_repo="$test_tmp/nclundell.repo"
DEAD_COPR_REPO_FILES=("$dead_repo")
FEDORA_44_ONLY_COPR_REPO_FILES=("$nclundell_repo")

touch "$dead_repo" "$nclundell_repo"
PATH="$mock_bin:$PATH" OMARCHY_TEST_FEDORA=45 \
  fedora_remove_dead_copr_repos >/dev/null
[[ ! -e $dead_repo ]] || fail "dead COPR repo files are removed"
[[ ! -e $nclundell_repo ]] ||
  fail "nclundell is removed on Fedora 45, where it has no chroot"
pass "nclundell is removed on Fedora 45, where it has no chroot"

touch "$dead_repo" "$nclundell_repo"
PATH="$mock_bin:$PATH" OMARCHY_TEST_FEDORA=44 \
  fedora_remove_dead_copr_repos >/dev/null
[[ ! -e $dead_repo ]] || fail "dead COPR repo files are still removed on Fedora 44"
[[ -e $nclundell_repo ]] ||
  fail "nclundell is kept on Fedora 44, where it still has a chroot"
pass "nclundell is kept on Fedora 44, where it still has a chroot"
