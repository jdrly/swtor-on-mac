## What changes

<!-- Two to five sentences: what this PR does and why, not a list of files. -->

Closes #

- **Escaped from:** none <!-- or #<issue> for fix PRs -->
- **ADR:** none <!-- or docs/adr/NNNN-... -->

## How to verify

<!-- Steps for the reviewer: the Mac, the starting install, what to click, which log line or test section shows it. -->

## Definition of Done

- [ ] `scripts/verify.sh` passes (ShellCheck, host Bash syntax/fixtures, actionlint, launcher static lint, icon pipeline/lightness gate, and Linux Swift 6 SIL when available), and portable fixtures pass under Bash 3.2.57 (locally or in `Checks`).
- [ ] Mac checks pass (`./build.sh`, `./build.sh --test-model`, `mac-fixtures` / `scripts/test-fixtures.sh`, and `scripts/eval-built-app.sh` verifying signature and 0 `SWTORModelTests` symbols), or pending Mac checks are listed below while this PR stays a draft.
- [ ] Backend, update, or helper changes pass `scripts/test-sandbox.sh`, `scripts/test-update.sh`, or `scripts/test-btm.sh` on a Mac where affected.
- [ ] Launcher UI changes pass `scripts/render-launcher-kit.sh` (`ui-render`) for layout, plus a live macOS runtime check for motion, window chrome, quit, and session handoff when affected.
- [ ] A bug fix has a regression check that fails without the fix (a fixture group in `scripts/fixtures/`, a `SWTORModelTests` assertion, or a `test-sandbox.sh` step where reachable; otherwise the manual check is described above).
- [ ] Install stays all-or-nothing, Uninstall restores Broadsword's folder byte for byte, and 0.1.x migration/rollback remain intact (`backend-030`).
- [ ] No log, `env-arm64`, `launch-receipt.txt`, or Collect Logs archive gains account names, e-mail addresses, the user name, or the launcher's command line.
- [ ] A change on the game's path (wrapper, `env-arm64`, or a pinned component) is nothing measurably slower: session reports before and after (`session-report.sh --compare`).
- [ ] A new component pin updates `prebuilt.lock`, `README.md`, `THIRD_PARTY_NOTICES.md`, and `docs/building.md` together; a Launcher Kit update moves `kit.lock`.
- [ ] The README, or its page in `docs/`, describes the new behaviour; terms follow `CONTEXT.md`, and a new term is added in this PR.
- [ ] A changed decision has an ADR in this PR, or links an existing `accepted` ADR.
- [ ] The independent agent review has no open `Blocker` or `High`, and its verdict is in the PR.
- [ ] The issue's UAT scenario has been clicked through and ticked off in the issue.

## Review

<!-- An independent agent reviews this PR and puts its verdict here or in a comment. Squash-merge (subject = PR title) after a clean verdict (no open Blocker or High) and green checks. -->

- **Verdict:** pending

## Risks and what I didn't do

<!-- Known limits, deferred work, pending Mac checks, effects on existing installs and on the way back to an older version. An empty field is an answer too: write "none". -->
