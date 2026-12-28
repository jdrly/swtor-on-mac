---
status: accepted
date: 2026-12-28
deciders: Maintainer
---

# I prepare DirectX 9 shaders before opening the launcher

## Context

I can ship pipeline recipes under [ADR 0015](0015-dx9-pipeline-seed.md),
but a fresh installation or macOS update can still leave the compiled caches cold.
I need the player's installed shaders and the exact driver the game uses.

## Decision

I make `d9mt-prewarm.exe` optional. I let this one offline helper use the
verified seed and the player's state file with the SWTOR profile. I give it a
separate Wine prefix and point it at the game's AIR and PSO caches. I pass
only local files as inputs. I keep launcher arguments out of preparation.

I take an exclusive lease for preparation and a shared lease for the game.
I let Skip or a waiting game cancel preparation. I wait for the child and
its prefix's server before handing over the lease.

I record the attempt before starting Wine. I promote it to a success stamp
only after exit 0 and confirmation of both cache writes. I clear the attempt
on cancellation. I keep it after other failures and empty or unresolved
recipe sets to prevent repeated attempts on every Play.

## Consequences

I spend extra time and disk space on the first eligible Play. A transient
failure can defer optimization until the inputs change or I repair the engine.
I retain the in-game seed path. I still need to measure cold and warm starts
and check Skip on a Mac with a matching driver and helper.

## Alternatives considered

I ruled out running under the game prefix because I want to isolate profile
data and Wine shutdown. I ruled out starting from the preloader because
that would delay a game launch after authentication.
