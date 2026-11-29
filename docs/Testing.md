# StrikeCore Testing Guide

## Running the Test Suite

StrikeCore uses [Lune](https://lune-org.github.io/docs/) to run all unit tests in pure Luau (no Roblox Studio required):

```powershell
lune run tests/run
```

Expected result:
```
240 passed, 0 failed
```

`tests/run.luau` exits with code `1` if any test fails, so it can be used directly in CI.

---

## Test Structure

- `tests/Harness.luau` — Minimal `describe` / `it` / assertion runner.
- `tests/run.luau` — Entry point that executes all 14 spec files:

| Spec File | Coverage |
|-----------|----------|
| `Config.spec.luau` | Defaults, overrides, frozen tables, unknown keys, NaN/Inf/range checks. |
| `Validate.spec.luau` | Ability definition validation (shapes, coneAngle, types, unknown fields). |
| `Registry.spec.luau` | Registration, lookup, duplicates, frozen copies, isolation. |
| `Cooldowns.spec.luau` | Per-player/per-ability timers, zero cooldown, reset, NaN fail-closed. |
| `RateLimiter.spec.luau` | Burst, refill over time, per-player buckets, backwards time, NaN fail-closed. |
| `HitValidator.spec.luau` | `Ray`, `Cone`, `Sphere`, aim normalization, time window, LOS raycast fakes. |
| `Logger.spec.luau` | Sink forwarding and `debugLogging` toggle. |
| `CombatState.spec.luau` | Entity registration, health, damage, death, invulnerability. |
| `Modifiers.spec.luau` | Priority ordering, insertion-order ties, add/remove. |
| `DamagePipeline.spec.luau` | Modifier execution, frozen `DamageContext`, final damage clamping. |
| `Signal.spec.luau` | Connect/disconnect, error isolation, re-entrancy safety. |
| `RequestHandler.spec.luau` | Full request pipeline, cheat rejections, windup cancellation/resolution. |
| `Framework.spec.luau` | Lifecycle (`init`, `shutdown`), server/client guards, NPC helpers. |
| `StrikeCore.spec.luau` | Public entry point (`src/init.luau`) loading and pre-init behavior. |

---

## Adding a New Test

1. Create `tests/<Module>.spec.luau` returning a function that registers tests via `Harness`.
2. Add `{ name = "<Module>", define = require("./<Module>.spec") }` to `specs` in `tests/run.luau`.
3. Run `lune run tests/run` to verify.

---

## Verifying the Rojo Build

To verify both the library model and the demo place build cleanly with Rojo:

```powershell
rojo build default.project.json -o StrikeCore.rbxm
rojo build demo.project.json -o StrikeCoreDemo.rbxl
```
