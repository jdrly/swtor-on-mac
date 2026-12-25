---
status: accepted
date: 2026-12-26
deciders: Maintainer
---

# I keep player settings and isolate the 0.3 caches and logs

## Context

I want a player upgrading to 0.3.0 to keep their keybinds and avoid a cold
start without compromising rollback. Mach9 uses the macOS user name for
its Windows profile. Mullion can remove older shaders from a shared cache.

## Decision

I copy the 0.1.x `crossover` settings, screenshots and combat logs into
`prefix-arm64/drive_c/users/$USER` during migration. I verify the copied
files and leave the old prefix intact. I keep existing native profiles and
preserve separate profiles when I cannot identify a single source.

On DirectX 9 I set `D9MT_STATE_CACHE` to the ARM64 `d9mt/state` folder and
`D9MT_STATE_CACHE_MAX=2048`. I check the file signature, format, entry count
and length before copying the pipeline state and its optional journal.
I prefer the Darwin user cache, then the early 0.3 cache under
`~/Library/Caches`. I leave crash guards behind and rebuild the compiled
AIR and PSO caches because the new driver uses different compiled data.

On DirectX 12 I set `MULLION_SHADER_CACHE_PATH` to the ARM64
`mullion/swtor_RC2.exe` folder and `MULLION_USE_DEFAULT_METAL_CACHE=1`.
I verify both at launch. I removed `DXMT_CACHE_DIR` because Mullion ignores it.

## Consequences

I try the import once on Play. Repair can repeat it only when both the
state and journal are missing. I keep five private `wine.log` files and
rotate only after verification. I match each start to its receipt and
`hold.log` by attempt ID. If logging is unavailable I still run the checks.
Collect Logs flags a failed check before showing an older session.
