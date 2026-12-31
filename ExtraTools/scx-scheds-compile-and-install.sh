```bash
#!/usr/bin/env bash
set -euo pipefail

# Ensure script is run as root or via sudo
if [[ "${EUID}" -ne 0 ]]; then
    echo "Please run this script as root or with sudo: sudo bash $0"
    exit 1
fi

BUILD_DIR="/tmp/scx-build"
INSTALL_BIN="/usr/local/bin/scx_lavd"
SERVICE_FILE="/etc/systemd/system/scx.service"
DEFAULT_FILE="/etc/default/scx"

echo "=== [1/6] Checking kernel sched_ext support ==="
if [[ ! -d "/sys/kernel/sched_ext" ]]; then
    if ! zgrep -q "CONFIG_SCHED_CLASS_EXT=y" /proc/config.gz 2>/dev/null && \
       ! grep -q "CONFIG_SCHED_CLASS_EXT=y" "/boot/config-$(uname -r)" 2>/dev/null; then
        echo "Error: Current kernel ($(uname -r)) does not have CONFIG_SCHED_CLASS_EXT=y enabled."
        echo "Please boot into a Debian 13+ (6.12+) kernel with sched_ext support first."
        exit 1
    fi
fi
echo "Kernel sched_ext support verified."

echo "=== [2/6] Installing build dependencies ==="
apt-get update
apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    clang \
    cmake \
    curl \
    git \
    libbpf-dev \
    libelf-dev \
    libseccomp-dev \
    libzstd-dev \
    llvm \
    pahole \
    pkg-config \
    protobuf-compiler \
	cargo \
    zlib1g-dev

echo "=== [3/6] Setting up Rust toolchain via rustup ==="
export RUSTUP_HOME="/opt/rustup"
export CARGO_HOME="/opt/cargo"
export PATH="${CARGO_HOME}/bin:${PATH}"

if [[ ! -x "${CARGO_HOME}/bin/cargo" ]]; then
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
else
    rustup update stable
fi
rustc --version
cargo --version

echo "=== [4/6] Cloning and building scx_lavd ==="
rm -rf "${BUILD_DIR}"
git clone --depth 1 https://github.com/sched-ext/scx "${BUILD_DIR}"
cd "${BUILD_DIR}"

cargo build --release -p scx_lavd

echo "=== [5/6] Installing binary and configuring systemd (--performance) ==="
systemctl stop scx.service 2>/dev/null || true
install -m 0755 "${BUILD_DIR}/target/release/scx_lavd" "${INSTALL_BIN}"

cat << 'EOF' > "${DEFAULT_FILE}"
SCX_SCHEDULER=/usr/local/bin/scx_lavd
SCX_FLAGS="--performance"
EOF

cat << 'EOF' > "${SERVICE_FILE}"
[Unit]
Description=Start sched_ext CPU scheduler
After=local-fs.target
ConditionPathIsDirectory=/sys/kernel/sched_ext

[Service]
Type=simple
EnvironmentFile=/etc/default/scx
ExecStart=/bin/sh -c 'exec ${SCX_SCHEDULER_OVERRIDE:-$SCX_SCHEDULER} ${SCX_FLAGS_OVERRIDE:-$SCX_FLAGS}'
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

echo "=== [6/6] Enabling service and cleaning up ==="
cd /
rm -rf "${BUILD_DIR}"

systemctl daemon-reload
systemctl enable --now scx.service
sleep 2

echo "=== Verification ==="
systemctl --no-pager status scx.service || true
echo "sched_ext state: $(cat /sys/kernel/sched_ext/state 2>/dev/null || echo 'unavailable')"
echo "active scheduler: $(cat /sys/kernel/sched_ext/root/ops 2>/dev/null || echo 'none')"

```
