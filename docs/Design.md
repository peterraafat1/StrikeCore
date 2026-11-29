# StrikeCore Design & Threat Model

## Architecture

StrikeCore separates **pure Luau combat logic** from **Roblox engine bindings** so the entire core can be type-checked and unit-tested outside Roblox using Lune.

```
Client (Net/Client.luau)
  │  FireServer(abilityId, aimDirection, clientTime)
  ▼
Server (Net/Server.luau)
  │  Converts Vector3 / Player / Raycast LOS into pure types
  ▼
RequestHandler (Core/RequestHandler.luau)
  ├── RateLimiter     (per-player token bucket)
  ├── CombatState     (is attacker alive?)
  ├── Registry        (does ability exist?)
  ├── Cooldowns       (per-player, per-ability)
  ├── HitValidator    (time window, aim, shape, range, LOS)
  └── DamagePipeline  (ordered modifiers + health update)
```

### Module Layout
- `src/init.luau` & `src/Framework.luau`: Public API wiring and lifecycle (`init`, `shutdown`, signals).
- `src/Types.luau` & `src/Config.luau`: Pure-Luau types and validated configuration.
- `src/Abilities/`: `Registry.luau` and `Validate.luau` (definition validation at registration time).
- `src/Core/`: Pure-Luau combat engine (`Cooldowns`, `RateLimiter`, `HitValidator`, `DamagePipeline`, `Modifiers`, `CombatState`, `RequestHandler`, `Signal`, `Logger`).
- `src/Net/`: Roblox-facing `RemoteEvent` bridge (`Protocol`, `Server`, `Client`).

---

## Request Lifecycle

1. **Client** calls `client:request(abilityId, aimDirection)`, sending `(abilityId, aimDirection, Workspace:GetServerTimeNow())` to `StrikeCoreRemotes.Request`.
2. **Server** validates types (`abilityId` string, `aimDirection` finite `Vector3`, `clientTime` finite number) and ignores any extra arguments.
3. **RateLimiter** checks the player's token bucket.
4. **CombatState** verifies the attacker is alive and has a valid character root.
5. **Registry** looks up `abilityId`.
6. **Time Window** checks `|serverTime - clientTime| <= timeToleranceSeconds`.
7. **Cooldowns** verifies the ability is off cooldown for this player.
8. **HitValidator** normalizes `aimDirection` and tests targets against `Ray`, `Cone`, or `Sphere` within `range + targetRadius`, plus optional `LineOfSightFn` raycast.
9. **Windup (if set)**: Cooldown starts immediately and `onResult` returns `{ accepted = true, hits = {} }`. After `windup` seconds, the server re-reads the attacker's position, re-validates hits, applies damage, and fires `Feedback` with `kind = "Resolved"`.
10. **DamagePipeline** runs all registered modifiers sorted by `priority` (ascending) using a frozen `DamageContext`, then applies damage to `CombatState`.

---

## Threat Model (What a Cheater Can Send)

| Cheat Attempt | Server Behavior |
|---------------|-----------------|
| **Extra arguments** (e.g., target IDs, `damage = 9999`, spoofed origin) | Ignored. `Net/Server` only reads `(abilityId, aimDirection, clientTime)` and uses server-side character positions. |
| **Wrong argument types** (strings, nil, tables) | Rejected with `"BadArgs"` before any cooldown or state change. |
| **NaN / Inf / zero `aimDirection`** | Rejected with `"BadArgs"` (normalized vectors fail closed on non-finite or near-zero inputs). |
| **Unknown `abilityId`** | Rejected with `"UnknownAbility"`. |
| **Request spam** | Token bucket drops excess requests (`"RateLimited"`). Garbage requests still consume tokens so cheaters cannot spam for free. |
| **Cooldown bypass** | Server tracks per-player, per-ability cooldowns; rejected with `"Cooldown"`. |
| **Stale or future `clientTime`** | Rejected with `"StaleRequest"` when outside `timeToleranceSeconds`. |
| **Out-of-range target** | Server measures distance from server-side positions; returns `"OutOfRange"` (cooldown still spent if ability was valid). |
| **Shooting through walls** | If `requiresLineOfSight = true`, server raycasts between attacker and target; blocked hits return `"NoLineOfSight"`. |
| **Attacking while dead** | Rejected with `"Dead"`. |
| **Tampering with `DamageContext`** | `DamageContext` is `table.freeze`d before being passed to modifiers. |
| **Erroring signal listener** | Wrapped in `pcall` in `Signal.luau`; logged as a warning without crashing the server loop. |
