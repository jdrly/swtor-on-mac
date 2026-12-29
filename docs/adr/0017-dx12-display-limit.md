---
status: accepted
date: 2026-12-29
deciders: Maintainer
---

# I cap DirectX 12 at the display limit by default

## Context

The DirectX 12 client can draw more frames than the display can show.
I want to avoid the extra heat while keeping an uncapped option.

## Decision

I change the DirectX 12 **Off** case in [ADR 0011](0011-arm64-vsync-and-frame-rate-limit.md).
With VSync saved as on, I use the main screen's display limit at game start
for Mullion's `d3d12.preferredMaxFrameRate`. I bound it to 60 through 240 FPS
and use 60 if I cannot read it. With VSync saved as off, I remove the cap.

I keep the VSync switch and the presentation interval override exclusive to
DirectX 9. I honor an explicit limit on either renderer, including leaving
it off on AC power when **Only on battery** is checked.

## Consequences

I read the display once before the game window exists. Moving the window
or changing display settings during play can leave the cap out of date.
I keep the same settings file so earlier builds still read **Off** as uncapped.
