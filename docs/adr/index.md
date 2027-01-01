# Architecture Decision Records

An ADR records a decision or a proposed direction. **Its existence does not prove that the
behaviour is implemented.** When the code and an ADR differ, the code and its checks describe
what runs; the ADR stays the target and the difference is recorded as a gap.

## Statuses

| Status | Meaning |
|---|---|
| `proposed` | Awaiting discussion; **not an implementation specification**. |
| `accepted` | The valid target contract. |
| `superseded by ADR-NNNN` | Historical context; follow its successor. |
| `deprecated` | Don't use this approach in new work. |

## When to write an ADR

Only when there were real alternatives with consequences that matter. Ask: “Will someone want
to know a year from now why this wasn't done differently?” Tool choices and style rules belong in
`CONTRIBUTING.md`, not in an ADR.

## Format

`NNNN-english-slug.md`, in English, started from [0000-template.md](0000-template.md). Never reuse
a number; keep superseded records and change their status. Write only what a source shows, and
put what isn't decided under *Open questions*.

## Records

This table is the status source of truth. Update both it and the ADR's frontmatter.

| # | Decision | Status |
|---|---|---|
| [0001](0001-one-engine-crossover-26-3.md) | The game runs on one Wine engine: CrossOver 26.3 with Wine 11, the engine SWGL on Mac uses | `accepted` |
| [0002](0002-engine-downloaded-not-redistributed.md) | The engine is downloaded from its official source at install time, never bundled or mirrored (no mirror for licensing reasons) | `superseded by ADR-0006` |
| [0003](0003-hook-through-the-preloaders.md) | A wrapper in the preloaders' place; all-or-nothing Install; Uninstall puts Broadsword's folder back | `accepted` |
| [0004](0004-releases-in-two-halves.md) | Releases built by CI and finished on the maintainer's Mac; development builds are pre-releases only | `superseded by ADR-0007` |
| [0005](0005-no-background-helper.md) | No background helper: nothing of SWTOR on Mac runs while the app is closed; the app checks the launcher hook when it opens | `accepted` |
| [0006](0006-engine-downloaded-from-jdrly-wine-engine.md) | The engine is downloaded at install time from jdrly/wine-engine, a byte-for-byte copy of athei's gone release with its source, never bundled | `accepted` |
| [0007](0007-releases-from-the-maintainers-mac.md) | Releases are built, checked and published from the maintainer's Mac, gated by a binary-diff against the played release candidate and the last release; CI builds no release | `accepted` |
| [0008](0008-settings-per-renderer.md) | One app keeps a set of settings per renderer in one settings.conf (DirectX 9's as before, DirectX 12's as `dx12.` lines); the game runs with the set of the client that starts | `superseded by ADR-0009` |
| [0009](0009-dx12-in-releases-and-bundled-mullion.md) | Releases carry the experimental DirectX 12 toggle (macOS 26.4+), both settings sets in `settings.conf`, and bundled, signed Mullion in `Resources/mullion/` | `accepted` |
| [0010](0010-mach9-arm64.md) | I run the 0.3 game on Mach9 and keep the 0.1 update available | `accepted` |
| [0011](0011-arm64-vsync-and-frame-rate-limit.md) | I force VSync only on DirectX 9 and offer a 120 FPS limit | `accepted` |
| [0012](0012-arm64-cache-profile-and-log-capture.md) | I keep player settings and isolate the 0.3 caches and logs | `accepted` |
| [0013](0013-arm64-dx9-overlay-and-shaders.md) | I keep the DirectX 9 overlay optional and restore shader compatibility | `accepted` |
| [0014](0014-arm64-cursor-size.md) | I preserve Cursor Size when switching 0.3 builds | `accepted` |
| [0015](0015-dx9-pipeline-seed.md) | I verify the bundled DX9 pipeline seed and ask before exporting recipes | `accepted` |
| [0016](0016-offline-dx9-prewarm.md) | I prepare DirectX 9 shaders before opening the launcher | `accepted` |
| [0017](0017-dx12-display-limit.md) | I cap DirectX 12 at the display limit by default | `accepted` |
| [0018](0018-dx12-vsync-on-ac-power.md) | I apply the DirectX 12 VSync display limit on AC power when a battery limit turns off | `accepted` |
| [0019](0019-dx12-vsync-visibility.md) | I show the VSync switch under DirectX 12 with a DirectX 12 description | `accepted` |
