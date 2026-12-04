---
status: accepted
date: 2026-12-04
deciders: Jan Drlý
---

# Releases carry the experimental DirectX 12 toggle (macOS 26.4+), both settings sets, and bundled Mullion

## Context

[ADR 0008](0008-settings-per-renderer.md) kept DirectX 12 and the two-set `settings.conf` in
development builds only: release builds hid the toggle, read only the DirectX 9 set and dropped
`dx12.` lines when writing `settings.conf`. Meanwhile `som.sh` downloaded Mullion from GitHub at
install time, so Mullion's `winemetal.so` lived outside the signed, notarized app bundle.

DirectX 12 on Mullion is now ready to ship as an opt-in experimental option from `main` in 0.1.11.
To unify the DirectX 9 and DirectX 12 branches without raising the DirectX 9 macOS 26.0 floor or
shipping an unsigned DirectX 12 bridge, Jan decided to open the experimental DirectX 12 toggle to
releases on macOS 26.4+, keep both settings sets across all channels, and bundle and sign Mullion
inside the app (while keeping the Wine engine downloaded at install time per
[ADR 0006](0006-engine-downloaded-from-jdrly-wine-engine.md)).

## Decision

This record supersedes [ADR 0008](0008-settings-per-renderer.md) on release-channel availability,
while keeping its two-set `settings.conf` layout, global Retina mode, per-client execution and
fallback, atomic rollback, and read-before-write rules.

- **DirectX 12 in releases (off by default, experimental, Mullion on Metal 3).** Both releases and
  development builds show *DirectX 12 (experimental)* in Settings (off by default), default
  `dx12driver` to `mullion-mtl3` (Mullion on Metal 3, the only driver known to work with SWTOR's
  DirectX 12 client today — Mullion on Metal 4 hangs on splash and D3DMetal opens an empty window),
  and preserve both the DirectX 9 and DirectX 12 settings sets in `settings.conf`. Release builds
  lock DirectX 12 to `mullion-mtl3`: Settings hides the *DirectX 12 Driver* picker,
  `som.sh set dx12driver` refuses cleanly, and `som.sh` always resolves the effective driver to
  `mullion-mtl3` regardless of any other `dx12driver` value carried over in `settings.conf` from a
  development build; and if a release app opens over an install whose `env` still starts DirectX 12
  with another driver (before Update or Reinstall), *Play SWTOR* blocks launch and asks for Update
  or Reinstall first (*Show* still works for a running launcher or game). Only genuinely
  development-only behaviour stays gated to development builds:
  DirectX 12 driver selection (`mullion-mtl3`, `mullion`, `gptk`, `gptk-mtl3`), Debug Logging
  defaulting to on, `d9mt-ab.sh` A/B switches, `som.sh dx12-gptk` Apple DMG import, disabled
  automatic update checks, the development build badge and About line, and
  `SWTOR_ON_MAC_MULLION_DIR`.
- **macOS 26.4 floor for DirectX 12; DirectX 9 stays 26.0+.** Below macOS 26.4 (26.0–26.3),
  Settings hides the DirectX 12 controls with a short note explaining that DirectX 12 requires
  macOS 26.4 or later; `som.sh set dx12*` refuses with that reason (and release builds refuse
  `som.sh set dx12driver` as development-only); Collect Logs reports DirectX 9's
  settings set; and any carried-over `dx12=on` falls back to `swtor.exe` with DirectX 9's settings
  set and logs why in `wine.log` and `hold.log`.
- **Mullion bundled and signed inside the app.** `build.sh` reads `MULLION_*` from `src/som.sh`
  (single source of truth), verifies the pinned archive's SHA-256 and `VERSION` commit fresh on
  every build, bundles Mullion's files into `Contents/Resources/mullion/` and its licenses into
  `Contents/Resources/Licenses/mullion/`, and ad-hoc signs `winemetal.so`. `scripts/release.sh`
  signs `Contents/Resources/mullion/x86_64-unix/winemetal.so` inside-out with Developer ID,
  hardened runtime and timestamp before notarization. `SWTOR_ON_MAC_MULLION_DIR` overrides Mullion
  for local development builds only and is refused for releases.
- **Direct install, payload marker, and same-engine rollback.** `som.sh` installs Mullion into the
  engine's `lib/wine/dxgi/dxmt` tree directly from `Resources/mullion/` with no runtime GitHub
  download, keeping `.stock` backups and leaving d9mt's main-tree bridge untouched. The `.mullion`
  marker hashes the bundled payload (`bundle-<sha256>` over `VERSION` and `MULLION_FILES`,
  including the signed `winemetal.so` bytes), invalidating pre-bundle archive marks and re-signed
  builds so upgrades install the signed bridge. Same-engine reinstall rollback covers the `dxmt`
  and `gptk` trees (including any `gptk-import`), `.mullion` and `env` so a failed or cancelled
  install never leaves mixed driver files or a dangling library path.
- **Engine DXGI preservation.** Unpacking the Wine engine verifies both `lib/wine/dxgi/dxmt` and
  `lib/wine/dxgi/gptk` (including `d3d12.so`'s target `lib/external/libd3dshared.dylib`) before
  replacing the engine.

## Consequences

- Players on macOS 26.4+ can try DirectX 12 from regular signed, notarized releases with automatic
  updates, and switching between releases and development builds no longer discards `dx12.`
  settings.
- The app bundle grows by Mullion's binaries and licenses (~2.5 MB compressed), and building an app
  without `SWTOR_ON_MAC_MULLION_DIR` requires the pinned Mullion archive in `.cache/` or network
  access to fetch it.
- Players on macOS 26.0–26.3 keep full DirectX 9 support, but cannot enable DirectX 12 until they
  update macOS to 26.4 or later.
- Downgrading to release 0.1.10 or earlier and writing Settings there still discards `dx12.` lines,
  because those older releases only knew the DirectX 9 set.

## Alternatives considered

- **Keep DirectX 12 in development builds only:** forces players who want to test DirectX 12 onto
  pre-releases without automatic updates and keeps a long-lived `dx12` branch diverging from
  `main`.
- **Keep downloading Mullion from GitHub at install time:** leaves Mullion's `winemetal.so` outside
  the app's Developer ID signature and notarization ticket, adds a runtime download failure mode,
  and diverges from how d9mt and the patched Wine libraries ship.
- **Raise the whole app's minimum macOS version to 26.4:** drops players on macOS 26.0–26.3 whose
  DirectX 9 setup already works cleanly.
