# Contributing

Thanks for helping with SWTOR on Mac.

- **Bugs:** open a [bug report](https://github.com/jdrly/swtor-on-mac/issues/new/choose) with
  the Collect Logs zip (SWTOR on Mac > Collect Logs…), or contact Pharaphobia on
  [Discord](https://discord.gg/AnV3fZWz2b). Never send them to Broadsword or SWTOR customer
  support.
- **Security problems:** privately, as [SECURITY.md](SECURITY.md) describes, not as a public
  issue.
- **Pull requests** are welcome. For anything larger than a small fix, open an issue first so we
  can agree on the approach. The rest of this file is how work is specified, reviewed and
  merged.

By contributing you agree that your contribution is licensed under the [zlib license](LICENSE),
like the rest of the code. Changes to Wine, FEX, d9mt and Mullion go to their own repositories,
under their own licenses.

## Before you start

```bash
gh auth status   # GitHub authentication
```

Read [CONTEXT.md](CONTEXT.md). Without it you are likely to introduce synonyms that come back in
review.

## Sources of truth and reading order

1. **[CONTEXT.md](CONTEXT.md)**: the terms to use.
2. **[docs/adr/](docs/adr/index.md)**: accepted decisions. An ADR with status `accepted` is the
   target contract even when the code differs. Record the difference as a gap; **don't weaken an
   ADR to match the current code**.
3. **[README.md](README.md)** and its pages in **[docs/](docs)**: what the app does, its settings
   ([docs/settings.md](docs/settings.md)), what it changes on disk and how it works
   ([docs/how-it-works.md](docs/how-it-works.md)), how it is built, tested and released
   ([docs/building.md](docs/building.md), [docs/testing.md](docs/testing.md)). Several pages still
   describe 0.1.x; for 0.3 the code and ADR 0010 onwards win.
4. **[release-notes/README.md](release-notes/README.md)**: the release notes format.
5. **The code and its tests**: [AGENTS.md](AGENTS.md#layout) maps the 0.3 tree and holds the
   macOS portability, runtime and launcher rules for code.

If two sources conflict, report the conflict instead of silently choosing one.

## Issues

- Every change that isn't trivial starts from an issue. Players report with the **bug report**
  or **idea** forms; planned work is written as a **task**, a precise specification.
- Titles use `Context: Actionable result`, for example
  `Engine download: Resume a download that broke off`. The issue, the pull request and the squash
  commit carry the same title.
- The area is a label, never a title prefix (see
  [docs/agents/triage-labels.md](docs/agents/triage-labels.md)).
- *Affected areas* lists only paths you have verified in the repository.
- *Verification (UAT)* is a scenario a non-technical player can click through on their Mac: each
  step is an action and, after the arrow, the expected result.

## Branches

- Branch from `0.3` and open the pull request into `0.3`. `main` is the legacy 0.1.x Rosetta
  line. Nobody pushes directly to `0.3`, `main` or `dev`.
- Name the branch `<type>/<issue>-<short-description>`, in English `lower-case-kebab-case`, for
  example `fix/42-engine-download-resume`. Types: `feat`, `fix`, `perf`, `test`, `chore`,
  `docs`. A change without an issue leaves out the number. Branch names are public: see
  [Keep private](#keep-private).
- One branch is one issue. If separate work turns up, open another issue.

## Commits

- Write commit messages in **English**, in the imperative (`add`, `fix`, `remove`; not `added`
  or `adding`).
- The subject follows the title form, `Context: what the commit does`, for example
  `Backend: resume the engine download where it stopped`. No emoji, no scope tags. A release
  commit starts with its version (`0.3.0: …`).
- Add a body when the why isn't obvious: the evidence, what was measured, what was not done.
  Several focused commits are fine; they are squashed on merge.

## Pull requests

- The PR title is **identical to the issue title**, when there is an issue.
- Fill in the [template](.github/PULL_REQUEST_TEMPLATE.md), with `Closes #<issue>`.
- Keep the PR a **draft** until it meets the Definition of Done.
- Keep changes focused: don't mix a change with unrelated refactoring, which gets its own issue
  and PR. Update the README, or its page in `docs/`, when behaviour changes.
- **Review and merge.** An agent that didn't write the change reviews every PR; its verdict goes
  into the PR, as a comment or in the description. I **squash-merge** it, with the PR title as the
  commit subject, once that verdict has no open `Blocker` or `High` **and** `gate` is green. I don't
  review code by hand.

## Checks and CI cost

- **Free:** every pull request runs [Checks](.github/workflows/checks.yml) on GitHub's Linux
  runners: `lint` and the portable fixtures under Bash 3.2.57. `gate` requires both.
- **Paid:** the [Mac checks](.depot/workflows/checks.yml) start only by hand, with my approval, for
  releases and pin checks.
- **Spend nothing while editing.** Run `scripts/verify.sh` first: it picks ShellCheck, actionlint
  and the portable fixtures for your diff. Get the review, batch its fixes, then push one reviewed
  candidate.
- When a check fails, read its log and reproduce it locally. Push again only with a fix; an empty
  commit or an unchanged retry proves nothing.

## Code review

- Read the issue and its UAT before the diff.
- Classify every finding by severity. `Blocker` and `High` prevent the merge; `Medium` and
  `Low` may merge with a follow-up issue.

  | Severity | Meaning |
  |---|---|
  | `Blocker` | The pull request must not merge until it is resolved. |
  | `High` | Materially wrong behaviour, or a hard project-rule violation. |
  | `Medium` | Significant duplication, overengineering or maintainability risk. |
  | `Low` | Local cleanup that can go with related work. |

- In this project a finding is a `Blocker` by default when it can **leave Broadsword's install in
  a state Uninstall can't restore**, **put account data into a log or the Collect Logs zip**, or
  **break the update path** (the feed, its signature, *Update to X.Y.Z*). A player can't
  recover from those by installing the next version.
- A finding describes **one problem with one fix boundary**, not one affected file.
- Findings stay in the pull request as review threads; never commit a review ledger. Decisions
  that should outlive the review (accepted risks, deferred work) go into the PR description.

## Definition of Done

A change is done only when all of these hold:

- [ ] `scripts/verify.sh` passes, and a run on Linux lists what is still pending on a Mac. A native
      change also passes `./build.sh` (Xcode 27) and the launcher model test on a Mac.
- [ ] A change to `src/backend/`, the helper or Collect Logs passes `scripts/test-sandbox.sh` on a
      Mac (it needs the official SWTOR Mac app installed, and touches only a sandbox). A change to
      updates (Sparkle, the feed) is tested with `scripts/test-update.sh`.
- [ ] A bug fix has a regression check that fails without the fix: a fixture group in
      `scripts/fixtures/` or a `test-sandbox.sh` step where they can reach it, otherwise a manual
      check written in the PR.
- [ ] Install stays all-or-nothing, and Uninstall still puts Broadsword's folder back byte for
      byte (`backend-030` and `test-sandbox.sh` check this).
- [ ] Migration from 0.1.x and rollback to it still work (`backend-030`).
- [ ] No log, `env-arm64` or Collect Logs file gains account names, e-mail addresses, the user name
      or the launcher's command line.
- [ ] A change on the game's path (the wrapper, `env-arm64`, a pinned component) is
      nothing measurably slower: session reports of the same scene before and after
      (`session-report.sh --compare`).
- [ ] A new component pin changes its URL and SHA-256 in `prebuilt.lock` together with the
      commits named in `README.md`, `THIRD_PARTY_NOTICES.md` and `docs/building.md`. A new Launcher
      Kit changes `kit.lock`.
- [ ] The README, or its page in `docs/`, describes the new behaviour. Terms follow `CONTEXT.md`;
      a new term is added in the same PR.
- [ ] A changed decision has an ADR in the same PR, or links an existing `accepted` ADR.
- [ ] The independent agent review has no open `Blocker` or `High`, and its verdict is in the PR.
- [ ] The issue's UAT scenario has been clicked through and ticked off in the issue.

## Keep private

This repository is public, and so is every branch name, commit, issue, PR, doc and asset in it.
Describe the change in the project's own terms, and keep these out:

- Game files, Broadsword's launcher or Wine, and reverse-engineering output.
- Account data and player logs, including the launcher's command line.
- Names, URLs and IDs of private design files and tools, and internal hostnames.
- Credentials and signing material: the Developer ID, notarization credentials and Sparkle's EdDSA
  key.

## Never do these things

- Test against the real install when the sandbox can do it: use `SWTOR_ON_MAC_ROOT` and
  `SWTOR_ON_MAC_DRY_RUN` ([docs/testing.md](docs/testing.md)).
- Change anything in Broadsword's install beyond what *What it changes* in
  [docs/how-it-works.md](docs/how-it-works.md) lists.
- Bundle the Wine engine in the app (ADR-0006).
- Put a development build into the update feed or a regular release.
- Tell players to contact Broadsword or SWTOR customer support about SWTOR on Mac.
- Add a dependency without my approval.
- Change `CONTEXT.md` or an ADR incidentally during unrelated work.
