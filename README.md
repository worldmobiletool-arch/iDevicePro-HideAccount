<!-- ==========================================================
     iDevicePro TEAM
     DEVELOPER: SHERZOD99
     ========================================================== -->

# iDevicePro Hide Account

Hide the iCloud account on an iPhone without the password.
iOS 27.0 – 27.2.1 only.

Built by **iDevicePro TEAM — SHERZOD99**.

---

## What it does

The app restores a prebuilt backup that marks the setup as finished and clears
the account state, so the phone boots without asking for an iCloud sign-in.

The run, in order:

1. reads the device identity — model, product type, iOS version, serial
2. checks the serial against the iDevicePro panel
3. brings up the device tunnel and the minimuxer core
4. restores the bundled backup
5. offers a reboot so the change takes effect

Every step writes one line to the on-screen log, so a failure is visible instead
of leaving the button spinning.

---

## Serial licensing

The serial is validated against the iDevicePro panel:

```
https://www.idevicepro.ru/panel/check_serial_hidden.php?serial=<SERIAL>&service=hide_account
```

The panel answers plain text — `AUTHORIZED` or `UNAUTHORIZED`. Anything that is
not an explicit `AUTHORIZED` is treated as a refusal, so a network problem can
never unlock the tool by accident.

A successful check is cached for 6 hours so a flaky connection does not block a
run that just worked.

To register a device, contact **@idevice_channel1**.

---

## Requirements

| Component | Requirement |
|---|---|
| iOS | 27.0 – 27.2.1 |
| Tunnel | LocalDevVPN, or WireGuard + em_proxy |
| Developer Mode | On (Settings › Privacy & Security) |
| Trust | Tap "Trust" for the developer profile |

---

## Build

### On macOS

```bash
xcodegen generate
xcodebuild -project iDeviceProHideAccount.xcodeproj \
           -scheme iDeviceProHideAccount \
           -configuration Release \
           -sdk iphoneos
```

### On Windows / Linux (no Mac)

`xtool` builds iOS apps from Windows through WSL, or from Linux directly:

```bash
xtool auth
xtool build
```

The project ships `xtool.yml`, so `xtool` reads the product name, bundle id,
deployment target, resources and entitlements from it.

### In the cloud (no local toolchain)

The repository carries a GitHub Actions workflow that builds an unsigned IPA on
`macos-latest` for free. Push the project to GitHub, open **Actions → Build IPA
→ Run workflow**, and download the artifact.

---

## Signing and installing

The build produces an **unsigned** IPA. Sign it with your own Apple ID using any
sideloader — for example the **iDevicePro Sideloader** that ships next to this
project.

Apple's free-account limits apply:

- apps stop opening after **7 days**
- only **3 sideloaded apps** at a time
- about **10 App IDs per 7 days**

---

## Project layout

```
iDevicePro Hide Account\
  Nugget\
    Core\
      SerialCheck.swift          panel licensing
      HideAccountModel.swift     the run: identity, check, tunnel, restore
      HideAccountRestore.swift   bundled backup lookup and unpack
    Views\
      HideAccountView.swift      the screen
    NuggetApp.swift              entry point
  layout\Applications\iDeviceProHideAccount.app\
    Info.plist                   bundle id, display name, permissions
    Assets.xcassets              app icon
  Vendor\                        Minimuxer, ZIPFoundation, AirliftFFI
  xtool.yml                      cross-platform build config
  project.yml                    XcodeGen config
```

---

## Warning

Restoring a backup changes system state. Make a full backup of the phone before
running this. A wrong restore can leave the device unable to boot, and recovery
may require a full restore.

---

## Contact

- Telegram: [@idevice_channel1](https://t.me/idevice_channel1)
- Website: [www.idevicepro.ru](https://www.idevicepro.ru)

---

<!-- iDevicePro TEAM DEVELOPER (SHERZOD99) -->
