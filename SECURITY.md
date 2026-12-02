# Security Policy

## Reporting a vulnerability

Please report security vulnerabilities **privately**, not in a public issue. For the Windows app, CLI, installer or this fork's workflows, use the [Windows fork's security page](https://github.com/Kiwifan1/whatcable-windows/security). The contacts below are for the upstream macOS project.

- Use GitHub's [private vulnerability reporting](https://github.com/darrylmorley/whatcable/security/advisories/new)
  ("Report a vulnerability" under the repository's **Security** tab), or
- Email the maintainer at the address listed on the
  [GitHub profile](https://github.com/darrylmorley).

Please include the affected component (macOS app, CLI, Windows app, Windows CLI, or
the website), the version, your platform, and steps to reproduce. We aim to
acknowledge reports within a few days and will keep you updated on the fix and
disclosure timeline.

## Supported versions

Security fixes are applied to the latest released version of each component. Older
releases are not patched; please update to the current release.

## macOS app & CLI

The macOS app and CLI are distributed as a Developer ID-signed and Apple-notarised
build (via Homebrew cask or the GitHub Releases `.zip`). The app uses sandbox-friendly,
read-only IOKit queries and submits nothing to a server. Cable reports are opt-in and
open a pre-filled GitHub issue in your browser that *you* choose to submit.

## Windows app & CLI

The Windows port (`windows/`) is a clean-sheet WinUI 3 / C# application plus a
`whatcable-cli.exe`. Security-relevant properties:

- **Windows vulnerability reports.** Report privately through the
  [Windows fork's security page](https://github.com/Kiwifan1/whatcable-windows/security).
  If private reporting is unavailable, contact the fork maintainer through the
  [maintainer profile](https://github.com/Kiwifan1); do not post exploit details publicly.
- **Distribution & signing.** Official binaries are published only on the
  [Windows fork Releases page](https://github.com/Kiwifan1/whatcable-windows/releases). Release
  candidates are built once and promoted only after clean-Windows qualification and
  maintainer approval. Compare the downloaded EXE's SHA-256 with its entry in
  `SHA256SUMS.txt` on that release. A matching digest does not authenticate a
  publisher. Unsigned EXEs must be labeled; a signing **failure** is not grounds
  to release an unsigned substitute. MSIX is public only after trusted signing
  and widget qualification. Verify the publisher of signed builds; never bypass
  signature validation or trust unknown certificates.
- **No elevation, no driver.** The app and CLI run as the current user. They do not
  install a kernel driver and do not require administrator rights to read USB-C,
  power, Thunderbolt, or display state. The Inno installer requests elevation only to
  write to `Program Files`; the in-app launch-at-login toggle uses a per-user
  `StartupTask` / Run key, never a machine-wide service.
- **Read-only hardware access.** Diagnostics use read-only system APIs (SetupAPI,
  `QueryDisplayConfig`, the EDID registry, WMI battery counters, and
  optional vendor GPU SDKs). The app does not write to device firmware or change any
  negotiated contract. Live UCSI transport is not implemented
  (`ucsi_transport_unavailable`); controller presence does not provide PD/e-marker,
  alt-mode pin, or liquid data. Parser fixtures are not live hardware access.
- **Optional vendor SDKs.** NVAPI / AMD ADL / Intel IGCL adapters are dynamically
  loaded only when present and only when the build was compiled with
  `EnableVendorGpuAdapters`. CI and x64 release candidates leave them disabled.
- **No telemetry / network calls.** Neither the app nor the CLI phones home.
  Windows Pro is always unlocked: no licence key, activation, or licensing server
  is required. Settings are stored in the user's local profile.
- **Review CLI output before sharing.** Use `whatcable-cli support-report` for an
  optional [Windows bug report](https://github.com/Kiwifan1/whatcable-windows/issues/new?template=windows-bug.yml).
  It writes only a local summary of allowlisted fields, without names, serials,
  persistent identifiers or raw diagnostics. Hardware combinations can still
  be distinctive. Neither `snapshot` nor `snapshot --legacy` redacts identifiers.

If you find a way for any of the above to read or write data it shouldn't, or to
escalate privileges, please report it privately as described above.
