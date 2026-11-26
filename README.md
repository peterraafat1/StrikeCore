# StrikeCore

A small, reusable, server-authoritative combat framework for Roblox, written in strict Luau.

> **Status:** early development. Not usable yet.

## Why server-authoritative

In a client-authoritative combat system, a cheater can send any damage value, any target and any timing. StrikeCore flips this: the client only sends an intent (which ability, which direction), and the server decides everything else: origin, targets, range, line of sight, cooldowns and damage.

## Planned features (v1)

- Abilities defined as data (damage, range, cooldown, windup, hit shape)
- Hit shapes: Ray, Sphere and Cone
- Server-side hit validation (range, facing, line of sight, timing)
- Per-player cooldowns and request rate limiting
- Damage pipeline with ordered modifiers (armor, buffs, crits)
- Events for client feedback (hit, blocked, rejected)
- Test suite for the pure logic
- Demo arena with a "cheat" button that shows the server rejecting bad requests

## Roadmap

See `docs/` for design notes as they are written. Lag compensation and projectiles are planned for v2.

## License

MIT, see [LICENSE](LICENSE).