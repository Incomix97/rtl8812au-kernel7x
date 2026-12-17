# rtl8812au for Linux 7.x

A patch for the [aircrack-ng rtl8812au driver](https://github.com/aircrack-ng/rtl8812au) (module `88XXau`) so it builds and runs on Linux 7.0 to 7.4 and a DKMS installer. Made for the Alfa AWUS036ACH (USB `0bda:8812`), and it applies to other RTL8812AU adapters as well.

The patch applies to upstream commit [`7344855`](https://github.com/aircrack-ng/rtl8812au/commit/734485506a30d6237c2deaad666a19f8ca5379f2) (v5.6.4.2). Instead of version checks, the build reads the target kernel's headers to decide which API to use. So one source tree builds on every 7.x kernel, and DKMS rebuilds it on each kernel update.

## Install

Debian, Ubuntu, Pop!_OS, Mint and other distros that use `apt` and DKMS:

```bash
git clone https://github.com/Incomix97/rtl8812au-kernel7x.git
cd rtl8812au-kernel7x
sudo bash install-alfa-driver.sh
```

The installer:
1. Removes any earlier DKMS copy of this driver.
2. Clones upstream at the tested commit and applies `rtl8812au-kernel7.x-fixes.patch`.
3. Installs it with DKMS as `realtek-rtl88xxau`.
4. Blacklists the in-kernel `rtw88_8812au` driver and loads `88XXau`.

To go back to the in-kernel driver:

```bash
sudo bash install-alfa-driver.sh --revert
```

With Secure Boot on, DKMS signs the module with its MOK key. Enroll that key once if your system asks for it.

## What the patch changes

### Kernel API

| Kernel | Change handled |
|---|---|
| 6.16 | `radio_idx` arguments; timer API renames (`timer_container_of`, `timer_delete*`). |
| 7.0 | The kbuild fallback to `EXTRA_CFLAGS` was removed, so the build now uses `ccflags-y`. |
| 7.1 | Key and station operations, `cfg80211_new_sta` and `cfg80211_del_sta` take a `wireless_dev`. |
| 7.2 | `remain_on_channel` gains `rx_addr`; `strncpy` was removed. |
| 7.3 | cfg80211 assigns the remain-on-channel and mgmt_tx cookies. |
| 7.4 | `enum nl80211_key_type` replaces `bool pairwise`; `ndo_do_ioctl` was removed (now `ndo_siocdevprivate`). |

### Bugs fixed

- **TX power control was cosmetic on the 8812A.** `iw dev ... set txpower` only changed the number `iw` reported; the radio stayed at its calibrated level. Now:
  - `fixed`, `limit` and `auto` set the chip's TX gain index, in 0.5 dB steps up to index 63;
  - `iw` reports the index actually in use;
  - `transmit_power_boost` and `transmit_power_override` are exposed as module parameters.
- **Any local user could write to the chip.** Odd-numbered (GET) private wireless ioctls skip the kernel's `CAP_NET_ADMIN` check. That let unprivileged users write registers and efuse (MAC, calibration), start MP continuous-TX mode, or overflow a stack VLA. These ioctls now require `CAP_NET_ADMIN`, and the argument length is capped.
- **World-writable `/proc/net/rtl88XXau/*`.** The files were mode `0666`, and `sec_cam` exposed live encryption keys. They are now `0644`, with the key files `0600`.
- **UBSAN `array-index-out-of-bounds` reports** at association and key install. Trailing `[0]`/`[1]` arrays were converted to flexible arrays.
- **`seq_file: buggy .next function proc_next_tx_power_idx`** kernel warning.
- **`sprintf` calls whose source and destination overlap** in `ioctl_mp.c`.

## Testing status

- **Compile-checked** against 7.0, 7.1, 7.2, 7.3 and 7.4-rc7 headers, with 0 errors.
- **Built, installed and running** on a 7.2 kernel with an RTL8812AU adapter. Confirmed there:
  - it connects with WPA2 and logs no kernel warnings;
  - the new `/proc` permissions apply;
  - the `seq_file` warning is gone;
  - `iw` reports the real TX power.
- **Not yet confirmed on hardware with this patch:** injection, and TX power register changes. Reports are welcome.

## License

GPL-2.0, the same as the upstream driver. The driver is © Realtek and the aircrack-ng contributors. This repository adds a patch and an install script.
