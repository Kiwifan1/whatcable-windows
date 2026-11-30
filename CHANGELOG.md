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
  gated behind the `EnableVendorGpuAdapters` MSBuild flag (off in CI, on in installer
  builds), to enrich the video diagnostic where a vendor SDK is present.
- **Tray app (PR 8).** WinUI 3 tray app with the port popover and Settings, the MSIX
  manifest, the Inno Setup installer script, launch-at-login (`StartupTask` / per-user
  Run-key fallback), connect/disconnect toast notifications, and localisation
  (`en`, `hy`, `it`, `pl`, `zh-Hans`).
- **Widgets (PR 9).** A Windows 11 Widget Provider COM server with small / medium /
  large Adaptive Card templates and MSIX registration. Card rendering and the
  app↔provider IPC live in the testable `WhatCable.Widgets.Core` library; Windows host
  activation, refresh, and lock-screen behavior still require qualification.
- **Pro tier (PR 10).** Pin/liquid renderers and fixture support (live UCSI input
  unavailable), plus a system-wide WMI Power Monitor
  graph. These Pro features are **always unlocked for everyone** — there is no
  licence key to enter (`ProEntitlement.IsUnlocked` always returns `true`). Each
  Pro feature reports an `unavailable_reason` when input is unavailable, including software limitations.
- **Docs, website & release (PR 11).** Full user guide in `windows/README.md`
  (install, usage, troubleshooting, capability matrix), a Windows feature page on
  `whatcable.uk` (download links, capability matrix, FAQ, CLI JSON example), this
  `CHANGELOG.md`, a Windows section in `SECURITY.md`, and a tag-triggered release
  workflow for x64 MSIX + Inno installer artifacts. Artifacts are unsigned unless
  signing certificates/secrets are configured. ARM64 remains a source target.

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
- Clean Windows x64 install/uninstall/launch, CLI, signing/trust, and widget-host
  qualification are release gates; see [`windows/README.md`](windows/README.md#release-qualification-gates).
  Windows 10 is a source minimum, not a verified support claim. Manual release
  workflow runs are non-publishing dry runs; maintainer approval is required before
  pushing publishing `windows-v*` tags.
- Windows downloads and support: [Kiwifan1/whatcable-windows](https://github.com/Kiwifan1/whatcable-windows).

[Unreleased]: https://github.com/Kiwifan1/whatcable-windows/compare/main...HEAD
