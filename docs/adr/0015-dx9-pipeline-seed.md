---
status: accepted
date: 2026-12-28
deciders: Maintainer
---

# I verify the bundled DX9 pipeline seed and ask before exporting recipes

## Context

On a fresh installation I have no learned pipelines to import under
[ADR 0012](0012-arm64-cache-profile-and-log-capture.md). I want d9mt to
recognize common pipelines as the game loads its shaders. I need recipes
from real draws to decide which pipelines belong in that set.

## Decision

I allow one optional metadata file in the signed app. I install it with the
engine, outside the player's writable cache. I discard inherited seed paths.
For `swtor.exe` I check the fixed path and its SHA-256 against the component
and engine inventories before starting Wine. I leave helpers and the DirectX
12 client out of this path.

I ask for consent for each zip. I check the v1 file layout and FNV-1a checks,
select entries used in play and rebuild the file without timing, usage counts,
session identifiers, flags or padding. I sort by recipe bytes to discard the
original order. I never collect the journal, shader store or skip list.

## Consequences

I can ship without a seed. A missing or changed seed in an installation that
expects one requires Repair Engine. I need an app update to change the set.
I lose usage rankings in shared recipes. I must treat these as sanitized
contributions during curation because a raw-cache importer can discard entries
with zero sessions. I still need a live first-run comparison with a curated set.

## Alternatives considered

I ruled out a separate download because it would need its own trust and
update mechanism. I ruled out attaching the player's cache because it
retains session history and may include pipelines the player never used.
