---
status: accepted
date: 2026-12-25
deciders: Maintainer
---

# I force VSync only on DirectX 9 and offer a 120 FPS limit

## Context

With Vertical Sync off in the game, DirectX 9 can tear and render frames the
display cannot show. I want the launcher switch to work even when the game
has the opposite setting. Both renderers already support a limit of 120 FPS.

## Decision

I turn **VSync** on by default for DirectX 9. I override the game's Vertical
Sync setting in both positions. I set `d3d9.presentInterval=1` for On and
`d3d9.presentInterval=0` for Off. I clear inherited `DXVK_*` settings and
set `DXVK_CONFIG` only when DirectX 9 actually starts, including fallback
from DirectX 12.

I hide the switch for DirectX 12 and keep the preference for the next
DirectX 9 session. I use Mullion's upstream `d3d12.preferredMaxFrameRate`
for positive caps because it already handles presentation timing. I remove
the cap when the limit is off.

I offer Off, 30, 40, 60 and 120 FPS. On a 120 Hz display, each of these
positive limits divides the refresh rate evenly. I replace 45 with 120 to
keep five choices and support high refresh rates.

## Consequences

I read an old 45 FPS limit as 40 to avoid increasing the load. I save the
new value with the next settings change. I import the old VSync preference
when available. A limit is a ceiling. On DirectX 12, synchronization with
the display can reduce the actual rate below the requested cap.

## Alternatives considered

I ruled out a shared VSync switch because DirectX 12 has no equivalent
override. Adding custom Mullion switches would tie the launcher to a fork.
I also left out `d3d9.allowOutOfRangeVsDefs` because relaxing that check
did not make the rejected shaders usable.
