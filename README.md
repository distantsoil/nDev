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
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache_2.0-blue" alt="License: Apache 2.0"></a>
  <a href="https://github.com/distantsoil/ndev"><img src="https://img.shields.io/badge/source-GitHub-181717?logo=github" alt="nDev source on GitHub"></a>
</p>

nDev is a [NEMESIS](https://github.com/xwtk/hmg_nemesis) package that adds developer controls to a Gen5W head unit: Wi-Fi and ADB after restart, opt-in Developer launch on power-on, continuous USB log capture, screenshots, a diagnostic bundle, service/storage/network views, keep-awake, and reboot. It is its own app (`id=ndev`) and does not change `hmg_nemesis`.

**nDev 1.0.0** uses the package ID `ndev`. The package accepts any supported unit (`os=any`, `models=any`) and requires NEMESIS 1.18.0 or later (`depends=usb-handler@>=1.18.0`). Check [compatibility](#compatibility) before installing. GitHub's **Download ZIP** contains source code, not a NEMESIS package.

## Tabs and features

The app opens from **NEMESIS Manager > My Packages > nDev > Launch** or from the shortcut drawer. There is no hidden gesture: installing the package is the gate. The main screen has four tabs: **Boot**, **Logs**, **Diagnostics**, and **Power**.

### Boot

- **Wi-Fi after restart** is off by default. Switching it on never changes the radio in the current boot: only a choice saved during an earlier boot is acted on, at most once, and only within five minutes of a cold boot. nDev skips personal hotspots and requires evidence that a projection hotspot is idle before asking it to stop. It waits for confirmed shutdown before starting client Wi-Fi. Once the stop has been sent, nDev finishes the switch even if the option is turned off or the service stops meanwhile, because stopping halfway would leave no radio. The Boot row shows the current IP address when available. Turning the option off cancels future attempts without disconnecting the current network.
- **Paused Wi-Fi startup** means a requested change was not confirmed. nDev will not try again after a reboot. Review the log before switching the option off and on to allow another attempt at the next boot.
- The controller requests client mode with the existing saved Wi-Fi preference. If the firmware lacks this control, nDev skips automation. Stopping a projection hotspot makes Android save the hotspot as off. nDev reads the saved value first, leaves the radio alone if it cannot, and puts the value back as soon as its check ends, so later boots start the hotspot as stock does and do not depend on nDev to bring a radio up. If power is lost between the stop and that write, the next boot starts without the hotspot and with client Wi-Fi paused, and nDev puts the value back during that boot. It sends no radio command to do so, and does not bring the hotspot back in the current boot. Installing or updating always turns the nDev Wi-Fi option off.
- **ADB over USB** and **ADB over Wi-Fi** call the core commands `nemesis adb usb-on` and `nemesis adb tcp-on`, and record whether nDev enabled them so disabling restores only what nDev turned on.
- **Open after power-on** is opt-in and off by default; enabling it asks for confirmation. After Android boot completes, it opens `Developer` once per boot. The setting applies on the next boot, and a service restart in the same boot does not open it again. It is tied to a full boot, not a wake from sleep.

### Logs

- **Wi-Fi boot trace** saves the radio states and decisions of a Wi-Fi startup check to `nDev-WiFi-<timestamp>-<boot id>/wifi.log` on a USB drive, including whether an address and ADB followed. If nDev requested a radio change, it also saves a snapshot of the Android logs, the kernel log and the Wi-Fi service state to the same folder; these can contain network names. The trace waits about a minute for a drive that mounts late. This does not need ADB or continuous logging. No USB drive means nothing is saved. Log buffers are short, so for a complete record enable **Record logs to USB** before rebooting.

- **Record logs to USB** watches `/proc/mounts` for a `/dev/block/*` USB mount, then writes `NEMESIS-logs-YYYYmmdd-HHMMSS/` with main/system/radio/events logcat streams, a crash stream when the unit exposes `/dev/log/crash`, and a kernel log (`dmesg` snapshot plus `/dev/kmsg` when readable). Capture continues until the drive disappears or has less than 256 MB free. There is no rotation; full logs can be hundreds of MB per hour.
- **Screenshot to USB** saves a PNG to the USB root as `ndev-screenshot-YYYYmmdd-HHMMSS.png` and reports the saved path, or the reason it failed. Holding the steering-wheel mute key for 2 seconds captures a screenshot from anywhere; a short press is unchanged. The Logs tab has a helper bar and an on/off toggle for this (default on); screenshots go only to USB, never internal storage.

### Diagnostics

- **Diagnostic bundle** writes `NEMESIS-diag-YYYYmmdd-HHMMSS/` with props, NEMESIS state, service/storage/network reports, the NEMESIS job queue, logcat snapshots, `dmesg`, the NEMESIS log, a screen capture when `screencap` is available, and a copy of NEMESIS logs when present. It contains device identifiers; review before sharing.
- **System status** shows NEMESIS version, health, LivePatch, ADB, connections and storage, with **Copy to USB**. Wide panels (1000 dp or wider) use two balanced columns; 8-inch panels keep the single-column list.
- **Services**, **Storage**, and **Network** open views from `bin/ndev-tools.sh`. Storage adds an overall stacked usage bar plus colored /data and NEMESIS-storage bars to the list; Services and Network remain `Name | Value` lists.
- **LivePatch self-test** runs `nemesis livepatch selftest` and shows the command result and exit code in a dialog.

### Power

- **Keep screen awake** writes the `stay_awake` setting (default `0`), keeps the display on while enabled, and restores the previous `stay_on_while_plugged_in` value when turned off or uninstalled.
- **Reboot unit** restarts the head unit through `nemesis reboot nDev`.

The old **Larger logcat buffers** row has been removed from the UI because the Gen5W Android 4.4 `logcat` does not expose `-G`. The `logcat_big` setting key is still accepted so existing settings remain valid.

## Compatibility

- **Head unit:** Gen5W running Android 4.4.2 (API 19). The package declares `os=any` and `models=any`, so it applies no car or model restriction. The store listing alone cannot confirm compatibility.
- **Requirements:** NEMESIS 1.18.0 or later. Log capture and diagnostic tools also rely on the core commands shipped with NEMESIS; the app uses `nemesis adb`, `nemesis service list`, `nemesis livepatch selftest` and `nemesis reboot nDev`.
- **Not yet validated on hardware:** The 0.2.0 tools — Screenshot to USB, Services/Storage/Network views, Keep screen awake and Reboot unit — have not yet been run on a head unit. Verify each action on your unit before relying on it, and keep a way to restart or recover the unit.
- **Wi-Fi and wireless projection:** Experimental. Client Wi-Fi can prevent wireless CarPlay or Android Auto from connecting. The idle check is a snapshot, not a lock against a phone connecting during a switch. If the firmware cannot report hotspot mode or attached devices, nDev leaves a running hotspot alone. The unit's saved station list can still name a phone that was connected when it last lost power; nDev then treats the hotspot as in use and leaves it alone until a phone has joined and left again. Radio startup is not proof of a network connection or working ADB. Test only while parked with an independent recovery path.
- **USB:** Log capture only accepts `/dev/block/*` mounts under `/storage/usbN`, `/mnt/media_rw/usb*`, `/storage/udiskN` or `/mnt/udiskN`. Low-space detection reads the unit's `df` free-space output and handles plain KB and `K`/`M`/`G` suffixes; if the value cannot be read, capture continues without the free-space limit.

## Install

Build the package, then install `dist/ndev.zip` like any NEMESIS package (from USB or with `nemesis install`). The package registers the app `com.nemesis.ndev/.MainActivity` and one root service, `ndev/ndevd`.

After install, NEMESIS starts `svc/ndevd.sh` at boot and restarts it if it crashes. Uninstall stops capture and restores owned ADB, logcat and keep-awake settings without switching live Wi-Fi. An update keeps your toggles, ADB, logcat size and keep-awake, and always switches the Wi-Fi option off. NEMESIS runs the **previous version's** uninstall hook on update, so updating from a version before 1.0.0 still resets the toggles and can disconnect ADB.

## Build

The app builds with the Android SDK, build-tools, a platform JAR (the script prefers `android-30`) and JDK 8+ or newer, without Gradle.

```text
make app       # builds app/nDev.apk and bin/wifi-boot.jar
make package   # builds dist/ndev.zip
```

`native/app/build.sh` uses a local `.ndev.keystore` (ignored) unless `NDEV_KEYSTORE`, `NDEV_KEY_ALIAS` and `NDEV_KEY_PASS` are set. Use a stable signing key for releases; an update must be signed with the same key as the installed app.

The icon source is `assets/ndev.svg`. `files/icon.png` is the 256 × 256 master; the launcher icons under `native/app/res/drawable-*/ic_launcher.png` are generated from it at Android densities. Run `python tools/make_social_preview.py` with Pillow to regenerate the [README banner](assets/social/ndev-readme-banner.png) (1600 × 560) and [social preview](social-preview.png) (1280 × 640). After regenerating assets, follow the repository's checks before packaging.

## Local checks

```text
make test
```

`tests/test_package.py` checks the package manifest, required scripts, built APK, launcher resources and radio helper. `tests/test_wifi_boot.sh` simulates radio transitions, failed and interrupted switches, sleep, the save command that arms Wi-Fi, the boot gate, USB tracing and the saved-setting restore. `tests/test_auto_open.sh` covers the auto-open boot logic. `tests/test_service_fixes.sh` covers the `df` parser and keep-awake markers. `tests/test_ndev_tools.sh` covers Services, Storage, Network and Screenshot output. `tests/test_hotkey.sh` covers the long-press mute screenshot watcher. These host checks do not validate head-unit runtime behavior.

## Credits

[Mark Crowle-Groves (distantsoil)](https://github.com/distantsoil) created nDev for [NEMESIS](https://github.com/xwtk/hmg_nemesis).

## License

nDev is licensed under [Apache 2.0](LICENSE). The license file ships in the NEMESIS package.

## Notes

- The default app build is signed with a local development key; replace it with a stable release key before publishing.
- Diagnostic bundles and raw logs contain device identifiers. Review them before sharing.
- The stock launcher may still be starting during auto-open; confirm nDev remains visible after boot on the target unit.
