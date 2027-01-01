---
status: accepted
date: 2027-01-01
deciders: Jan Drlý
---

# I apply the DirectX 12 VSync display limit on AC power when a battery limit turns off

## Context

In [ADR 0017](0017-dx12-display-limit.md), I left DirectX 12 uncapped on AC power
when a positive **Frame Rate Limit** had **Only on battery** checked, because
`wrapper-arm64.sh` used an `elif` that skipped the display-limit branch once the
battery-only check reset `fps` to `0`. With **VSync** on, a player who added a
battery cap unexpectedly lost the display-rate cap when plugged into AC power.

## Decision

I change the **Only on battery** AC-power case in [ADR 0017](0017-dx12-display-limit.md).
On AC power, a battery-only **Frame Rate Limit** behaves identically to **Off**:
with **VSync** saved as on, DirectX 12 still caps at the main screen's display
limit (60 to 240 FPS, falling back to 60); with **VSync** saved as off, DirectX 12
runs uncapped. On battery power, an explicit positive limit still takes precedence.

## Consequences

Plugged-in laptops with a battery cap no longer run DirectX 12 uncapped while
**VSync** is on. Players who want uncapped DirectX 12 on AC power keep **VSync**
off alongside **Only on battery** (or **Off**). No settings file schema changes
are needed.

## Alternatives considered

I ruled out keeping the `elif` shortcut because checking **Only on battery** to
save power on battery should not remove the display-rate cap on AC power while
**VSync** is on. I also ruled out adding a separate AC-power DirectX 12 cap
setting to avoid duplicating **VSync** and **Frame Rate Limit**.
