# WhatCable for Windows

Windows port of [WhatCable](https://whatcable.uk), plus a new **video-cable diagnostic** for HDMI / DisplayPort / USB-C-as-DP outputs.

> **Status:** Windows release candidate, not yet qualified for publication. Live UCSI transport is not implemented: detecting a controller does not provide live PD, e-marker, alt-mode pin, or liquid data. See the [capability matrix](#capability-vs-the-macos-app) and [release qualification gates](#release-qualification-gates).

## Contents

- [What you get](#what-you-get)
- [Install](#install)
- [Using the app](#using-the-app)
- [Using the CLI](#using-the-cli)
- [Troubleshooting](#troubleshooting)
- [Why a rewrite (not a port)](#why-a-rewrite-not-a-port)
- [Solution layout](#solution-layout)
- [Build](#build)
- [Target platforms](#target-platforms)
- [Release qualification gates](#release-qualification-gates)
- [Widgets](#widgets)
- [Capability vs. the macOS app](#capability-vs-the-macos-app)
- [PR plan](#pr-plan)
- [CLI compatibility](#cli-compatibility)

## What you get

- **Tray app** — a system-tray popover with USB controller/device topology and system charging state. Topology does not establish a physical USB-C port mapping; reported USB speed classes are not a measured negotiated link rate or proof of a bottleneck.
- **Display diagnostics** — the tray and CLI show each reported connector, the active mode and a verdict from the same diagnostic engine. EDID describes what a display advertises, not what the cable can carry. A lower selected mode alone is not a reason to buy a cable.
- **`whatcable-cli.exe`** — the same diagnostics from your terminal, emitting JSON that is schema-compatible with the macOS CLI (plus `video`, `thunderbolt`, and `ucsi` sections).
- **Windows 11 widget implementation** — small / medium / large Adaptive Cards and provider plumbing; packaged activation, updates, and host availability require qualification.
- **Pro tier** — always unlocked for everyone (no licence key required). The system-wide Power Monitor uses WMI; live pin diagrams and liquid detection remain unavailable without live UCSI transport. See [Pro](#pro).

USB topology and video queries do not depend on UCSI, but their detail depends on Windows, drivers, and accessible display data. PD / e-marker / alt-mode pin / liquid parsers and fixture tests exist; these are not evidence of live hardware support. Controller presence alone does not make these features available.

## Install

Windows release packaging targets **x64 only**, in two formats. Maintainer-approved builds belong on the fork's [Releases page](https://github.com/Kiwifan1/whatcable-windows/releases). Do not publish a release before the [qualification gates](#release-qualification-gates) pass and a maintainer approves it.

### Installer (recommended)

Once a qualified release is available, download `WhatCable-Setup-<version>.exe` and `SHA256SUMS.txt` from **the same fork release**. Before running it, compare the 64 hexadecimal digits printed by the following command with the checksum listed for that exact filename (substitute the downloaded version):

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath '.\WhatCable-Setup-<version>.exe'
```

Stop if the file or checksum is missing or different. A matching hash identifies the tested file; it does not authenticate a publisher. The release notes identify unsigned installers explicitly. For a signed installer, also verify the publisher in **Properties → Digital Signatures**.

The installer installs the tray app and CLI to `Program Files`, adds a Start-menu entry, and offers to launch the app. Launch-at-login is controlled inside the app (**Settings → Launch at login**).

To uninstall, quit WhatCable and remove it under **Settings → Apps**. The uninstaller removes the current user's launch-at-login entry only if it points to this installation. If other accounts enabled launch-at-login, disable it in WhatCable for those accounts first; the uninstaller does not edit other users' profiles.

### MSIX package

`WhatCable-<version>.msix` carries the Windows 11 widget registration. Unsigned or widget-unqualified MSIX files are build previews, not public install options. A public MSIX additionally requires trusted signing and verified widget activation on a clean, compatible host. Do not bypass signature checks or trust unknown certificates.

> The widget implementation targets Windows 11 22H2+ and requires MSIX registration. Availability depends on the installed widget host and must be tested. The unpackaged installer provides the tray app and CLI, not widget registration.

### CLI only

The release-candidate workflow bundles the CLI (`whatcable-cli.exe`) with both formats using its combined app/widget/CLI staging directory. A plain app `dotnet publish` or `FolderProfile` automatic Inno build does not publish the CLI. With the workflow-built installer, it lives next to the app under `Program Files\WhatCable\`; invoke it there or add that folder to your `PATH`. Keep its accompanying runtime files together. The MSIX package does not currently declare an App Execution Alias, so use the workflow-built installer for direct terminal access.

### Requirements

- Release qualification targets clean Windows 11 x64. Windows 10 22H2 is a source-level minimum target, not a verified compatibility promise.
- Release artifacts: x64. ARM64 remains a source build target, not a shipped or qualified release.
- No WhatCable driver install. Live UCSI data is unavailable even when a controller is detected.

## Using the app

Click the tray icon to open the popover and expand available detail. A controller/device row must not be interpreted as a verified physical USB-C port:

- **Charging** — system battery/AC state; no live per-port PD contract.
- **Data link** — USB topology and reported speed class where available, not a measured bottleneck. A hub reporting “SuperSpeedPlus or higher” supplies a lower bound, not an exact negotiated rate.
- **Cable** — decoder support exists, but live e-marker data is unavailable.
- **Video** — reported connector and active mode, available sink capability data, and a qualified diagnostic inference.

**Settings** covers launch-at-login, connect/disconnect toast notifications, hiding empty ports, and language.

### Pro

Pro features are **always unlocked for everyone** — there is no licence key to enter and no activation step. Pin-diagram and liquid-detection models/renderers exist, but their live UCSI input is not implemented. The Power Monitor shows battery charge/discharge watts from WMI when available; this is neither wall power nor a USB-C port measurement.

Unavailable features report an `unavailable_reason`; this can describe a software transport limitation, not just missing hardware.

## Using the CLI

`whatcable-cli.exe` prints JSON containing available USB topology, system power state, Thunderbolt devices, and display information. The `ports` schema does not guarantee physical USB-C port mapping.

```powershell
$cli = "$env:ProgramFiles\WhatCable\whatcable-cli.exe"

# Full diagnostic snapshot
& $cli snapshot

# macOS-compatible schema only (drops video + thunderbolt + ucsi)
& $cli snapshot --legacy

# Write a separate support summary locally, then review it yourself
& $cli support-report | Out-File -Encoding utf8 .\whatcable-support.json
```

`support-report` uses its own versioned schema. It contains per-report row numbers, USB speed classes, display modes, bottleneck categories and known availability codes. It omits device/display names, serials, persistent IDs, paths and raw payloads. Some hardware combinations can still be distinctive; review the file and share it only if you choose. Do not substitute `snapshot` or `snapshot --legacy` when collecting a public report.

The `video`, `thunderbolt`, and `ucsi` sections are Windows-only additions; pass `--legacy` to suppress them for tooling that still consumes the macOS schema. The `ucsi` object reports `available` and, when unavailable, `unavailable_reason`. Per-lane Thunderbolt speeds are intentionally absent (no public Windows API) — each chain entry documents this with an `unavailable_reason`.

An illustrative no-UCSI fixture payload (not a hardware qualification record; speed strings do not certify negotiated rates). The fixture's `ucsi_not_supported` reason is not the live Windows transport reason:

```json
{
  "adapter": {
    "description": "Battery 100% — fully charged (AC connected).",
    "isWireless": false,
    "source": "AC"
  },
  "isDesktopMac": false,
  "ports": [
    {
      "bullets": [],
      "className": "UsbHostController",
      "connectionActive": true,
      "device": {
        "children": [
          {
            "children": [
              {
                "children": [],
                "locationID": "1.1.1",
                "name": "External SSD",
                "productID": 0,
                "speed": "USB 3.2 Gen 2 (10 Gbps)",
                "vendorID": 0
              }
            ],
            "locationID": "1.1",
            "name": "USB4 Dock",
            "productID": 0,
            "speed": "USB 3.2 Gen 2 (10 Gbps)",
            "vendorID": 0
          }
        ],
        "locationID": "0x01000000",
        "name": "USB Host Controller",
        "productID": 0,
        "speed": "",
        "vendorID": 0
      },
      "headline": "USB host controller",
      "name": "USB Host Controller",
      "pdCapable": false,
      "powerSources": [],
      "status": "connected",
      "subtitle": "2 devices",
      "unavailable_reason": "ucsi_not_supported"
    }
  ],
  "thunderbolt": [
    {
      "enumerationIndex": 0,
      "instanceId": "PCI\\TB#0",
      "name": "Thunderbolt 4 Dock",
      "perLaneSpeedsAvailable": false,
      "unavailable_reason": "per_lane_speeds_unavailable_on_windows"
    }
  ],
  "thunderboltSwitches": [],
  "ucsi": {
    "available": false,
    "connectors": [],
    "unavailable_reason": "ucsi_not_supported",
    "versionBcd": 0
  },
  "version": "0.26.0",
  "video": [
    {
      "diagnostic": {
        "bottleneck": "Unknown",
        "details": [
          "Active mode: 3840×2160@120Hz",
          "No advertised display timing was reported."
        ],
        "verdict": "No advertised display timing is available to compare with the active mode. The cause is unknown. Check the selected display and refresh rate in Windows Settings > System > Display > Advanced display."
      },
      "displayName": "Acme 4K120",
      "port": {
        "activeMode": {
          "heightPx": 2160,
          "interlaced": false,
          "refreshRateHz": 120,
          "widthPx": 3840
        },
        "connectorType": "HDMI"
      }
    }
  ]
}
```

> Live Windows UCSI access reports `ucsi_transport_unavailable`: the transport is not implemented, not a probe proving absent hardware. Detecting a controller does not populate live PD/e-marker data. Fixture-supported UCSI hosts can report `ucsi_port_mapping_unavailable` on USB controller rows because controller-to-Type-C mapping is not implemented. EDID can add parsed sink capabilities, but does not by itself prove a cable or source bottleneck; `Unknown` remains a valid result.

## Troubleshooting

**The popover shows ports but no PD / charger / cable detail.**
Live PD contracts, charger PDOs, and e-marker data require a UCSI transport that is not implemented (`ucsi_transport_unavailable`). This reason describes software availability, not hardware absence; `ucsi_not_supported` remains valid in no-UCSI fixtures. USB topology and video queries are independent of this transport.

**The cable e-marker is blank even on a UCSI PC.**
Controller detection is not live e-marker access. Changing chargers does not fix the missing transport. Decoder fixture tests exercise parsing, not hardware acquisition.

**The Thunderbolt chain lists devices but no per-lane speeds.**
There is no public Windows API for per-lane Thunderbolt speeds, so each chain entry carries `unavailable_reason: per_lane_speeds_unavailable_on_windows`. The device chain itself is enumerated via SetupAPI.

**The video diagnostic says "The cause is unknown."**
Available evidence is insufficient. Missing EDID is one possible cause (for example through a KVM or virtual display), but EDID alone also cannot establish the physical cable's actual link capability.

**Widgets don't appear in the Widgets Board.**
The implementation targets Windows 11 22H2+ and requires the **MSIX** registration plus a compatible widget host. This is not a guarantee of activation or lock-screen availability; complete the release qualification checklist.

**Pro features show "unavailable".**
Live alt-mode pin data and liquid detection are unavailable because live UCSI transport is not implemented. Windows battery readings do not measure USB-C power by port. None of these limitations is a licensing restriction.

**Filing a bug.**
Use the [Windows bug form](https://github.com/Kiwifan1/whatcable-windows/issues/new?template=windows-bug.yml). Optionally attach a reviewed `support-report`. Raw `snapshot` output can contain display serials, device names and instance IDs.

## Why a rewrite (not a port)

The macOS app depends on Apple-only IOKit services (`AppleHPMInterface`, `AppleTypeCPhy`, `IOThunderboltLink`, `AppleSmartBattery`) that have no Windows equivalents. The Windows version is a clean-sheet WinUI 3 / C# implementation that reuses the **data models, decoders, and JSON shape** from `Sources/WhatCableCore` so that downstream tooling and the `cables.json` site data keep working across platforms.

## Solution layout

```
windows/
├── WhatCable.sln
├── Directory.Build.props
├── src/
│   ├── WhatCable.Core/              # platform-neutral models, VDO/e-marker decoders, cable & vendor DB
│   ├── WhatCable.Video.Core/        # EDID / CTA-861 / DisplayID parsers + video-link diagnostic
│   ├── WhatCable.Windows.Backend/   # P/Invoke adapters: UCSI, USB, power, TB chain, display, EDID, vendor GPU
│   ├── WhatCable.Windows.App.Core/  # platform-neutral tray/settings ViewModels, settings store, localisation
│   ├── WhatCable.Windows.App/       # WinUI 3 tray app + popover + Settings
│   ├── WhatCable.Widgets.Core/      # testable widget core: Adaptive Card templates + app↔provider IPC
│   ├── WhatCable.Widgets/           # Windows 11 Widget Provider COM server
│   └── WhatCable.Cli/               # whatcable-cli.exe — JSON-compatible with the macOS CLI
└── tests/
    ├── WhatCable.Core.Tests/
    └── WhatCable.Video.Core.Tests/
```

Use the release-candidate workflow as the packaging source: it publishes the app, widget provider, and CLI separately into one self-contained x64 staging directory, then builds the MSIX and runs `windows/installer/WhatCable.iss` once. Its app publish disables nested packaging with `-p:RunInnoSetup=false -p:BundleWidgets=false`. A standalone app publish/`FolderProfile` automatic Inno build is not equivalent and does not guarantee a bundled CLI.

## Build

Prerequisites (Windows 10 22H2 / Windows 11):

- Visual Studio 2022 17.10+ with the **.NET desktop development** and **Windows App SDK C# Templates** workloads, **or**
- .NET 8 SDK + Windows App SDK 1.6 runtime, building from the command line.

From a Visual Studio Developer PowerShell, use the same x64 configuration for restore, build and test:

```powershell
cd windows
dotnet restore WhatCable.sln -p:Configuration=Release -p:Platform=x64
msbuild WhatCable.sln /p:Configuration=Release /p:Platform=x64
dotnet test WhatCable.sln -c Release -p:Platform=x64 --no-build --no-restore
pwsh -File .\tests\Test-PackageManifest.ps1
pwsh -File .\tests\Test-ArtifactPromotion.ps1
```

The release workflow stages the app, widget provider and CLI for the same `win-x64` runtime. An ARM64 project configuration is not a qualified ARM64 installer.

The release workflow currently packages x64 only. It stages the MSIX manifest from
`Package.appxmanifest`, updates the package identity version and architecture, and
resolves the app executable and entry point before calling `makeappx`. The XML
declaration and dependency OS versions are preserved.

## Target platforms

These are source targets, not a tested release support matrix. Only x64 release packaging is currently provided; Windows 10 and ARM64 require separate qualification before support is advertised.

| Component | Minimum OS | Architectures |
|---|---|---|
| `WhatCable.Cli` | Windows 10 22H2 | x64, ARM64 |
| `WhatCable.Windows.App` | Windows 10 22H2 | x64, ARM64 |
| `WhatCable.Widgets` | Windows 11 22H2 | x64, ARM64 |

The widget provider targets Windows 11; host and lock-screen support vary with Windows and Windows Web Experience Pack versions.

## Release qualification gates

Do not publish release artifacts until all applicable gates have recorded results and **a maintainer explicitly approves publication**. Build/test success alone is not release qualification.
`windows-release` builds candidates only. Record the source commit, run/artifact ID, version, signing status and final SHA-256 for the EXE you install. Publishing is a separate, approved promotion of those exact bytes under the matching `windows-vX.Y.Z` tag, not a second build. A changed binary or an expired artifact requires a new candidate and new qualification.

- [ ] On a clean Windows 11 x64 machine without developer tools, record OS/build, artifact version/hash, publisher/signing status, and runtime prerequisites. Verify the installer and CLI are x64 and dependencies are included or correctly prompted.
- [ ] Install the EXE, launch from the Start menu and installer, open/close the tray, port detail and Settings, exit/relaunch, and verify launch-at-login after signing out/in. Reconnect a physical USB device and external display; compare the tray and CLI connector, active mode and verdict with Windows Advanced display. Do not assume a physical USB-C port mapping or measured USB throughput.
- [ ] Run `& "$env:ProgramFiles\WhatCable\whatcable-cli.exe" snapshot` and `snapshot --legacy`; parse both as JSON, confirm legacy excludes Windows-only sections, and verify live `ucsi.available: false` / `ucsi_transport_unavailable` without fabricated PD/e-marker/pin/liquid data. No-UCSI fixture tests must remain distinct from live transport availability.
- [ ] Uninstall through Settings → Apps; confirm app/CLI removal, no orphan tray process or startup entry, and successful reinstall/launch.
- [ ] Verify `support-report` from the installed CLI, and review it rather than publishing raw QA snapshots.
- [ ] After authorized promotion, download the public EXE and verify its SHA-256 against the install record and `SHA256SUMS.txt`.
- [ ] **MSIX only:** separately qualify trusted signed MSIX install, launch, upgrade and uninstall on clean Windows 11 x64. Neither missing signing nor widget-host qualification blocks a qualified EXE-only release.
- [ ] On a compatible Windows 11 widget host, verify MSIX provider activation, pinning, all three sizes, refresh after device/display changes, behavior when the app exits/restarts, and removal after uninstall. Record OS and host versions; qualify lock-screen behavior separately rather than assume it.
- [ ] Keep Windows 10 and ARM64 unqualified unless the corresponding clean-machine install/launch/CLI/uninstall tests pass. Document unavailable capabilities and obtain maintainer approval before publishing.

### Maintainer promotion

1. Protect `main` and restrict updates/deletion of `windows-v*` tags. Configure the `windows-production` GitHub environment to allow deployment from `main` only, with a required maintainer reviewer. For signed builds, keep `WINDOWS_CERT_PFX_BASE64` and `WINDOWS_CERT_PASSWORD` **only** in `windows-candidate-signing`, restricted to protected `main`. With neither configured, the candidate is unsigned; a partial configuration or failed signature stops the build.
2. Run **windows-release** manually from protected `main` with the intended version. Use the resulting run ID (not the run number), artifact ID and full source SHA. Download the artifact and compute the EXE hash from the copy you actually test, independently of `candidate.json`.
3. Only after qualification and separate authorization, create the matching tag at that source SHA. Run **windows-promote** from protected `main` with `version`, `source_sha`, `candidate_run_id`, `artifact_id` and `tested_exe_sha256`. Leave `include_qualified_msix` off for an EXE-only release. To include a verified MSIX, supply its independently tested SHA-256 and configure the trusted certificate fingerprint in `windows-production` as `WINDOWS_MSIX_SIGNER_SHA256`.
4. Review the environment deployment request against the recorded evidence. Promotion checks provenance and digests before publishing; it does not overwrite existing release assets. If an attempt leaves a draft, inspect it rather than retrying over it. Verify the public download against the recorded digest.

## Widgets

`WhatCable.Widgets` is an out-of-process **Widget Provider COM server** (`IWidgetProvider`) registered through the app's MSIX manifest (`Package.appxmanifest`: a `com:ExeServer` plus a `com.microsoft.windows.widgets` app extension). It renders three Adaptive Card sizes:

| Size | Content |
|---|---|
| Small | System charging status + reported link speed class |
| Medium | Port-schema summary (not a verified physical USB-C map) |
| Large | Available snapshot detail and video diagnostic inferences |

All card rendering and the IPC contract live in the testable `WhatCable.Widgets.Core` library (plain `net8.0`, no Windows App SDK), so the templates are unit-tested off the widget host. The COM activation plumbing stays in the Windows-only `WhatCable.Widgets` executable.

The tray app sends backend snapshots over a named pipe (`WidgetSnapshotPipe`). Actual host activation and refresh timing require Windows qualification; card/IPC tests alone do not prove widget delivery. Lock-screen availability depends on the installed Windows/widget host and must be tested separately.

Free-floating desktop widgets remain a macOS-only feature — Windows has no equivalent API.

## Capability vs. the macOS app

**Live USB-C evidence.** The current build does not open a UCSI command channel. An installed controller, a fixture that decodes successfully, or a changing battery reading cannot establish what a particular cable negotiated.

| What the user wants to know | Evidence required before exposing it |
|---|---|
| Is this receptacle USB-C? | The documented user-mode [USB hub connector properties](https://learn.microsoft.com/en-us/windows-hardware/drivers/ddi/usbioctl/ni-usbioctl-ioctl_usb_get_port_connector_properties) can report the connector type. Qualify port/companion mapping by plugging a known device into distinct jacks. The flag identifies a receptacle, not a cable or charger. Not exposed as a physical port map today. |
| What power was negotiated? | A documented, read-only standard-user provider must attribute the active contract to one connector. Compare a known charger/cable and a changed connection against independent evidence. Advertised PDOs and battery watts are not that measurement. No qualified provider yet. |
| What cable or pin assignment is present? | Require connector-attributed cable identity or active alt-mode data. Verify a known cable, a replug and an unavailable case on retail hardware. No such acquisition is qualified; Microsoft's [UCSI test interface](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/ucsi#how-to-test-ucsi) is not a production dependency. |
| Is moisture detected? | Require an explicit supported sensor reading for that connector. No channel or reading means **unknown**; do not infer dry or recommend a physical liquid test. |

| macOS feature | Windows status in v1 |
|---|---|
| USB device topology / speed class | Available via SetupAPI; no guaranteed physical USB-C mapping or measured negotiated speed |
| PDO list / charger profiles | Live unavailable: UCSI transport not implemented; fixture parsing retained |
| Cable e-marker VDO decode + trust signals | Decoder/fixtures retained; live acquisition unavailable |
| Charging diagnostic banner | Battery/system-level state; live per-port PD unavailable |
| Data-link diagnostic ("what's limiting the link") | Evidence-dependent inference, not a measured cable/host/device bottleneck |
| Thunderbolt fabric topology | ⚠️ Device-chain list only, no per-lane speeds |
| **Video diagnostic (new)** | `QueryDisplayConfig` + accessible EDID/CTA-861/DisplayID; sink capability and inferred verdict may be incomplete or unknown |
| Pin diagrams (Pro) | Rendering/fixtures retained; live alt-mode input unavailable |
| Liquid detection (Pro) | Models/fixtures retained; live input unavailable |
| Cable resistance estimation (Pro) | ❌ No Windows API |
| Power Monitor (Pro) | Battery charge/discharge watts from WMI where available; no per-port power measurement |
| WidgetKit widgets (small/medium/large) | Windows provider implementation; host/lock-screen qualification pending; no free-floating desktop widgets |
| Menu bar / tray app | ✅ Full |
| Launch at login | ✅ `StartupTask` |
| Notifications on connect/disconnect | ✅ Toast notifications |
| Localisation (en / hy / it / pl / zh-Hans) | ✅ `.resw` resources |

## PR plan

| # | Scope |
|---|---|
| 1 | **Scaffolding** (this PR): solution, project skeletons, CI workflow, README. |
| 2 | Port `WhatCableCore` data models, decoders, and `JSONFormatter` to `WhatCable.Core`. xUnit fixtures from `Tests/WhatCableCoreTests`. |
| 3 | `WhatCable.Video.Core` — EDID, CTA-861 (HDMI 2.1 HF-VSDB, HDR static metadata, VRR), DisplayID 2.0 (DP UHBR) parsers, `VideoPortSnapshot`, `VideoLinkDiagnostic`, known-video-cables table. |
| 4 | USB-C backend (basic): `UsbTopologyAdapter` + `PowerAdapter` + CLI integration. Usable preview build. |
| 5 | UCSI models/parsers/fixtures: PDOs, cable property, alt-mode, Discover Identity / Discover Modes, liquid detection. Live transport remains unimplemented. |
| 6 | Thunderbolt chain + Video backend wired end-to-end (`QueryDisplayConfig`, EDID registry read). Video section in CLI JSON. |
| 7 | Optional NVAPI / AMD ADL / Intel IGCL adapters, feature-flagged. |
| 8 | WinUI 3 tray app, Settings, MSIX manifest, Inno Setup installer, launch-at-login, notifications, localisation. |
| 9 | Widget Provider COM server, Adaptive Card templates, Widgets Board + lock-screen registration. |
| 10 | Pro is always unlocked, no licence required. Pin/liquid renderers and fixtures do not imply live UCSI support. Power Monitor is system-wide WMI, not per-port. |
| 11 | Windows user guide, feature page, changelog, security notes, and x64 packaging workflow. Signing requires configured certificates; clean-machine qualification and maintainer approval gate publication. |

## CLI compatibility

`whatcable-cli.exe` emits the same JSON schema as `whatcable-cli` on macOS, with new `video`, `thunderbolt`, and `ucsi` sections appended. Pass `--legacy` to suppress those sections for tooling that still consumes the macOS schema. Per-lane Thunderbolt speeds are intentionally absent (no public Windows API); each chain entry documents this with `unavailable_reason`.
