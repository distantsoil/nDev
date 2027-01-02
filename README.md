# nDev

<p align="center">
  <a href="social-preview.png"><img src="assets/social/ndev-readme-banner.png" alt="nDev: Developer tools for Gen5W with NEMESIS. View the social preview." width="100%"></a>
</p>

<p align="center">
  <a href="https://github.com/xwtk/hmg_nemesis"><img src="https://img.shields.io/badge/NEMESIS-hmg__nemesis-80E8BA?style=for-the-badge&amp;logo=github&amp;logoColor=white" alt="NEMESIS on GitHub" height="56"></a>
  <a href="#compatibility"><img src="https://img.shields.io/badge/compatibility-any%20unit-2F6B75?style=for-the-badge" alt="Compatibility" height="56"></a>
  <a href="#build"><img src="https://img.shields.io/badge/local-build-85DEED?style=for-the-badge" alt="Local build" height="56"></a>
</p>

<p align="center">
  <a href="https://github.com/sponsors/distantsoil"><img src="https://img.shields.io/badge/Sponsor-GitHub-ea4aaa?style=for-the-badge&amp;logo=githubsponsors&amp;logoColor=white" alt="Sponsor on GitHub" height="28"></a>
  <a href="https://ko-fi.com/distantsoil"><img src="https://img.shields.io/badge/Support-Ko--fi-d13b20?style=for-the-badge&amp;logo=kofi&amp;logoColor=white" alt="Support Mark on Ko-fi" height="28"></a>
  <a href="https://donate.stripe.com/00wfZg3Hhgk3bV5eFw3Je00"><img src="https://img.shields.io/badge/Donate-Stripe-635bcb?style=for-the-badge&amp;logo=stripe&amp;logoColor=white" alt="Donate with Stripe" height="28"></a>
</p>

<p align="center">
  <a href="#build"><img src="https://img.shields.io/badge/built_with-Java-E8A33D?logo=openjdk&amp;logoColor=white" alt="Built with Java"></a>
  <a href="#compatibility"><img src="https://img.shields.io/badge/Gen5W-Android_4.4.2-333?logo=android&amp;logoColor=80E8BA" alt="Gen5W running Android 4.4.2"></a>
  <a href="https://github.com/xwtk/hmg_nemesis"><img src="https://img.shields.io/badge/NEMESIS-1.18.0%2B-80E8BA" alt="Requires NEMESIS 1.18.0 or later"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL_3.0-blue" alt="License: AGPL 3.0"></a>
  <a href="https://github.com/distantsoil/ndev"><img src="https://img.shields.io/badge/source-GitHub-181717?logo=github" alt="nDev source on GitHub"></a>
</p>

nDev is a [NEMESIS](https://github.com/xwtk/hmg_nemesis) package that adds developer controls to a Gen5W head unit: a dashboard with live status tiles, Wi-Fi and ADB after restart, opt-in Developer launch on power-on, bounded USB log capture, steering-wheel screenshots, a log viewer, system status and diagnostics, keep-awake, and reboot. It is its own app (`id=ndev`) and does not change `hmg_nemesis`.

**nDev 1.1.1** uses the package ID `ndev`. The package accepts any supported unit (`os=any`, `models=any`) and requires NEMESIS 1.18.0 or later (`depends=usb-handler@>=1.18.0`). It supports both 8-inch (853 × 480 dp) and 10.25-inch (1280 × 480 dp) panels. Check [compatibility](#compatibility) before installing. GitHub's **Download ZIP** contains source code, not a NEMESIS package.

## Screenshots

Taken from the app on an Android 4.4.2 emulator at each panel's size, with sample NEMESIS data.

| 10.25-inch (1920 × 720) | |
|---|---|
| ![Dashboard with live tiles](assets/screenshots/dashboard.png) | ![Recording logs with size and time limits](assets/screenshots/recording.png) |
| ![After restart settings](assets/screenshots/after-restart.png) | ![Log viewer](assets/screenshots/logs.png) |
| ![System status](assets/screenshots/status.png) | ![About nDev](assets/screenshots/about.png) |

| 8-inch (1280 × 720) | |
|---|---|
| ![Dashboard on an 8-inch panel](assets/screenshots/dashboard-8in.png) | ![Recording settings on an 8-inch panel](assets/screenshots/recording-8in.png) |

## Interface

The app opens from **NEMESIS Manager > My Packages > nDev > Launch** or from the shortcut drawer. There is no hidden gesture: installing the package is the gate.

- **Welcome** appears on first run (when `welcome_seen=0`; this includes the first launch after updating from 1.0.0). It states the three safety points — Wi-Fi and auto-open wait for the next boot, ADB applies now and after restart, and logs are not redacted — and has **About nDev** and **Continue**. Continue sets `welcome_seen=1` and opens the Dashboard.
- **Dashboard** shows four live tiles: **Wi-Fi after restart**, **ADB over USB / Wi-Fi**, **Record logs to USB**, and **USB drive**. Below them are **More · All settings**, **Diagnostic bundle** (opens the Capture hub), **Logs**, **System status**, and **About nDev**. Tapping a tile opens its settings group. Tiles and rows refresh while the screen is open; a warning appears when the nDev service is stopped or its live state cannot be read.
- **Capture a problem** (opened by Diagnostic bundle) has **Diagnostic bundle** with **Save**, **Copy logs to USB** (opens the Log viewer), and **Prepare for debugging** (opens All settings > After restart). On narrow panels it also shows the USB drive and record-log tiles.
- **Bundle progress** shows a spinner and elapsed time, and states that the bundle cannot be cancelled and that you may leave the screen. When it finishes it shows **Saved** or **Not saved**, the folder name or failure reason, a review warning, and buttons to **Try again**, open **Logs**, or return to the **Dashboard**. There is no percentage progress.
- **All settings** groups are **Appearance** (Layout style, About nDev), **After restart** (Wi-Fi after restart, ADB over USB, ADB over Wi-Fi, Open after power-on), **Logs** (Record logs to USB, Stop recording, Recording size limit, Recording time limit, Steering-wheel screenshot, Logs), **Diagnostics** (Diagnostic bundle, System status, Services, Storage, Network, LivePatch self-test), and **Power** (Keep screen awake, Reboot unit).
- Turning a switch **on** asks for confirmation; turning it **off** applies immediately. ADB, recording and keep-awake state are read back from the service, and so is the result of the last steering-wheel screenshot.
- On wide panels (1000 dp or wider, such as 10.25-inch 1280 × 480 dp) the Dashboard splits tiles and actions into two columns, All settings uses a vertical group rail, and Capture/Progress/Settings show a **Live status** rail; on 8-inch 853 × 480 dp panels content is stacked with horizontal group tabs. The Welcome, Logs, Status and About screens also adapt to the available width.
- **About nDev** shows the app version, package ID, author, AGPL 3.0 license, source address, requirements (NEMESIS 1.18.0+, USB handler 1.18.0+, Android 4.4.2/API 19), and sponsor QR codes for GitHub Sponsors, Ko-fi, and Stripe. It makes no network requests.
- **Layout style** controls the look and applies immediately to every screen. **ccNC style** is the default (`ccnc_style=1`): flat dark surfaces with squared corners, bundled Roboto fonts, and a blue accent. **Standard** (`ccnc_style=0`) keeps the earlier rounded look with the system sans-serif font.

## Features

### After restart

- **Wi-Fi after restart** is off by default. Switching it on never changes the radio in the current boot: only a choice saved during an earlier boot is acted on, at most once, and only within five minutes of a cold boot. nDev skips personal hotspots and requires evidence that a projection hotspot is idle before asking it to stop. It waits for confirmed shutdown before starting client Wi-Fi. Once the stop has been sent, nDev finishes the switch even if the option is turned off or the service stops meanwhile, because stopping halfway would leave no radio. The tile/row shows the current IP address when available. Turning the option off cancels future attempts without disconnecting the current network.
- **Paused Wi-Fi startup** means a requested change was not confirmed. nDev will not try again after a reboot. The row shows the last reason and asks you to switch the option off and on to allow another attempt at the next boot.
- The controller requests client mode with the existing saved Wi-Fi preference. If the firmware lacks this control, nDev skips automation. Stopping a projection hotspot makes Android save the hotspot as off. nDev reads the saved value first, leaves the radio alone if it cannot, and puts the value back as soon as its check ends, so later boots start the hotspot as stock does and do not depend on nDev to bring a radio up. If power is lost between the stop and that write, the next boot starts without the hotspot and with client Wi-Fi paused, and nDev puts the value back during that boot. It sends no radio command to do so, and does not bring the hotspot back in the current boot. Installing or updating always turns the nDev Wi-Fi option off.
- **ADB over USB** and **ADB over Wi-Fi** apply **now and after restart**. They call the core commands `nemesis adb usb-on` and `nemesis adb tcp-on`, and record whether nDev enabled them so disabling restores only what nDev turned on. If ADB was turned on outside nDev, the row shows it as active and nDev leaves it on.
  - **ADB over USB** makes USB drives unrecognized right away, for as long as it is on, so screenshots, logs and bundles cannot be saved. The USB drive tile shows **Unavailable** with that reason. Use a male-to-male USB cable to a computer.
  - **ADB over Wi-Fi** needs Wi-Fi, opens port 5555 to the local network, and may stop wireless projection from working. The row shows the address to connect to when available.
  - Reboot stops both until the unit boots again and the service re-applies them.
- **Open after power-on** is opt-in and off by default; enabling it asks for confirmation. After Android boot completes, it opens the app once per boot. The setting applies on the next boot, and a service restart in the same boot does not open it again. It is tied to a full boot, not a wake from sleep.

### Logs and capture

- **Record logs to USB** watches `/proc/mounts` for a `/dev/block/*` USB mount, then writes `NEMESIS-logs-YYYYmmdd-HHMMSS/` with main/system/radio/events logcat streams, a crash stream when the unit exposes `/dev/log/crash`, and a kernel log (dmesg snapshot plus `/dev/kmsg` when readable). Capture starts when a drive is connected and continues while the drive is present. There is no rotation; full logs can be hundreds of MB per hour.
- **Recording limits** stop the capture automatically:
  - **Recording size limit** (folder size): No limit, 256 MB, 1 GB, or 2 GB.
  - **Recording time limit** (elapsed uptime since start): No limit, 15 min, or 60 min.
  - When a limit is reached, the row shows **Stopped: recording limit reached** and the limit holds through service restarts until recording is switched off and on again. Switching recording off and on starts a new recording.
- **Stop recording** appears while recording. It turns recording off immediately; wait until the row shows **Off** before unplugging the USB drive.
- Recording also stops when the USB drive disappears or has less than 256 MB free. Unplugging while recording can lose the last couple of seconds; a drive with less than 256 MB free shows **Stopped: low space**. With no drive it shows **Waiting for a USB drive**; while ADB over USB is on it shows that USB drives are unavailable. A limit that cannot be measured does not stop the recording, and the free-space floor still applies.
- **1.1.0 only:** switching recording off left the kernel log writing to the USB drive until the drive was removed or the unit restarted. Fixed in 1.1.1. After updating, restart the unit once if you recorded logs since it last started.
- **If one log ends early** while the others go on, nDev starts it again, at most every 30 seconds, and notes it in `09-errors.log`. The log can then repeat some lines. Once its file has passed about 1 GB it goes on in a new one, such as `main-2.log`, because FAT32 ends a file at 4 GB. While an Android log stays down the row shows **Some logs stopped**. Each try for the kernel log also saves a new `dmesg` snapshot.
- **Wi-Fi boot trace** saves the radio states and decisions of a Wi-Fi startup check to `nDev-WiFi-<timestamp>-<boot id>/wifi.log` on a USB drive, including whether an address and ADB followed. If nDev requested a radio change, it also saves snapshots of the main/system/radio/events Android logs, the kernel log and the Wi-Fi service state (`dumpsys wifi`) to the same folder; these can contain network names. The trace waits up to about a minute for a drive that mounts late. This does not need ADB or continuous logging. No USB drive means nothing is saved. Log buffers are short, so for a complete record enable **Record logs to USB** before rebooting.
- **Steering-wheel screenshot** is off by default on a fresh install. When enabled, hold the steering-wheel Mute key for 2 seconds and let go to capture a screenshot from anywhere; a short press is unchanged. The PNG is saved only to the USB root as `ndev-screenshot-YYYYmmdd-HHMMSS.png` and the result is reported as the last screenshot in All settings > Logs. Screenshots are never saved to internal storage; no USB drive or ADB over USB prevents the save. There is no in-app screenshot button. The service must be running for the key watcher to work. In 1.0.0 it was on by default but never worked; the update to 1.1.0 switches it off once, and later updates keep your choice.
- **Logs** (Log viewer) lists **Recorded logs**, **Wi-Fi startup trace**, **nDev and NEMESIS**, and **Package logs** with folder/size details. Selecting one shows the last 200 lines of the newest files (at most 64 KB, from the newest 8 files). **Refresh** reloads the list and selected log; failures and timeouts show the error and use Refresh to try again.
- **Logs are not redacted.** The privacy notice sits next to **Copy whole log to USB**: logs may contain network names, addresses, phone names and device identifiers. The copy button writes a new `nDev-logs-<timestamp>/` folder on the USB drive with a README and whichever of `recorder/`, `wifi/`, `ndev/`, `packages/` and `hmgapi/` have files. It refuses if the drive lacks free space (16 MB reserve), skips re-copying an existing recorded-log folder larger than 256 MB because it is already on the same drive, and warns if the copy takes longer than 5 minutes. If the drive is unplugged mid-copy it stops and reports the copy may be incomplete.

### Diagnostics and status

- All status views are **read-only** and list values are capped so they load quickly.
- **Diagnostic bundle** writes `NEMESIS-diag-YYYYmmdd-HHMMSS/` on the USB drive:
  - `00-README.txt`, `00-started.txt`
  - `01-identity.txt` (`getprop`)
  - `02-state.txt` (NEMESIS version, health, packages, services, LivePatch, ADB, storage, nDev settings and stream state)
  - `03-services.txt`, `04-storage.txt`, `05-network.txt`
  - `06-queue.txt` (NEMESIS job queue)
  - `07-ndev.txt` (nDev live state, Wi-Fi markers and last screenshot result)
  - `08-wifi-trace.txt` (end of the last Wi-Fi startup trace when present on the drive)
  - `09-errors.log` (messages from the commands, often empty)
  - `10-update.txt` (last NEMESIS update result and backup)
  - `11-log-files.txt` (names and sizes in `/data/nemesis/logs`)
  - `12-usb-session.txt` (end of the USB session log)
  - `20-nemesis-log.txt`, `21-logcat.txt`, `22-events.txt`, `23-dmesg.txt`
  - `24-screen.png` when `screencap` is available
  - `logs/` copy of `/data/nemesis/logs` when present
  - Bundles are not redacted and contain device identifiers; review before sharing.
- **System status** reads from `bin/ndev-status.sh` and has **Refresh** and **Retry** on failure or timeout, plus **Copy to USB** to write `NEMESIS-status-<timestamp>.txt`. Sections are:
  - **NEMESIS**: version, uptime in minutes, health/safe mode, suspect package, failed services, last update result and update backup.
  - **LivePatch**: wrapper installed, outputs mounted/farmed, safe mode.
  - **System**: connections (Wi-Fi and ADB), free `/data`, extra storage on `/oem_data`, NEMESIS storage mount, apps folder location, installed and damaged packages, USB drive, log recording state, nDev service, Wi-Fi startup phase/reason/markers, last screenshot.
  - **Hygiene**: files and directories writable by every app, settings readable by apps, names of secret-looking setting keys (values are not printed), and CAP_NET_ADMIN per running service.
  - **Mods**: LivePatch targets.
  - **HmgApi**: HMG-API installed state and mod ids/versions/enabled state.
  - **Epp**: EPP switches with values and owning packages.
  - **Platform**: whether Linux lists a TEE (secure world) device (**Listed** or **Not listed**; the name does not tell whether it is OP-TEE), network interfaces, saved Wi-Fi/hotspot settings, hotspot client count, custom firewall chains, CarPlay and Android Auto processes.
  - Wide panels (1000 dp or wider) show two balanced columns; 8-inch panels keep a single-column list.
- **OP-TEE's own log is not captured, on purpose.** Once OP-TEE is told to dump its log it does not stop by itself, and that usually resets the whole board. nDev only looks for the device's name and never opens it. Messages about OP-TEE that Linux writes to the kernel log are recorded like any others.
- **Services**, **Storage**, and **Network** open read-only views from `bin/ndev-tools.sh` with **Refresh** and **Retry** on failure. Storage adds an overall stacked usage bar plus colored Data, NEMESIS storage, and Free legend and per-row usage bars; Services and Network remain `Name | Value` lists.
- **LivePatch self-test** asks for confirmation, runs `nemesis livepatch selftest` without changing anything, and shows the command output and exit code in a dialog.

### Power

- **Keep screen awake** writes the `stay_awake` setting (default `0`), asks for confirmation before turning on, keeps the display on while enabled, and restores the previous `stay_on_while_plugged_in` value when turned off or uninstalled. If the prior value could not be read, turning it off uses `svc power stayon false`.
- **Reboot unit** asks for confirmation, restarts the head unit through `nemesis reboot nDev`, and reports if the command fails. Wi-Fi and ADB stop until the unit boots again.

### Settings keys

Settings live in `/data/nemesis/ndev/settings` as `key=value` lines and are written by the app through `nemesis root -c`; without NEMESIS (a phone or emulator) the app runs in preview mode using local state. There are 12 keys:

| Key | Default | Meaning |
| --- | --- | --- |
| `ccnc_style` | `1` | `1` ccNC style, `0` Standard |
| `welcome_seen` | `0` | `1` after Continue on Welcome |
| `wifi` | `0` | Wi-Fi after restart; arms only a choice saved before the next boot |
| `adb_usb` | `0` | ADB over USB, applied now and after restart |
| `adb_tcp` | `0` | ADB over Wi-Fi, applied now and after restart |
| `open_on_boot` | `0` | Open nDev after power-on |
| `record_logs` | `0` | Record logs to USB |
| `record_cap_mb` | `0` | Size limit: `0`, `256`, `1024`, `2048` |
| `record_cap_min` | `0` | Time limit: `0`, `15`, `60` |
| `mute_shot` | `0` | Steering-wheel Mute long-press screenshot |
| `stay_awake` | `0` | Keep screen awake while plugged in |
| `logcat_big` | `0` | Accepted and applied by the service, but no longer shown in the app |

The old **Larger logcat buffers** row has been removed from the UI because the Gen5W Android 4.4 `logcat` does not expose `-G`. The `logcat_big` setting key is still accepted so existing settings remain valid.

## Compatibility

- **Head unit:** Gen5W running Android 4.4.2 (API 19). The package declares `os=any` and `models=any`, so it applies no car or model restriction. The store listing alone cannot confirm compatibility.
- **Panels:** supports 8-inch 853 × 480 dp and 10.25-inch 1280 × 480 dp layouts; widths of 1000 dp or more use the wide layout.
- **Requirements:** NEMESIS 1.18.0 or later and the NEMESIS USB handler `>=1.18.0` (`depends=usb-handler@>=1.18.0`). Log capture and diagnostic tools also rely on the core commands shipped with NEMESIS; the app uses `nemesis root -c`, `nemesis adb`, `nemesis service list`, `nemesis livepatch status/selftest`, `nemesis reboot nDev`, `nemesis pkg-list`, `nemesis queue list`, `nemesis log dump`, `nemesis health`, `nemesis storage`, and `nemesis version`.
- **Validated on a head unit (Kia EV6, 10.25-inch, 1.1.0):** installing the update, the root service and the steering-wheel screenshot.
- **Not yet validated on hardware:** Log recording with its limits and restarts, the Log viewer and log copies, the diagnostic bundle, the TEE device line and the 8-inch layout. Keep screen awake, Reboot unit, ADB and Wi-Fi switching have host checks only. Verify each action on your unit before relying on it, and keep a way to restart or recover the unit.
- **Wi-Fi and wireless projection:** Experimental. Client Wi-Fi can prevent wireless CarPlay or Android Auto from connecting. The idle check is a snapshot, not a lock against a phone connecting during a switch. If the firmware cannot report hotspot mode or attached devices, nDev leaves a running hotspot alone. The unit's saved station list can still name a phone that was connected when it last lost power; nDev then treats the hotspot as in use and leaves it alone until a phone has joined and left again. Radio startup is not proof of a network connection or working ADB. Test only while parked with an independent recovery path.
- **USB:** Log capture, screenshots, bundles and log copies only accept `/dev/block/*` mounts under `/storage/usbN`, `/mnt/media_rw/usb*`, `/storage/udiskN` or `/mnt/udiskN`, and save only to the USB drive, never internal storage. Low-space detection reads the unit's `df` free-space output and handles plain KB and `K`/`M`/`G` suffixes; if the value cannot be read, capture continues without the free-space limit. ADB over USB makes the drive unavailable while enabled. The steering-wheel watcher needs `/system/bin/getevent` (overridable only for tests) and the ndevd service running.

## Install

Build the package, then install `dist/ndev.zip` like any NEMESIS package (from USB or with `nemesis install`). The package registers the app `com.nemesis.ndev/.MainActivity` (Android versionCode 15) and one root service, `ndev/ndevd`.

After install, NEMESIS starts `svc/ndevd.sh` at boot and restarts it if it crashes. The install/update hook `scripts/post.sh` forces `wifi=0`, removes Wi-Fi markers and pending state, and adds any missing settings keys with their defaults while keeping saved values. The one exception is `mute_shot`, which an update from 1.0.0 switches off.

Uninstall stops capture and the key watcher, restores the saved hotspot value if nDev had changed it, restores owned ADB, logcat and keep-awake settings without switching live Wi-Fi, and removes nDev's settings and state. An update keeps your toggles, ADB, logcat size, recording limits and keep-awake, and always switches the Wi-Fi option off and disarms it. NEMESIS runs the **previous version's** uninstall hook on update, so updating from a version before 1.0.0 still resets the toggles and can disconnect ADB.

## Build

The app builds with the Android SDK, build-tools, a platform JAR (the script prefers `android-30` and falls back to another installed platform) and JDK 8+ or newer, without Gradle.

```text
make app       # builds app/nDev.apk and bin/wifi-boot.jar
make package   # builds dist/ndev.zip
make clean     # removes build outputs
```

The app version comes from `package-version` in `NEMESIS.data`; Android `versionCode` is 15 in `native/app/AndroidManifest.xml`. `native/app/build.sh` uses a local `.ndev.keystore` (ignored) unless `NDEV_KEYSTORE`, `NDEV_KEY_ALIAS` and `NDEV_KEY_PASS` are set. Use a stable signing key for releases; an update must be signed with the same key as the installed app. `tools/make_package.py` validates the manifest and package limits (short description ≤ 64 characters, detailed description ≤ 256) before writing the zip.

The icon source is `assets/ndev.svg`. `files/icon.png` is the 256 × 256 master; the launcher icons under `native/app/res/drawable-*/ic_launcher.png` are generated from it at Android densities. Run `python tools/make_social_preview.py` with Pillow to regenerate the [README banner](assets/social/ndev-readme-banner.png) (1600 × 560) and [social preview](social-preview.png) (1280 × 640). The ccNC style bundles `Roboto-Regular.ttf` and `Roboto-Bold.ttf` under `native/app/assets/fonts/`, and the About sponsor QR images under `native/app/res/drawable-nodpi/`.

## Local checks

```text
make test
```

`make test` runs:

```text
python3 tests/test_package.py
bash tests/test_auto_open.sh
sh tests/test_service_fixes.sh
sh tests/test_wifi_boot.sh
sh tests/test_ndev_tools.sh
sh tests/test_hotkey.sh
```

`tests/test_package.py` checks the package manifest, required scripts, built APK, launcher resources and radio helper. `tests/test_wifi_boot.sh` simulates radio transitions, failed and interrupted switches, sleep, the save command that arms Wi-Fi, the boot gate, USB tracing and the saved-setting restore; it compiles `native/WifiBoot.java`, `tests/WifiBootTest.java`, `Ndev.java` and `tests/NdevSaveTest.java`, so it needs JDK and an Android platform JAR (`ANDROID_HOME`). `tests/test_auto_open.sh` covers the auto-open boot logic, the service marker and a reached recording limit across service restarts. `tests/test_service_fixes.sh` covers `df`/`ls` parsing, settings defaults, recording limits and Stop, `stay_awake` marker handling, and what install/update/uninstall keep. `tests/test_ndev_tools.sh` covers Services, Storage, Network, logs list/read/copy, status hygiene/mods/platform sections, the diagnostic bundle and screenshots. `tests/test_hotkey.sh` covers the long-press mute screenshot watcher and the default-off check. `make test` needs Python 3, `make`, `bash`/`sh` and JDK; on Windows without those tools, run the individual commands above in Git Bash/WSL or another compatible shell. These host checks do not validate head-unit runtime behavior.

## Credits

[Mark Crowle-Groves (distantsoil)](https://github.com/distantsoil) created nDev for [NEMESIS](https://github.com/xwtk/hmg_nemesis).

## License

Copyright 2026 distantsoil. From version 1.1.0, nDev is licensed under the [GNU Affero General Public License, version 3 only](LICENSE) (`AGPL-3.0-only`). If you share a modified nDev, you must share its source under the same license. Version 1.0.0 was released under Apache 2.0, and copies of it stay under that license.

The bundled Roboto fonts are Copyright 2015 Google Inc., under [Apache 2.0](licenses/Roboto-Apache-2.0.txt). Both license files ship in the NEMESIS package.

## Notes

- The default app build is signed with a local development key; replace it with a stable release key before publishing.
- Diagnostic bundles, log copies, raw logs and screenshots contain device identifiers and are not redacted. Review them before sharing.
- The stock launcher may still be starting during auto-open; confirm nDev remains visible after boot on the target unit.
- Wi-Fi startup, ADB, keep-awake and log recording have not been validated on a head unit; keep an independent recovery path when testing.
