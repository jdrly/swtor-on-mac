---
status: accepted
date: 2026-12-27
deciders: Maintainer
---

# I keep the DirectX 9 overlay optional and restore shader compatibility

## Context

Earlier 0.3 launchers reject unknown keys in `settings-03.conf`. I need to
keep their settings readable when I go back to one of those builds.
In 0.3.0-dev.6 I also saw two vertex shaders rejected at constant index 305.
I had left the 0.1 compatibility option out of [ADR 0011](0011-arm64-vsync-and-frame-rate-limit.md).

## Decision

I make one exception to the single settings file in [ADR 0010](0010-mach9-arm64.md).
I keep the five overlay preferences in `overlay-03.conf` alongside the original
file. I use the same settings commands and transaction for both. I leave the
overlay off by default and pass it only to the DirectX 9 game.

I restore `d3d9.allowOutOfRangeVsDefs=True` alongside the VSync override in
`DXVK_CONFIG` on every DirectX 9 start. I verify both options before launch.

## Consequences

Older 0.3 builds ignore the extra file and regenerate their own `env-arm64`
on Repair. I leave the 0.1 settings in place for rollback.

I allow vertex shaders to define their own constants above the hardware
limit. d9mt can still reject shaders that read out-of-range API constants
or use relative indexing. I need a live comparison to check the two shaders.
