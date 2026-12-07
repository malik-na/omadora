#!/bin/bash

set -euo pipefail

source "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/base-test.sh"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

mkdir -p "$tmp_dir/bin" "$tmp_dir/install/helpers" "$tmp_dir/state"
export TEST_LOG="$tmp_dir/log"
export PATH="$tmp_dir/bin:$PATH"

cat >"$tmp_dir/install/helpers/distro.sh" <<'SCRIPT'
is_fedora() { [[ ${TEST_IS_FEDORA:-0} == 1 ]]; }
SCRIPT

cat >"$tmp_dir/bin/uname" <<'SCRIPT'
#!/bin/bash
[[ $1 == -m ]] && echo "${TEST_ARCH:-aarch64}"
SCRIPT

cat >"$tmp_dir/bin/vulkaninfo" <<'SCRIPT'
#!/bin/bash
[[ ${TEST_HONEYKRISP:-0} == 1 ]] && echo 'driverName = Honeykrisp' || echo 'driverName = llvmpipe'
SCRIPT

cat >"$tmp_dir/bin/rpm" <<'SCRIPT'
#!/bin/bash
[[ ${TEST_DEPS_OK:-0} == 1 ]]
SCRIPT

cat >"$tmp_dir/bin/git" <<'SCRIPT'
#!/bin/bash
printf 'git:%s\n' "$*" >>"$TEST_LOG"
if [[ $1 == clone ]]; then mkdir -p "${@: -1}"; fi
SCRIPT

cat >"$tmp_dir/bin/cmake" <<'SCRIPT'
#!/bin/bash
printf 'cmake:%s\n' "$*" >>"$TEST_LOG"
SCRIPT

cat >"$tmp_dir/bin/nproc" <<'SCRIPT'
#!/bin/bash
echo 2
SCRIPT

cat >"$tmp_dir/bin/sudo" <<'SCRIPT'
#!/bin/bash
printf 'sudo:%s\n' "$*" >>"$TEST_LOG"
if [[ $1 == tee ]]; then cat >>"$TEST_LOG"; fi
SCRIPT

cat >"$tmp_dir/bin/systemctl" <<'SCRIPT'
#!/bin/bash
printf 'systemctl:%s\n' "$*" >>"$TEST_LOG"
SCRIPT

chmod +x "$tmp_dir"/bin/*

helper="$ROOT/install/helpers/fedora-ollama-vulkan.sh"
run_helper() {
  : >"$TEST_LOG"
  OMARCHY_INSTALL="$tmp_dir/install" \
    OLLAMA_VULKAN_STATE="$tmp_dir/state" \
    OLLAMA_VULKAN_PREFIX="${TEST_PREFIX:-/opt/ollama-vulkan}" \
    bash "$helper" 2>&1
}

export TEST_IS_FEDORA=0
output=$(run_helper)
[[ $output == *'not Fedora'* ]] || fail "non-Fedora skips the Vulkan recipe" "$output"
[[ ! -s $TEST_LOG ]] || fail "non-Fedora does not call build tools" "$(cat "$TEST_LOG")"
pass "non-Fedora skips the Vulkan recipe"

export TEST_IS_FEDORA=1 TEST_HONEYKRISP=0
output=$(run_helper)
[[ $output == *'no Honeykrisp'* ]] || fail "no Honeykrisp device skips the recipe" "$output"
pass "no Honeykrisp device skips the recipe"

export TEST_HONEYKRISP=1 TEST_DEPS_OK=0
output=$(run_helper) || true
[[ $output == *'Missing build dependencies'* ]] || fail "missing build deps are reported" "$output"
[[ $output == *'vulkan-headers'* ]] || fail "missing deps list the Vulkan headers" "$output"
pass "missing build deps are reported"

export TEST_DEPS_OK=1
export TEST_PREFIX="$tmp_dir/prefix"
mkdir -p "$tmp_dir/state" "$TEST_PREFIX/bin" "$TEST_PREFIX/lib/ollama"
printf '#!/bin/bash\necho "ollama 0.40.16"\n' >"$TEST_PREFIX/bin/ollama"
chmod +x "$TEST_PREFIX/bin/ollama"
mkdir -p "$TEST_PREFIX/lib/ollama/vulkan"
touch "$TEST_PREFIX/lib/ollama/vulkan/libggml-vulkan.so"
printf '%s\n' b66bab78829e0524872e93b1614e670fe0e54597 >"$tmp_dir/state/b66bab78829e0524872e93b1614e670fe0e54597"
output=$(run_helper)
[[ $output == *'already installed'* ]] || fail "a stamped build is a no-op" "$output"
[[ ! -s $TEST_LOG ]] || fail "a stamped build does not rebuild" "$(cat "$TEST_LOG")"
pass "a stamped build is a no-op"

unset TEST_PREFIX
rm -f "$tmp_dir/state/b66bab78829e0524872e93b1614e670fe0e54597"
run_helper >/dev/null
grep -qF -- '-DOLLAMA_LLAMA_BACKENDS=vulkan' "$TEST_LOG" ||
  fail "the build enables the Vulkan backend" "$(cat "$TEST_LOG")"
grep -qF -- '-DOLLAMA_VERSION=0.40.16' "$TEST_LOG" ||
  fail "the build pins the embedded version" "$(cat "$TEST_LOG")"
grep -qF -- '--prefix /opt/ollama-vulkan' "$TEST_LOG" ||
  fail "the payload installs under /opt/ollama-vulkan" "$(cat "$TEST_LOG")"
grep -qF -- 'ExecStart=/opt/ollama-vulkan/bin/ollama serve' "$TEST_LOG" ||
  fail "the systemd unit runs the Vulkan binary" "$(cat "$TEST_LOG")"
grep -qF -- 'User=ollama' "$TEST_LOG" ||
  fail "the systemd unit keeps the unprivileged ollama user" "$(cat "$TEST_LOG")"
grep -qF -- 'OLLAMA_HOST=127.0.0.1:11434' "$TEST_LOG" ||
  fail "the systemd drop-in binds loopback only" "$(cat "$TEST_LOG")"
grep -qF -- 'OLLAMA_LIBRARY_PATH=/opt/ollama-vulkan/lib/ollama' "$TEST_LOG" ||
  fail "the systemd drop-in points at the Vulkan payload" "$(cat "$TEST_LOG")"
pass "the build uses the pinned commit, Vulkan backend and loopback endpoint"
