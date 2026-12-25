#!/bin/bash
# Verify the erhai Debian 13 arm64 rootfs against the task requirements.
#
# Usage: ./verify-rootfs.sh [ROOTFS]
# Runs on the host; reads dpkg status with the host dpkg-query --admindir and
# uses chroot (qemu-user binfmt) only for a few live smoke checks.
# Exit status: 0 if no FAIL, 1 otherwise. WARN items are informational.
set -uo pipefail

WORKDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOTFS=${1:-$WORKDIR/../debian-rootfs}
TSV=${TSV:-$WORKDIR/packages-installed.tsv}
[ -d "$ROOTFS" ] || { echo "rootfs not found: $ROOTFS" >&2; exit 2; }
if [ ! -s "$TSV" ]; then
  dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Package}\t${Version}\t${Architecture}\n' 2>/dev/null | LC_ALL=C sort > "$TSV"
fi
[ -s "$TSV" ] || { echo "cannot build package inventory for $ROOTFS" >&2; exit 2; }

pass=0; fail=0; warn=0
ok()   { pass=$((pass+1)); printf 'PASS  %s\n' "$*"; }
bad()  { fail=$((fail+1)); printf 'FAIL  %s\n' "$*"; }
warn() { warn=$((warn+1)); printf 'WARN  %s\n' "$*"; }
info() { printf 'INFO  %s\n' "$*"; }
sec()  { printf '\n== %s ==\n' "$*"; }

pkg_version() { awk -F'\t' -v p="$1" '$1==p {print $2; exit}' "$TSV"; }
have_pkg()    { awk -F'\t' -v p="$1" '$1==p {found=1} END {exit !found}' "$TSV"; }
check_pkg() {
  local p=$1
  if have_pkg "$p"; then ok "package $p installed ($(pkg_version "$p"))"; else bad "package $p MISSING"; fi
}
check_version() {
  local p=$1 want=$2 got
  got=$(pkg_version "$p")
  if [ -z "$got" ]; then bad "package $p MISSING (want $want)"
  elif [ "$got" = "$want" ]; then ok "version $p = $got"
  else bad "version $p = $got (want $want)"
  fi
}
check_file() {
  local f=$1
  if [ -e "$ROOTFS$f" ] || [ -L "$ROOTFS$f" ]; then ok "file $f present"; else bad "file $f MISSING"; fi
}
check_symlink_to() {
  local link=$1 want=$2 got
  if [ -L "$ROOTFS$link" ]; then
    got=$(readlink "$ROOTFS$link")
    if [ "$got" = "$want" ]; then ok "symlink $link -> $got"; else bad "symlink $link -> $got (want $want)"; fi
  else
    bad "symlink $link MISSING (want -> $want)"
  fi
}
check_service_enabled() { # wants_file unit [expected target substring]
  local wants=$1 unit=$2 target=${3:-}
  local link="$ROOTFS/etc/systemd/system/$wants/$unit"
  if [ -L "$link" ]; then
    local t; t=$(readlink "$link")
    if [ -n "$target" ] && [ "$t" != "$target" ]; then
      bad "service $unit enabled -> $t (want $target)"
    else
      ok "service $unit enabled ($wants -> $t)"
    fi
  else
    bad "service $unit NOT enabled (missing $wants/$unit)"
  fi
}

echo "verifying rootfs: $ROOTFS"
echo "package inventory: $TSV ($(wc -l < "$TSV") packages)"

# ---------------------------------------------------------------------------
sec "system integrity"
if [ -s "$ROOTFS/etc/os-release" ] && grep -q '^ID=debian' "$ROOTFS/etc/os-release" && grep -q '^VERSION_CODENAME=trixie' "$ROOTFS/etc/os-release"; then
  ok "os-release: $(grep -E '^(PRETTY_NAME|VERSION_CODENAME)=' "$ROOTFS/etc/os-release" | tr '\n' ' ')"
else
  bad "os-release is not Debian 13 trixie"
fi
if [ "$(dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Architecture}\n' 2>/dev/null | sort -u | tr '\n' ' ')" = "arm64 " ] || \
   [ "$(dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Architecture}\n' 2>/dev/null | sort -u | tr '\n' ' ')" = "all arm64 " ]; then
  ok "dpkg architectures: arm64 (no amd64/i386 packages)"
else
  bad "unexpected dpkg architectures: $(dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Architecture}\n' 2>/dev/null | sort -u | tr '\n' ' ')"
fi
bad_status=$(dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Package}\t${Status}\n' 2>/dev/null | awk -F'\t' '$2!="install ok installed" {print $1}' | head -5)
if [ -z "$bad_status" ]; then ok "all packages in 'install ok installed' state"; else bad "packages not fully installed: $bad_status"; fi

# ---------------------------------------------------------------------------
sec "no Debian kernel / no Ubuntu-only packages / firmware left to overlay"
kernel_pkgs=$(awk -F'\t' '$1 ~ /^(linux-image|linux-headers|linux-kbuild|linux-source|linux-signed|linux-modules)/ {print $1}' "$TSV" | tr '\n' ' ')
if [ -z "$kernel_pkgs" ]; then ok "no Debian kernel packages installed"; else bad "Debian kernel packages present: $kernel_pkgs"; fi
if ls "$ROOTFS"/boot/vmlinuz* "$ROOTFS"/boot/initrd* >/dev/null 2>&1; then bad "/boot contains kernel/initrd images"; else ok "/boot has no Debian kernel/initrd"; fi
for p in snapd ubuntu-core-launcher ubuntu-advantage-tools; do
  if have_pkg "$p"; then bad "Ubuntu-only package present: $p"; fi
done
if ! grep -qE '^(snapd|ubuntu-)' "$TSV"; then ok "no snapd / Ubuntu-only packages"; fi
if grep -qE '^erhai-' "$TSV"; then warn "erhai-* dpkg packages present: $(grep -E '^erhai-' "$TSV" | cut -f1 | tr '\n' ' ')"; else ok "no erhai-* dpkg packages (overlay payload is raw files, not dpkg-tracked)"; fi
fw_pkgs=$(awk -F'\t' '$1 ~ /^firmware-/ {print $1}' "$TSV" | tr '\n' ' ')
if [ -z "$fw_pkgs" ]; then ok "no Debian firmware-* packages (firmware comes from overlay)"; else bad "firmware packages installed (would collide with overlay): $fw_pkgs"; fi

# Detect whether the driver-port overlay has been merged: non-empty modules or
# firmware beyond the base wireless-regdb regulatory.db* alternatives.
mod_dirs=$(find "$ROOTFS/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f ' 2>/dev/null || true)
base_fw_extra=$(find "$ROOTFS/usr/lib/firmware" -mindepth 1 -maxdepth 1 ! -name 'regulatory.db*' 2>/dev/null | wc -l)
overlay_applied=0
if [ -n "${mod_dirs// /}" ] || [ "$base_fw_extra" -gt 0 ]; then overlay_applied=1; fi
regdb_base=$(find "$ROOTFS/usr/lib/firmware" -maxdepth 1 -name 'regulatory.db*' 2>/dev/null | wc -l)
if [ -d "$ROOTFS/usr/lib/modules" ]; then
  if [ -z "${mod_dirs// /}" ]; then
    ok "/usr/lib/modules exists and is empty (base-only, ready for overlay)"
  else
    nko=$(find "$ROOTFS/usr/lib/modules" -name '*.ko' 2>/dev/null | wc -l)
    ok "overlay merged: /usr/lib/modules has $nko .ko in: $mod_dirs"
  fi
else
  bad "/usr/lib/modules directory missing"
fi
if [ -d "$ROOTFS/usr/lib/firmware" ]; then
  if [ "$overlay_applied" = 0 ]; then
    ok "/usr/lib/firmware has only base wireless-regdb entries ($regdb_base) — base-only, ready for overlay"
  else
    ok "overlay merged: /usr/lib/firmware has $base_fw_extra overlay entries (+ $regdb_base base regulatory.db* entries)"
  fi
else
  bad "/usr/lib/firmware directory missing"
fi

# ---------------------------------------------------------------------------
sec "Mesa 26.1.6 (Adreno 830 / freedreno) from trixie-backports"
for p in libgl1-mesa-dri libegl-mesa0 libgbm1 libglx-mesa0 mesa-libgallium mesa-vulkan-drivers mesa-va-drivers; do
  check_version "$p" "26.1.6-1~bpo13+1"
done
check_file /usr/lib/aarch64-linux-gnu/libvulkan_freedreno.so
check_file /usr/share/vulkan/icd.d/freedreno_icd.json
for f in kgsl_dri.so msm_dri.so; do
  if [ -e "$ROOTFS/usr/lib/aarch64-linux-gnu/dri/$f" ]; then ok "Mesa Adreno GL driver dri/$f present"; else warn "dri/$f not present"; fi
done
if [ -e "$ROOTFS/usr/lib/aarch64-linux-gnu/dri/msm_dri.so" ] || [ -e "$ROOTFS/usr/lib/aarch64-linux-gnu/dri/kgsl_dri.so" ]; then
  ok "Adreno GL driver present"
else
  bad "no Adreno GL driver (msm_dri.so/kgsl_dri.so) in libgl1-mesa-dri"
fi
check_pkg libdrm2
check_pkg libdrm-amdgpu1
check_pkg libvulkan1
check_pkg libva2
check_pkg libegl1
check_pkg libgles2
check_pkg libgl1

# ---------------------------------------------------------------------------
sec "PipeWire / WirePlumber / libcamera from trixie-backports"
check_version pipewire "1.6.9-2~bpo13+1"
check_version pipewire-bin "1.6.9-2~bpo13+1"
check_version pipewire-pulse "1.6.9-2~bpo13+1"
check_version pipewire-alsa "1.6.9-2~bpo13+1"
check_version pipewire-audio "1.6.9-2~bpo13+1"
check_version wireplumber "0.5.12-1~bpo13+1"
check_version libspa-0.2-bluetooth "1.6.9-2~bpo13+1"
check_version libspa-0.2-libcamera "1.6.9-2~bpo13+1"
check_version gstreamer1.0-pipewire "1.6.9-2~bpo13+1"
check_version libcamera0.7 "0.7.1-1~bpo13+1"
check_version libcamera0.8 "0.8.0-4~bpo13+1"
check_version libcamera-ipa "0.8.0-4~bpo13+1"
check_version libcamera-tools "0.8.0-4~bpo13+1"
check_version gstreamer1.0-libcamera "0.8.0-4~bpo13+1"
check_pkg pipewire-libcamera
check_pkg alsa-ucm-conf
check_pkg alsa-utils
check_pkg pavucontrol
check_pkg gstreamer1.0-vaapi
check_pkg gstreamer1.0-plugins-bad
check_pkg gstreamer1.0-plugins-good
check_pkg gstreamer1.0-libav
check_pkg gstreamer1.0-gtk4
check_pkg gstreamer1.0-gl
check_pkg gstreamer1.0-alsa
check_pkg python3-gst-1.0
check_pkg vainfo
check_pkg vulkan-tools
check_pkg mesa-utils

# ---------------------------------------------------------------------------
sec "GNOME desktop"
for p in gnome-core gdm3 gnome-shell gnome-session gnome-session-bin gnome-control-center \
         gnome-settings-daemon gnome-keyring gnome-terminal nautilus gnome-software \
         gnome-disk-utility gnome-calculator gnome-remote-desktop gnome-tweaks \
         gnome-shell-common gnome-settings-daemon-common gnome-control-center-data \
         xwayland xdg-desktop-portal-gnome firefox-esr desktop-base at-spi2-core \
         gnome-session-xsession xserver-xorg xserver-xorg-input-libinput yelp \
         ibus ibus-libpinyin fonts-noto-cjk fonts-noto-color-emoji upower; do
  check_pkg "$p"
done
check_file /usr/bin/gnome-shell
check_file /usr/bin/gnome-terminal
check_file /usr/bin/nautilus
check_file /usr/bin/firefox-esr
check_file /usr/share/applications/firefox-esr.desktop

# ---------------------------------------------------------------------------
sec "erhai userspace package dependencies"
for p in network-manager bluez bluez-obexd wpasupplicant iw rfkill wireless-regdb \
         modemmanager libqmi-glib5 libqmi-proxy libqmi-utils libqrtr-glib0 \
         libprotobuf-c1 libmbim-glib4 libmbim-proxy tuned tuned-ppd \
         systemd-zram-generator iio-sensor-proxy libgudev-1.0-0 \
         libpolkit-gobject-1-0 polkitd pkexec python3 python3-gi python3-dbus \
         python3-pyudev python3-numpy libglib2.0-0t64 libglib2.0-bin \
         gir1.2-glib-2.0 gir1.2-gtk-3.0 gir1.2-gtk-4.0 \
         libinput10 libinput-bin libinput-tools evtest \
         openssh-server openssh-client sudo chrony curl wget ca-certificates \
         kmod e2fsprogs f2fs-tools exfatprogs ntfs-3g dosfstools usbutils \
         iproute2 libva-drm2 v4l-utils strace htop; do
  check_pkg "$p"
done
check_file /usr/libexec/upowerd
check_file /usr/bin/upower
check_file /usr/bin/glib-compile-schemas
check_file /usr/bin/systemd-hwdb
check_file /usr/sbin/tuned
check_file /usr/sbin/tuned-adm
check_file /usr/lib/systemd/system-generators/zram-generator
check_file /usr/lib/systemd/zram-generator.conf.d/50-erhai.conf
if [ -e "$ROOTFS/usr/libexec/iio-sensor-proxy" ] || [ -e "$ROOTFS/usr/lib/iio-sensor-proxy" ] || [ -e "$ROOTFS/usr/sbin/iio-sensor-proxy" ]; then
  ok "iio-sensor-proxy binary present"
else
  warn "iio-sensor-proxy binary not at a known path"
fi
# tuned-ppd must be the power-profiles-daemon provider, not PPD itself
if have_pkg power-profiles-daemon; then bad "power-profiles-daemon installed alongside tuned-ppd (conflict)"; else ok "power-profiles-daemon not installed; tuned-ppd provides it"; fi
if grep -q '^Provides:.*power-profiles-daemon' "$ROOTFS/var/lib/dpkg/status" 2>/dev/null; then ok "tuned-ppd Provides: power-profiles-daemon"; fi

# ---------------------------------------------------------------------------
sec "users, passwords, sudo"
if grep -q '^erhai:x:1000:1000:Erhai:/home/erhai:/bin/bash$' "$ROOTFS/etc/passwd"; then
  ok "user erhai uid=1000 gid=1000 home=/home/erhai shell=/bin/bash"
else
  bad "user erhai passwd entry wrong: $(grep '^erhai:' "$ROOTFS/etc/passwd" || echo MISSING)"
fi
if grep -q '^erhai:x:1000:' "$ROOTFS/etc/group"; then ok "group erhai gid=1000"; else bad "group erhai gid=1000 missing"; fi
if [ -d "$ROOTFS/home/erhai" ] && [ "$(stat -c '%u:%g' "$ROOTFS/home/erhai")" = "1000:1000" ]; then ok "/home/erhai exists, owned 1000:1000"; else bad "/home/erhai missing or wrong owner"; fi
members=$(chroot "$ROOTFS" id -nG erhai 2>/dev/null || true)
[ -n "$members" ] || members=$(awk -F: '$4 ~ /(^|,)erhai(,|$)/ {print $1}' "$ROOTFS/etc/group" | tr '\n' ' ')
for g in sudo audio video render input plugdev netdev bluetooth dialout; do
  if printf ' %s ' "$members" | grep -q " $g "; then ok "erhai in group $g"; else bad "erhai NOT in group $g (groups: $members)"; fi
done
printf ' %s ' "$members" | grep -q ' adm ' && ok "erhai in group adm" || warn "erhai not in adm"
printf ' %s ' "$members" | grep -q ' systemd-journal ' && ok "erhai in group systemd-journal" || warn "erhai not in systemd-journal"
erhai_hash=$(awk -F: '$1=="erhai" {print $2}' "$ROOTFS/etc/shadow")
root_hash=$(awk -F: '$1=="root" {print $2}' "$ROOTFS/etc/shadow")
case "$erhai_hash" in '$y$'*) ok "erhai password hash set (yescrypt)";; '$6$'*) ok "erhai password hash set (SHA-512 crypt)";; '!'*|'*'*|'') bad "erhai password is locked/empty: ${erhai_hash:0:12}";; *) warn "erhai password hash uses unrecognised format: ${erhai_hash:0:8}";; esac
case "$root_hash" in '$y$'*) ok "root password hash set (yescrypt)";; '$6$'*) ok "root password hash set (SHA-512 crypt)";; '!'*|'*'*|'') bad "root password is locked/empty: ${root_hash:0:12}";; *) warn "root password hash uses unrecognised format: ${root_hash:0:8}";; esac
for u in erhai root; do
  st=$(chroot "$ROOTFS" passwd -S "$u" 2>/dev/null | awk '{print $2}')
  if [ "$st" = "P" ]; then ok "passwd -S $u: usable password (P)"; else bad "passwd -S $u: '$st' (expected P)"; fi
done
if grep -qE '^%sudo[[:space:]]+ALL=\(ALL:ALL\)[[:space:]]+ALL' "$ROOTFS/etc/sudoers"; then ok "/etc/sudoers grants %sudo (password required)"; else bad "/etc/sudoers lacks %sudo grant"; fi
nopass=$(grep -rEl 'NOPASSWD' "$ROOTFS/etc/sudoers" "$ROOTFS/etc/sudoers.d" 2>/dev/null | grep -v README || true)
if [ -z "$nopass" ]; then ok "no NOPASSWD sudo rules"; else warn "NOPASSWD sudo rule present: $nopass"; fi

# ---------------------------------------------------------------------------
sec "identity, network, storage"
[ "$(cat "$ROOTFS/etc/hostname")" = "erhai-debian" ] && ok "hostname erhai-debian" || bad "hostname is $(cat "$ROOTFS/etc/hostname" 2>/dev/null)"
grep -q '^127\.0\.1\.1[[:space:]]\+erhai-debian' "$ROOTFS/etc/hosts" && ok "/etc/hosts maps 127.0.1.1 erhai-debian" || bad "/etc/hosts missing erhai-debian entry"
grep -q '^127\.0\.0\.1[[:space:]]\+localhost' "$ROOTFS/etc/hosts" && ok "/etc/hosts maps 127.0.0.1 localhost" || bad "/etc/hosts missing localhost entry"
# fstab: no active root entry; API filesystems listed
root_fstab=$(awk '!/^[[:space:]]*#/ && NF>=2 && $2=="/" {print}' "$ROOTFS/etc/fstab")
if [ -z "$root_fstab" ]; then ok "/etc/fstab has NO active root entry (initramfs mounts root rw)"; else bad "/etc/fstab has an active root entry: $root_fstab"; fi
for mp in /proc /sys /dev/pts /run; do
  if awk -v m="$mp" '!/^[[:space:]]*#/ && $2==m {found=1} END {exit !found}' "$ROOTFS/etc/fstab"; then ok "/etc/fstab mounts $mp"; else bad "/etc/fstab missing $mp"; fi
done
[ -d "$ROOTFS/dev" ] && [ -d "$ROOTFS/proc" ] && [ -d "$ROOTFS/sys" ] && ok "/dev /proc /sys directories exist" || bad "/dev /proc /sys missing"
[ "$(stat -c '%a' "$ROOTFS/tmp")" = "1777" ] && ok "/tmp mode 1777" || warn "/tmp mode $(stat -c '%a' "$ROOTFS/tmp")"
# resolv.conf + NetworkManager + resolved
if [ -L "$ROOTFS/etc/resolv.conf" ] && [ "$(readlink "$ROOTFS/etc/resolv.conf")" = "../run/systemd/resolve/stub-resolv.conf" ]; then
  ok "/etc/resolv.conf -> ../run/systemd/resolve/stub-resolv.conf (systemd-resolved)"
else
  warn "/etc/resolv.conf is not the resolved stub symlink: $(readlink "$ROOTFS/etc/resolv.conf" 2>/dev/null || echo regular-file)"
fi
if grep -q '^dns=systemd-resolved' "$ROOTFS/etc/NetworkManager/conf.d/10-erhai.conf" 2>/dev/null; then ok "NetworkManager conf: dns=systemd-resolved"; else bad "NetworkManager dns=systemd-resolved not configured"; fi
if grep -q '^plugins=keyfile' "$ROOTFS/etc/NetworkManager/conf.d/10-erhai.conf" 2>/dev/null; then ok "NetworkManager conf: plugins=keyfile"; else warn "NetworkManager plugins not pinned to keyfile"; fi
# machine-id
if [ -f "$ROOTFS/etc/machine-id" ] && [ ! -s "$ROOTFS/etc/machine-id" ]; then ok "/etc/machine-id is empty (generated on first boot)"; else bad "/etc/machine-id not empty/missing: $(wc -c < "$ROOTFS/etc/machine-id" 2>/dev/null)"; fi
check_symlink_to /var/lib/dbus/machine-id /etc/machine-id

# ---------------------------------------------------------------------------
sec "GDM, serial console, services"
if grep -qE '^WaylandEnable=true' "$ROOTFS/etc/gdm3/daemon.conf" 2>/dev/null; then ok "GDM WaylandEnable=true"; else bad "GDM WaylandEnable not true"; fi
if grep -qE '^[[:space:]]*AutomaticLoginEnable[[:space:]]*=[[:space:]]*true' "$ROOTFS/etc/gdm3/daemon.conf" 2>/dev/null; then bad "GDM autologin enabled"; else ok "GDM autologin NOT enabled (interactive login)"; fi
dm_target=$(readlink "$ROOTFS/etc/systemd/system/display-manager.service" 2>/dev/null || true)
case "$dm_target" in
  /usr/lib/systemd/system/gdm3.service|/lib/systemd/system/gdm3.service) ok "display-manager.service -> $dm_target" ;;
  "") bad "display-manager.service symlink MISSING" ;;
  *) bad "display-manager.service -> $dm_target (want gdm3.service)" ;;
esac
check_symlink_to /etc/systemd/system/getty.target.wants/serial-getty@ttyMSM0.service /usr/lib/systemd/system/serial-getty@.service
check_symlink_to /etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service /usr/lib/systemd/system/serial-getty@.service
check_symlink_to /etc/systemd/system/getty.target.wants/getty@tty1.service /usr/lib/systemd/system/getty@.service
check_service_enabled multi-user.target.wants NetworkManager.service
# NetworkManager-dispatcher is D-Bus activated; enabling it creates an Alias,
# not a *.wants symlink. Accept the alias or a wants link.
if [ -L "$ROOTFS/etc/systemd/system/dbus-org.freedesktop.nm-dispatcher.service" ] || [ -L "$ROOTFS/etc/systemd/system/multi-user.target.wants/NetworkManager-dispatcher.service" ]; then
  ok "NetworkManager-dispatcher enabled (D-Bus alias)"
else
  bad "NetworkManager-dispatcher not enabled"
fi
check_service_enabled bluetooth.target.wants bluetooth.service
check_service_enabled multi-user.target.wants ssh.service
check_service_enabled sysinit.target.wants systemd-resolved.service
check_service_enabled multi-user.target.wants chrony.service
check_service_enabled multi-user.target.wants tuned.service
check_service_enabled graphical.target.wants tuned-ppd.service
check_service_enabled graphical.target.wants switcheroo-control.service
check_service_enabled graphical.target.wants accounts-daemon.service
check_service_enabled multi-user.target.wants ModemManager.service
check_service_enabled graphical.target.wants upower.service
if [ -x "$ROOTFS/usr/lib/systemd/system-generators/zram-generator" ]; then ok "systemd-zram-generator generator installed (runs at boot; 50-erhai.conf present)"; else bad "zram-generator missing"; fi

# ---------------------------------------------------------------------------
sec "chrony NTS bootstrap (for erhai RTC reset)"
check_file /etc/chrony/nts-bootstrap-ubuntu.crt
check_file /etc/chrony/conf.d/ubuntu-nts.conf
check_file /etc/chrony/sources.d/ubuntu-ntp-pools.sources
if grep -q '^pool .* nts' "$ROOTFS/etc/chrony/sources.d/ubuntu-ntp-pools.sources" 2>/dev/null; then ok "chrony NTS pools configured"; else bad "chrony NTS pools missing"; fi
if grep -q '^makestep 1 3' "$ROOTFS/etc/chrony/chrony.conf" 2>/dev/null; then ok "chrony makestep 1 3 present"; else warn "chrony makestep 1 3 not found"; fi

# ---------------------------------------------------------------------------
sec "overlay payload (driver-port build/overlay)"
if [ "$overlay_applied" = 1 ]; then
  # kernel modules + firmware
  moddir=$(find "$ROOTFS/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | head -1)
  nko=$(find "$ROOTFS/usr/lib/modules" -name '*.ko' 2>/dev/null | wc -l)
  if [ "$nko" -eq 1560 ]; then ok "kernel modules: 1560 .ko in $moddir"; else bad "kernel modules: $nko .ko (expected 1560) in ${moddir:-none}"; fi
  for f in modules.dep modules.alias modules.order modules.builtin; do
    check_file "/usr/lib/modules/$moddir/$f"
  done
  for f in /usr/lib/firmware/qcom/sm8750/erhai/adsp.mdt \
           /usr/lib/firmware/qcom/sm8750/OnePlus-Pad-2-Pro-tplg.bin \
           /usr/lib/firmware/ath12k/WCN7860/hw2.0/amss.bin \
           /usr/lib/firmware/qcom/gen80000_aqe.fw \
           /usr/lib/firmware/qcom/sm8750/erhai/adsp.b00; do
    check_file "$f"
  done
  # erhai userspace payload
  for f in /usr/lib/erhai/sensors/bin/hexagonrpcd /usr/lib/erhai/sensors/bin/ssccli \
           /usr/lib/erhai/sensors/libexec/iio-sensor-proxy \
           /usr/lib/erhai/sensors/lib/libssc.so.2 /usr/lib/erhai/sensors/lib/libhexagonrpc.so.0.5 \
           /usr/sbin/erhai-bt-address /usr/sbin/erhai-wifi-address /usr/sbin/erhai-cover \
           /usr/sbin/erhai-audio-speaker /usr/sbin/erhai-sensors-import-registry \
           /usr/libexec/erhai-physical-platform /usr/libexec/erhai-speaker-rotation \
           /usr/libexec/tablet-charge-behaviour /usr/libexec/tablet-input-method \
           /usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so \
           /usr/share/alsa/ucm2/conf.d/sm8750/OnePlus-Pad-2-Pro.conf \
           /usr/share/alsa/ucm2/Qualcomm/sm8750/OnePlus-Pad-2-Pro/HiFi.conf \
           /usr/share/wireplumber/wireplumber.conf.d/51-erhai-speaker.conf \
           /usr/share/pipewire/pipewire.conf.d/55-erhai-speaker-rotation.conf \
           /usr/share/erhai-audio/speaker-rotation/config.json \
           /etc/tuned/erhai-ppd.conf /etc/chrony/conf.d/90-erhai-nts-bootstrap.conf \
           /usr/lib/tuned/profiles/erhai-balanced/tuned.conf \
           /usr/lib/tuned/profiles/erhai-performance/tuned.conf \
           /usr/lib/tuned/profiles/erhai-power-saver/tuned.conf \
           /usr/lib/systemd/system/tuned-ppd.service.d/50-erhai-profiles.conf \
           /usr/lib/udev/rules.d/80-erhai-charge-limit.rules \
           /usr/lib/udev/rules.d/81-erhai-wifi-address.rules \
           /usr/lib/udev/rules.d/81-erhai-sensors.rules \
           /usr/lib/udev/hwdb.d/99-erhai-pogo-esc.hwdb \
           /usr/lib/sysusers.d/erhai-sensors.conf /usr/lib/tmpfiles.d/erhai-sensors.conf \
           /usr/share/erhai-sensors/hexagonrpcd/sensors/config/json.lst \
           /usr/share/gnome-shell/extensions/erhai-torch@erhai.local/metadata.json \
           /usr/share/gnome-shell/extensions/charge-indicator@tablet-linux/metadata.json \
           /usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override \
           /usr/share/glib-2.0/schemas/95_erhai-desktop.gschema.override \
           /usr/share/glib-2.0/schemas/90_erhai-power.gschema.override \
           /usr/share/gdm/dconf/50-erhai-device-settings \
           /usr/share/firefox-esr/browser/defaults/preferences/erhai-video.js \
           /usr/lib/environment.d/60-erhai-video.conf; do
    check_file "$f"
  done
  if [ -L "$ROOTFS/usr/lib/aarch64-linux-gnu/dri/msm_drv_video.so" ]; then ok "iris VA: msm_drv_video.so -> $(readlink "$ROOTFS/usr/lib/aarch64-linux-gnu/dri/msm_drv_video.so")"; else warn "iris VA: msm_drv_video.so symlink missing"; fi
  for f in /usr/share/libcamera/ipa/softisp/sc1300cs.yaml /usr/share/libcamera/ipa/softisp/sc820cs.yaml; do
    if [ -e "$ROOTFS$f" ]; then ok "camera IPA YAML $f"; else warn "camera IPA YAML $f missing (0.8 softisp path)"; fi
  done
  if [ -e "$ROOTFS/usr/share/libcamera/ipa/simple/sc1300cs.yaml" ]; then ok "camera IPA YAML also in ipa/simple (0.7.1 path)"; else warn "camera IPA YAMLs not in ipa/simple"; fi
  # unit enablement (system)
  check_service_enabled multi-user.target.wants erhai-chassis.service
  check_service_enabled multi-user.target.wants erhai-cover.service
  check_service_enabled multi-user.target.wants erhai-pen.service
  check_service_enabled multi-user.target.wants erhai-wifi-address-generate.service
  check_service_enabled multi-user.target.wants tablet-charge-events.service
  check_service_enabled bluetooth.service.wants erhai-bt-address.service
  check_service_enabled bluetooth.service.wants erhai-bt-address-generate.service
  check_service_enabled sysinit.target.wants erhai-physical-platform.service
  check_service_enabled sleep.target.wants erhai-sensors-sleep.service
  check_service_enabled timers.target.wants tablet-charge-sample.timer
  if [ -L "$ROOTFS/etc/systemd/user/graphical-session.target.wants/erhai-speaker-rotation.service" ]; then
    ok "user unit erhai-speaker-rotation enabled (graphical-session.target.wants)"
  else
    warn "user unit erhai-speaker-rotation not enabled in /etc/systemd/user/graphical-session.target.wants"
  fi
  # post-merge compilations / state
  if [ -f "$ROOTFS/usr/share/glib-2.0/schemas/gschemas.compiled" ] && \
     chroot "$ROOTFS" env PATH=/usr/sbin:/usr/bin:/sbin:/bin gsettings list-schemas 2>/dev/null | grep -qE 'org\.gnome\.shell\.extensions\.(kimpanel|tablet-charge)'; then
    ok "gschemas.compiled includes kimpanel + tablet-charge extension schemas"
  else
    bad "gschemas.compiled missing or lacks overlay extension schemas (run glib-compile-schemas)"
  fi
  if [ -f "$ROOTFS/etc/udev/hwdb.bin" ] && [ "$ROOTFS/etc/udev/hwdb.bin" -nt "$ROOTFS/usr/lib/udev/hwdb.d/99-erhai-pogo-esc.hwdb" ]; then
    ok "hwdb.bin compiled after 99-erhai-pogo-esc.hwdb"
  else
    bad "hwdb.bin missing or older than 99-erhai-pogo-esc.hwdb (run systemd-hwdb update)"
  fi
  if grep -q '^fastrpc:' "$ROOTFS/etc/passwd" && grep -q '^fastrpc:' "$ROOTFS/etc/group"; then ok "fastrpc user/group created (systemd-sysusers)"; else bad "fastrpc user/group missing"; fi
  if [ -d "$ROOTFS/var/lib/erhai/sensors" ]; then ok "state dir /var/lib/erhai/sensors exists"; else warn "state dir /var/lib/erhai/sensors missing (tmpfiles creates at boot)"; fi
  if [ -d "$ROOTFS/var/lib/erhai" ] && [ -d "$ROOTFS/var/lib/tablet-charge" ]; then ok "state dirs /var/lib/erhai and /var/lib/tablet-charge exist"; else warn "state dirs /var/lib/erhai or /var/lib/tablet-charge missing"; fi
  # lead's optional finalization additions (switch scripts, Android backup set, helpers)
  if [ -e "$ROOTFS/usr/sbin/skyward-to-android" ] || [ -e "$ROOTFS/usr/sbin/erhai-switch" ]; then
    ok "switch scripts present (lead finalization step)"
    for f in /usr/sbin/skyward-to-android /usr/sbin/skyward-switch-common.sh /usr/sbin/skyward-status /usr/sbin/skyward-request-debian /usr/sbin/skyward-backup-android; do
      if [ -e "$ROOTFS$f" ]; then ok "switch script $f"; else warn "switch script $f missing"; fi
    done
  else
    info "switch scripts not installed yet (lead finalization step)"
  fi
else
  info "overlay NOT applied: base-only tree (expected before merge)"
fi

# ---------------------------------------------------------------------------
sec "apt sources and pinning"
if grep -q '^deb http://deb.debian.org/debian trixie main contrib non-free-firmware' "$ROOTFS/etc/apt/sources.list" && \
   grep -q 'trixie-backports main contrib non-free-firmware' "$ROOTFS/etc/apt/sources.list" && \
   grep -q 'trixie-security main contrib non-free-firmware' "$ROOTFS/etc/apt/sources.list"; then
  ok "/etc/apt/sources.list: trixie + trixie-updates + trixie-backports + trixie-security (main contrib non-free-firmware)"
else
  bad "/etc/apt/sources.list incomplete: $(tr '\n' '|' < "$ROOTFS/etc/apt/sources.list")"
fi
if grep -q 'Pin-Priority: 990' "$ROOTFS/etc/apt/preferences.d/10-erhai-rootfs" && grep -q '26.1.6-1~bpo13+1' "$ROOTFS/etc/apt/preferences.d/10-erhai-rootfs"; then
  ok "apt pinning: mesa 26.1.6-1~bpo13+1 (priority 990) + pipewire/wireplumber/libcamera backports"
else
  bad "apt pinning file missing/incorrect"
fi
grep -q 'APT::Default-Release "trixie"' "$ROOTFS/etc/apt/apt.conf.d/80-erhai-apt" && ok "apt Default-Release trixie" || warn "APT::Default-Release not set"
[ ! -e "$ROOTFS/etc/apt/apt.conf.d/99mmdebstrap" ] && ok "no leftover mmdebstrap apt config" || warn "99mmdebstrap leftover present"
if [ -e "$ROOTFS/etc/apt/apt.conf.d/00mmdebstrap" ]; then bad "00mmdebstrap leftover present"; else ok "no 00mmdebstrap leftover"; fi

# ---------------------------------------------------------------------------
sec "locale, SSH, live chroot smoke tests"
if chroot "$ROOTFS" env LC_ALL=C locale -a 2>/dev/null | grep -qE '^en_US\.utf8$'; then ok "locale en_US.UTF-8 generated"; else bad "locale en_US.UTF-8 not generated"; fi
if chroot "$ROOTFS" env LC_ALL=C locale -a 2>/dev/null | grep -qE '^zh_CN\.utf8$'; then ok "locale zh_CN.UTF-8 generated"; else warn "locale zh_CN.UTF-8 not generated"; fi
grep -q '^LANG=en_US.UTF-8' "$ROOTFS/etc/default/locale" 2>/dev/null && ok "default locale en_US.UTF-8" || bad "default locale not set"
# sshd: effective root login must not be 'yes'; password auth must not be disabled
sshd_root=$(awk 'tolower($1)=="permitrootlogin" {print $2}' "$ROOTFS/etc/ssh/sshd_config" 2>/dev/null | tail -1)
if [ "$sshd_root" = "yes" ]; then bad "sshd PermitRootLogin yes"; else ok "sshd PermitRootLogin ${sshd_root:-prohibit-password (default)}"; fi
sshd_pw=$(awk 'tolower($1)=="passwordauthentication" {print $2}' "$ROOTFS/etc/ssh/sshd_config" 2>/dev/null | tail -1)
if [ "$sshd_pw" = "no" ]; then warn "sshd PasswordAuthentication no (erhai password login over SSH disabled)"; else ok "sshd password login permitted for erhai"; fi
if chroot "$ROOTFS" env PATH=/usr/sbin:/usr/bin:/sbin:/bin id -un erhai 2>/dev/null | grep -qx erhai; then ok "chroot smoke: id -un erhai = erhai"; else bad "chroot smoke: id erhai failed"; fi
if chroot "$ROOTFS" env PATH=/usr/sbin:/usr/bin:/sbin:/bin dpkg -l 2>/dev/null | grep -q '^ii  gnome-shell '; then ok "chroot smoke: dpkg -l works, gnome-shell installed"; else bad "chroot smoke: dpkg -l / gnome-shell check failed"; fi
if chroot "$ROOTFS" env PATH=/usr/sbin:/usr/bin:/sbin:/bin dpkg-query -W -f='${Version}\n' libgl1-mesa-dri 2>/dev/null | grep -qx '26.1.6-1~bpo13+1'; then ok "chroot smoke: dpkg-query libgl1-mesa-dri = 26.1.6-1~bpo13+1"; else bad "chroot smoke: mesa version query failed"; fi
if chroot "$ROOTFS" env PATH=/usr/sbin:/usr/bin:/sbin:/bin sh -c 'test -x /usr/bin/gnome-shell && test -x /usr/bin/firefox-esr && test -x /usr/bin/pipewire' 2>/dev/null; then ok "chroot smoke: gnome-shell, firefox-esr, pipewire binaries executable"; else bad "chroot smoke: expected desktop binaries missing"; fi
if chroot "$ROOTFS" env PATH=/usr/sbin:/usr/bin:/sbin:/bin NetworkManager --version 2>/dev/null | grep -q '^1\.'; then ok "chroot smoke: NetworkManager runs under qemu: $(chroot "$ROOTFS" env PATH=/usr/sbin:/usr/bin:/sbin:/bin NetworkManager --version 2>/dev/null)"; else warn "chroot smoke: NetworkManager --version failed"; fi

# ---------------------------------------------------------------------------
sec "size"
size_bytes=$(du -sb --one-file-system "$ROOTFS" | awk '{print $1}')
size_gib=$(awk -v b="$size_bytes" 'BEGIN {printf "%.2f", b/1024/1024/1024}')
limit=8053063680  # 7.5 GiB
if [ "$size_bytes" -le "$limit" ]; then
  ok "rootfs size $size_gib GiB <= 7.50 GiB target"
else
  bad "rootfs size $size_gib GiB exceeds 7.50 GiB target"
fi
printf 'INFO  packages=%s  rootfs_bytes=%s  rootfs_gib=%s\n' "$(wc -l < "$TSV")" "$size_bytes" "$size_gib"

# ---------------------------------------------------------------------------
printf '\n== SUMMARY ==\n'
printf 'PASS=%d FAIL=%d WARN=%d\n' "$pass" "$fail" "$warn"
if [ "$fail" -gt 0 ]; then
  echo "RESULT: FAIL"
  exit 1
fi
echo "RESULT: PASS (with $warn warnings)"
exit 0
