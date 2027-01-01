---
status: accepted
date: 2027-01-01
deciders: Jan Drlý
---

# I show the VSync switch under DirectX 12 with a DirectX 12 description

## Context

In [ADR 0011](0011-arm64-vsync-and-frame-rate-limit.md) I hid the **VSync** switch
while DirectX 12 was selected because DirectX 12 has no `d3d9.presentInterval`
override. Later, [ADR 0017](0017-dx12-display-limit.md) and
[ADR 0018](0018-dx12-vsync-on-ac-power.md) made the saved **VSync** preference
control whether DirectX 12 caps to the main screen's display limit when
**Frame Rate Limit** is **Off** (including on AC power when **Only on battery**
is checked). Keeping the switch hidden under DirectX 12 forced players who
wanted uncapped DirectX 12 to switch temporarily to DirectX 9 just to change
**VSync**, then switch back.

## Decision

I supersede the DirectX 9 only switch-visibility lines in
[ADR 0011](0011-arm64-vsync-and-frame-rate-limit.md) and
[ADR 0017](0017-dx12-display-limit.md).

I show the **VSync** toggle in **Graphics > Display** for both DirectX 9 and
DirectX 12, backed by the same saved `vsync` preference:

- Under DirectX 9, the subtitle stays: *"Reduces screen tearing and overrides the
  in-game setting."* (`d3d9.presentInterval` remains exclusive to DirectX 9.)
- Under DirectX 12, the subtitle reads: *"Caps the game at your display’s limit
  when Frame Rate Limit is Off."*

The **MetalFX Upscaling** menu and **Performance Overlay** section remain
DirectX 9 only.

## Consequences

DirectX 12 players can toggle display-limit capping directly without switching
renderers, and the subtitle accurately explains that DirectX 12 does not
override the game's Vertical Sync setting and that an explicit positive
**Frame Rate Limit** takes precedence over **VSync**.

One minor drawback remains: on DirectX 12 with an explicit positive
**Frame Rate Limit** applied everywhere (not battery-only), the **VSync** switch
stays visible and editable even though the explicit cap governs the frame rate.
Keeping it editable avoids hiding a preference that still applies on AC power
with **Only on battery** and on DirectX 9.

## Alternatives considered

I ruled out keeping **VSync** hidden under DirectX 12 because requiring a
renderer switch to reach an active DirectX 12 preference is confusing and easy
to miss.

I also ruled out adding a separate DirectX 12 display-limit switch because
`settings-03.conf` already shares `vsync` across renderers (ADR 0017 and
ADR 0018), and splitting the preference would duplicate controls and complicate
migration and downgrade compatibility.
