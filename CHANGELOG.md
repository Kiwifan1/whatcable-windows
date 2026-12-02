# Changelog

All notable changes to WhatCable are documented here. The macOS app and CLI are
versioned independently on the [Releases page](https://github.com/darrylmorley/whatcable/releases);
this file tracks the **Windows port**, which was developed as a stacked series of
eleven pull requests (PRs 1–11) under [`windows/`](windows/).

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project aims to follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased] — Windows port v1

Windows release candidate; not yet qualified for publication. A clean-sheet WinUI 3 / C# implementation (not a port of
the macOS Swift code), reusing the data models, decoders, and JSON shape from
`Sources/WhatCableCore` so downstream tooling and the `cables.json` site data keep
working across platforms. Adds a brand-new video-cable diagnostic that has no macOS
equivalent.

### Added

- **Scaffolding (PR 1).** `windows/WhatCable.sln`, project skeletons, the
  `windows-ci.yml` CI workflow (build + test + CLI smoke test on `windows-latest`),
  and the initial README.
- **Core models (PR 2).** Ported the platform-neutral data models, VDO / e-marker
  decoders, cable & vendor database, and `JsonFormatter` to `WhatCable.Core`, with
  xUnit fixtures carried over from `Tests/WhatCableCoreTests`.
- **Video core (PR 3).** `WhatCable.Video.Core`: EDID, CTA-861 (HDMI 2.1 HF-VSDB,
  HDR static metadata, VRR), and DisplayID 2.0 (DP UHBR) parsers, the
  `VideoPortSnapshot` model, the `VideoLinkDiagnostic` engine, and a
  known-video-cables table.
- **USB-C backend, basic (PR 4).** `UsbTopologyAdapter` (SetupAPI device tree and reported
  speed classes, not guaranteed physical USB-C mapping or measured negotiated speeds)
  and `PowerAdapter`, wired into the CLI.
- **USB-C backend, UCSI (PR 5).** Models/parsers and fixtures for PDO / charger
  profiles, cable properties, alt-mode, Discover Identity / Discover Modes, and
  liquid detection. Live Windows transport is not implemented and reports
  `ucsi_transport_unavailable`; detecting a controller does not supply these data.
- **Thunderbolt + video end-to-end (PR 6).** Thunderbolt chain enumeration and the
  video backend (`QueryDisplayConfig` + EDID registry read) wired through to a new
  `video` (and `thunderbolt`) section in the CLI JSON.
- **Vendor GPU adapters (PR 7).** Optional NVAPI / AMD ADL / Intel IGCL adapters,
  gated behind the `EnableVendorGpuAdapters` MSBuild flag. Disabled in CI and x64
  release candidates pending reliable per-display attribution on real hardware.
- **Tray app (PR 8).** WinUI 3 tray app with the port popover and Settings, the MSIX
  manifest, the Inno Setup installer script, launch-at-login (`StartupTask` / per-user
  Run-key fallback), connect/disconnect toast notifications, and localisation
  (`en`, `hy`, `it`, `pl`, `zh-Hans`).
- **Widgets (PR 9).** A Windows 11 Widget Provider COM server with small / medium /
  large Adaptive Card templates and MSIX registration. Card rendering and the
  app↔provider IPC live in the testable `WhatCable.Widgets.Core` library; Windows host
  activation, refresh, and lock-screen behavior still require qualification.
- **Pro tier (PR 10).** Pin/liquid renderers and fixture support (live UCSI input
  unavailable), plus battery charge/discharge readings from WMI.
  These Pro features are **always unlocked for everyone** — there is no
  licence key to enter (`ProEntitlement.IsUnlocked` always returns `true`). Each
  Pro feature reports an `unavailable_reason` when input is unavailable, including software limitations.
- **Docs, website & release (PR 11).** Full user guide in `windows/README.md`
  (install, usage, troubleshooting, capability matrix), a Windows feature page on
  `whatcable.uk` (download links, capability matrix, FAQ, CLI JSON example), this
  `CHANGELOG.md`, a Windows section in `SECURITY.md`, and non-publishing candidate
  packaging. Approved promotion publishes the exact qualified x64 EXE and
  `SHA256SUMS.txt`; unsigned or widget-unqualified MSIX remains preview-only.
- **Tray and CLI diagnostics.** Show each display's connector, active mode and
  evidence-qualified verdict. Missing signal or operating below an advertised
  mode does not by itself establish a cable bottleneck.
- **Private support summary.** `whatcable-cli support-report` emits a separate,
  allowlisted JSON document for local review. Raw/legacy snapshots are unchanged.

### Compatibility notes

- `whatcable-cli.exe` emits the same JSON schema as the macOS CLI, with extra `video`,
  `thunderbolt`, and `ucsi` sections appended. Pass `--legacy` to suppress those for tooling
  that still consumes the macOS schema.
- Per-lane Thunderbolt speeds are intentionally absent — there is no public Windows
  API — and each chain entry documents this with an `unavailable_reason`.
- Live PD contracts, charger PDOs, e-marker acquisition, alt-mode pin data, and liquid
  detection remain unavailable even on UCSI-capable PCs. Fixture parsers remain
  supported. USB topology and video queries do not require UCSI, but diagnostic
  certainty depends on the available evidence and is not cable certification.
- Clean Windows 11 x64 install/uninstall/launch, CLI and physical USB/display
  checks gate the EXE. Signing/trust and widget-host verification additionally
  gate the MSIX. See [the qualification checklist](windows/README.md#release-qualification-gates).
  Windows 10 and native ARM64 are not qualified release targets.
- Windows downloads and support: [Kiwifan1/whatcable-windows](https://github.com/Kiwifan1/whatcable-windows).

[Unreleased]: https://github.com/Kiwifan1/whatcable-windows/compare/main...HEAD
