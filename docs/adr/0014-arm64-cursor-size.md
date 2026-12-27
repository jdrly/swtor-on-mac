---
status: accepted
date: 2026-12-28
deciders: Maintainer
---

# I preserve Cursor Size when switching 0.3 builds

## Context

I want a larger game cursor on Retina displays ([#20](https://github.com/jdrly/swtor-on-mac/issues/20)).
Older 0.3 builds reject extra keys in both `settings-03.conf` and the overlay
file from [ADR 0013](0013-arm64-dx9-overlay-and-shaders.md).

## Decision

I extend the exception to [ADR 0010](0010-mach9-arm64.md) with a separate
`cursor-03.conf`. I save it in the same transaction and default to 1x when
it is absent. I apply the chosen multiplier to both clients regardless of
Retina Mode, using the registry options from [Wine ADR 0044](https://github.com/jdrly/wine/blob/17fe3bcce00e08e302c4fbbbfbf6fb6bd26ea9fd/docs/gw2/adr/0044-a-programs-own-cursors-at-a-larger-size.md).

## Consequences

I have one more file to validate and remove on Uninstall. Older launchers
ignore it and preserve the choice when I edit other settings. I keep
`env-arm64` compatible with their wrappers by reading the requested size
from the staged Mac driver settings for the session report.
