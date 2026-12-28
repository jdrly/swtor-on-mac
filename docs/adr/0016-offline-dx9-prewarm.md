---
status: accepted
date: 2026-12-28
deciders: Maintainer
---

# I prepare DirectX 9 shaders before opening the launcher

## Context

Even with a [pipeline seed](0015-dx9-pipeline-seed.md), I can start with
empty compiled caches after installation or a macOS update.

## Decision

I let the optional `d9mt-prewarm.exe` use local shaders, the verified seed and
the player's recipes under the SWTOR profile. I share the game's AIR and PSO
caches. I take an exclusive lease for preparation and a shared one for play.
On Skip or a waiting game I cancel and drain the helper before handoff.

I record an attempt before Wine starts, clear it on cancellation and promote
it to a stamp only on exit 0 with both cache writes confirmed.

## Consequences

I trade time and disk space on the first Play for fewer cold compiles. After
a failure I rely on in-game prewarm until inputs change or I repair the engine.

## Alternatives considered

I use a separate prefix to isolate profiles and Wine shutdown. I ruled out
starting from the preloader because that would delay play after login.
