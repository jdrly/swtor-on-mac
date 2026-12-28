# SWTOR on Mac agent guidance

Work one prepared issue at a time, within its scope and acceptance criteria, and take the next
one only after this one meets the Definition of Done in [`CONTRIBUTING.md`](CONTRIBUTING.md).
That file also holds the branch, CI cost, privacy and review rules: read it before you name a
branch, commit or push.

`0.3` is the base branch: the ARM64 app on Mach9. `main` is the legacy 0.1.x Rosetta line. Several
pages in [`docs/`](docs) still describe 0.1.x. For 0.3, trust the code,
[ADR 0010](docs/adr/0010-mach9-arm64.md) and later, and the part of
[`docs/building.md`](docs/building.md) above *How I built 0.1.x*. Accepted ADRs are binding; where
the docs are silent, use your judgement and say in the pull request what you chose.

## Layout

- `src/backend/`: `main.sh` runs install, settings, migration, repair and Play from `lib/`.
  `wrapper-arm64.sh` is the preloader hook; `launch-game.sh` verifies the environment it built.
- `src/native/launcher/`: the SwiftUI launcher, compiled together with the shared Launcher Kit
  that `kit.lock` pins. Fix shared controls in the Kit's own repository, then move the pin.
- `src/helpers/`: the C helper for the session, locks and shader preparation.
- `src/som-shim.sh`: ships as `som.sh`, which installed 0.1.x hooks and Collect Logs still call.
- `prebuilt.lock`: URL and SHA-256 of Mach9, Wine, FEX, d9mt and Mullion, which
  `scripts/stage-components.sh` verifies and stages.
- `build.sh`: the app; `--stage-only <dir.app>` stages it on Linux without Xcode.
- `scripts/verify.sh`: the checks your diff needs, against `origin/0.3`.
  `scripts/test-fixtures.sh` runs the fixture groups in `scripts/fixtures/`.

## Working rules

- Test the installer in a sandbox (`SWTOR_ON_MAC_ROOT`, `SWTOR_ON_MAC_DRY_RUN`,
  `scripts/test-sandbox.sh`), never against the real install. Keep the game and Wine windows off
  my screen: I may be playing.
- Run `scripts/verify.sh` while iterating. On Linux, report its `NOT RUN (macOS only)` lines as
  pending. Fix real review findings directly, add only regression tests that earn their place, and
  repeat benchmarks only when a change can affect performance.
- Sign every build that leaves `dist/`: `./build.sh --install` or `scripts/restage-mac.sh` for a
  local install (Developer ID), `scripts/release.sh --dev --no-release` for a DMG to share (signed,
  notarized and stapled).
- Ask me before you tag or create a release, issue or label.

## Runtime invariants

- `wrapper-arm64.sh` sets `WINE_COMPATDB` and, for DirectX 9, `DXVK_CONFIG` with
  `d3d9.allowOutOfRangeVsDefs=True`. `launch-game.sh` rejects any other value, and
  `lib/prewarm.sh` prepares shaders with the same `DXVK_CONFIG`. Change them and the fixtures
  together.
- Migration from 0.1.x to 0.3.0 leaves the old engine, prefix and settings intact so rollback
  works, and carries over keybinds, screenshots and combat logs
  ([ADR 0012](docs/adr/0012-arm64-cache-profile-and-log-capture.md)).

## macOS portability

Linux checks can miss these:

- Start scripts with `#!/bin/bash` and write for macOS's Bash 3.2.57. Run the portable fixtures
  under that version, as Checks does.
- Write for BSD `awk`, `sed` and `sort`. Escape a slash inside an awk bracket expression:
  `[ \/]`, since BSD awk ends the regex at `[ /]`.
- Set `LC_ALL=C` for sorted comparisons and manifests.
- Give Python 3 a regular stdin. To pass it a directory descriptor, move it first:
  `exec 3<&0 </dev/null`.
- In Swift, assign `process.environment` only to override it: `if let environment { … }`.
  Assigning `nil` drops the inherited `HOME` and `PATH`.
- The Linux stand-ins in `scripts/shims/` cover only the forms the fixtures use. A check that needs
  more of macOS belongs in `FX_GROUPS_MACOS`.

## Launcher UI (macOS 26 and 27)

- **Icons:** ship the default and every alternate Dock icon as a native `.icon` bundle with
  `"specular": true` on its artwork, compiled with `actool` (`som_ensure_appicon` in
  `scripts/cache-env.sh`).
- **Focus:** apply `.focusEffectDisabled()` at the window root and to each sheet. Draw an accent
  focus state where the keyboard confirms a choice.
- **Controls:** use the custom dark dropdowns and accent checkboxes. Give a custom toggle an
  `.accessibilityRepresentation` with a real `Toggle`. While a dropdown is open, block the drawer
  with an overlay; `.disabled` would dim it.
- **Scrolling:** use `.scrollIndicators(.never)` with a custom overlay thumb.
- **Fonts:** load a bundled variable font such as `Inter.ttf` through CoreText and set its `wght`
  variation. Stage its license in `stage_licenses` (`build.sh`).
- **Motion:** animate only while the window is visible (`occlusionState`) and Reduce Motion is off.

## Agent skills

- **Issue tracker:** GitHub issues in `jdrly/swtor-on-mac`
  ([`docs/agents/issue-tracker.md`](docs/agents/issue-tracker.md)).
- **Triage labels:** state, type and `area:` labels
  ([`docs/agents/triage-labels.md`](docs/agents/triage-labels.md)).
- **Domain docs:** `CONTEXT.md` for terms, `docs/adr/` for decisions
  ([`docs/agents/domain.md`](docs/agents/domain.md)).
