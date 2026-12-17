#!/usr/bin/env bash
# Install the aircrack-ng rtl8812au driver (module 88XXau) for the Alfa
# AWUS036ACH (RTL8812AU, USB 0bda:8812) on Linux 7.x, patched with
# rtl8812au-kernel7.x-fixes.patch from this folder, via DKMS. The patch
# probes the kernel's headers at build time, so the same source builds on
# 7.0 through 7.4.
#
#   sudo bash install-alfa-driver.sh            install / reinstall
#   sudo bash install-alfa-driver.sh --revert   go back to the in-kernel rtw88 driver
#
# DKMS rebuilds the module automatically for each new kernel. If a future
# kernel breaks the build again, the log is under /var/lib/dkms/realtek-rtl88xxau/.
set -euo pipefail

REPO=https://github.com/aircrack-ng/rtl8812au.git
COMMIT=734485506a30d6237c2deaad666a19f8ca5379f2   # upstream v5.6.4.2 head, 2026-03-17 (tested)
PKG=realtek-rtl88xxau
VER=5.6.4.2~20230501                             # from the repo's dkms.conf
KVER=${KVER:-$(uname -r)}
BLACKLIST=/etc/modprobe.d/blacklist-rtw88-alfa.conf
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PATCH=$HERE/rtl8812au-kernel7.x-fixes.patch

log() { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || exec sudo --preserve-env=KVER bash "$0" "$@"

remove_dkms() {
    # Clean out every earlier install of this driver, under either DKMS name.
    local entry
    for entry in $(dkms status 2>/dev/null | grep -Eo '^(realtek-rtl88xxau|8812au|rtl8812au)/[^,:]+' | sort -u); do
        log "Removing old DKMS entry $entry"
        dkms remove "$entry" --all || true
    done
    rm -rf /usr/src/realtek-rtl88xxau-* /usr/src/8812au-* /usr/src/rtl8812au-*
}

swap_to() {
    # $1 = module to load for the adapter; unloads the other driver first.
    if [[ $1 == 88XXau ]]; then
        modprobe -r rtw88_8812au 2>/dev/null || true
        modprobe -r 88XXau 2>/dev/null || true
        modprobe 88XXau
    else
        modprobe -r 88XXau 2>/dev/null || true
        modprobe rtw88_8812au
    fi
    sleep 4
}

if [[ ${1:-} == --revert ]]; then
    log "Reverting to the in-kernel rtw88 driver"
    rm -f "$BLACKLIST"
    remove_dkms
    update-initramfs -u -k "$KVER"
    swap_to rtw88_8812au
    ip -br link | grep -E '^wlx|^wlan' || true
    log "Reverted."
    exit 0
fi

[[ -f $PATCH ]] || die "patch not found: $PATCH"

log "Checking build dependencies for kernel $KVER"
missing=()
for p in dkms git build-essential "linux-headers-$KVER"; do
    dpkg -s "$p" >/dev/null 2>&1 || missing+=("$p")
done
if ((${#missing[@]})); then
    apt-get update
    apt-get install -y "${missing[@]}"
fi

remove_dkms

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

log "Downloading aircrack-ng/rtl8812au"
git clone -q "$REPO" "$WORK/src"
git -C "$WORK/src" checkout -q "$COMMIT"

log "Applying kernel 7.x patch"
git -C "$WORK/src" apply --check "$PATCH" || die "patch does not apply to $COMMIT"
git -C "$WORK/src" apply "$PATCH"

log "Installing into DKMS as $PKG/$VER"
rm -rf "$WORK/src/.git"
cp -a "$WORK/src" "/usr/src/$PKG-$VER"
dkms add -m "$PKG" -v "$VER"
if ! dkms install -m "$PKG" -v "$VER" -k "$KVER"; then
    die "DKMS build failed; see /var/lib/dkms/$PKG/$VER/build/make.log"
fi

log "Stopping the in-kernel rtw88_8812au driver from claiming the Alfa"
cat > "$BLACKLIST" <<'EOF'
# Alfa AWUS036ACH: use the aircrack-ng 88XXau driver (monitor mode, injection,
# full TX power) instead of the in-kernel rtw88 driver.
blacklist rtw88_8812au
EOF
update-initramfs -u -k "$KVER"

if [[ $KVER == "$(uname -r)" ]]; then
    log "Switching the adapter to 88XXau (Wi-Fi on the Alfa drops for a few seconds)"
    swap_to 88XXau
    lsmod | grep -E '^88XXau' || die "88XXau did not load; run: sudo bash $0 --revert"
    for dev in /sys/class/net/*; do
        [[ $(basename "$(readlink -f "$dev/device/driver/module" 2>/dev/null)") == 88XXau ]] || continue
        log "Alfa is up as $(basename "$dev") on the 88XXau driver"
    done
fi

log "Done. DKMS status:"
dkms status -m "$PKG"
