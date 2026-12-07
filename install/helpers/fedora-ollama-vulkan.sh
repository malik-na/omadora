#!/bin/bash
# Fedora/aarch64: build Ollama with the ARM64 Vulkan backend so Apple Silicon
# (Mesa Honeykrisp) gets GPU inference instead of falling back to CPU.
#
# Upstream tracks this in ollama/ollama#18466 / #18502. Until that lands in a
# release, build the pinned fork commit. Once a release includes the fix this
# helper is a no-op in favour of the packaged Ollama.
#
# Model data under /var/lib/ollama/.ollama/models is never touched.

OMARCHY_INSTALL="${OMARCHY_INSTALL:-$OMARCHY_PATH/install}"
source "$OMARCHY_INSTALL/helpers/distro.sh"

OLLAMA_VULKAN_FORK="${OLLAMA_VULKAN_FORK:-https://github.com/alandooz/ollama.git}"
# Temporary pin from the fix proposed in ollama/ollama#18466 (issue #18502).
# This is not a maintained fork: when upstream merges and releases the ARM64
# Vulkan backend, retire this pin and use the packaged Ollama. If upstream
# changes or closes the PR, pick a new commit and re-verify GPU inference.
OLLAMA_VULKAN_COMMIT="${OLLAMA_VULKAN_COMMIT:-b66bab78829e0524872e93b1614e670fe0e54597}"
OLLAMA_VULKAN_VERSION="${OLLAMA_VULKAN_VERSION:-0.40.16}"
OLLAMA_VULKAN_PREFIX="${OLLAMA_VULKAN_PREFIX:-/opt/ollama-vulkan}"
OLLAMA_VULKAN_HOST="${OLLAMA_VULKAN_HOST:-127.0.0.1:11434}"
OLLAMA_VULKAN_STATE="${OLLAMA_VULKAN_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/ollama-vulkan}"
OLLAMA_VULKAN_STAMP="$OLLAMA_VULKAN_STATE/$OLLAMA_VULKAN_COMMIT"

skip() {
  echo "[Ollama] $1"
  exit 0
}

is_fedora || skip "not Fedora, using the packaged Ollama"
[[ $(uname -m) == aarch64 ]] || skip "not aarch64, using the packaged Ollama"

if command -v vulkaninfo >/dev/null 2>&1; then
  vulkaninfo --summary 2>/dev/null | grep -qi 'Honeykrisp' ||
    skip "no Honeykrisp Vulkan device, using the packaged Ollama"
else
  skip "vulkaninfo not available, using the packaged Ollama"
fi

ollama_vulkan_ok() {
  local bundle="$OLLAMA_VULKAN_PREFIX/lib/ollama"
  [[ -x "$OLLAMA_VULKAN_PREFIX/bin/ollama" ]] || return 1
  [[ -f "$OLLAMA_VULKAN_STAMP" ]] || return 1
  "$OLLAMA_VULKAN_PREFIX/bin/ollama" --version >/dev/null 2>&1 || return 1
  compgen -G "$bundle/libggml-vulkan"*.so >/dev/null 2>&1 ||
    compgen -G "$bundle/vulkan/libggml-vulkan"*.so >/dev/null 2>&1
}

if ollama_vulkan_ok; then
  skip "Vulkan build $OLLAMA_VULKAN_COMMIT already installed"
fi

missing=()
for pkg in cmake gcc-c++ git golang vulkan-headers vulkan-loader-devel \
  glslang-devel glslc libshaderc-devel spirv-tools-devel; do
  rpm -q "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
done
if (( ${#missing[@]} > 0 )); then
  echo "[Ollama] Missing build dependencies: ${missing[*]}" >&2
  echo "[Ollama] Install them with: sudo dnf install -y ${missing[*]}" >&2
  exit 1
fi

work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT

echo "[Ollama] Fetching Vulkan ARM64 build at $OLLAMA_VULKAN_COMMIT..."
git clone -q --no-checkout "$OLLAMA_VULKAN_FORK" "$work/src" || exit 1
git -C "$work/src" checkout -q "$OLLAMA_VULKAN_COMMIT" || exit 1

echo "[Ollama] Building Ollama with the Vulkan backend..."
cmake -S "$work/src" -B "$work/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DOLLAMA_LLAMA_BACKENDS=vulkan \
  -DOLLAMA_VERSION="$OLLAMA_VULKAN_VERSION" \
  -DOLLAMA_LIB_DIR=lib/ollama || exit 1
cmake --build "$work/build" --parallel "$(nproc)" || exit 1

echo "[Ollama] Installing to $OLLAMA_VULKAN_PREFIX..."
sudo cmake --install "$work/build" --prefix "$OLLAMA_VULKAN_PREFIX" || exit 1
sudo ln -sfn "$OLLAMA_VULKAN_PREFIX/bin/ollama" /usr/local/bin/ollama || exit 1

sudo tee /etc/systemd/system/ollama.service >/dev/null <<EOF || exit 1
[Unit]
Description=Ollama Service (Vulkan, Apple Silicon)
After=network-online.target

[Service]
ExecStart=$OLLAMA_VULKAN_PREFIX/bin/ollama serve
User=ollama
Group=ollama
Restart=always
RestartSec=3
Environment=PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

[Install]
WantedBy=default.target
EOF
sudo mkdir -p /etc/systemd/system/ollama.service.d || exit 1
sudo tee /etc/systemd/system/ollama.service.d/omadora-vulkan.conf >/dev/null <<EOF || exit 1
[Service]
Environment=OLLAMA_HOST=$OLLAMA_VULKAN_HOST
Environment=OLLAMA_LIBRARY_PATH=$OLLAMA_VULKAN_PREFIX/lib/ollama
Environment=OLLAMA_VULKAN=1
Environment=OLLAMA_IGPU_ENABLE=1
Environment=GGML_VK_VISIBLE_DEVICES=0
EOF
sudo systemctl daemon-reload || exit 1
sudo systemctl enable ollama.service || exit 1

mkdir -p "$OLLAMA_VULKAN_STATE" || exit 1
printf '%s\n' "$OLLAMA_VULKAN_COMMIT" >"$OLLAMA_VULKAN_STAMP" || exit 1

echo "[Ollama] Vulkan build installed. Start ollama.service and check the journal for 'library=Vulkan'."
