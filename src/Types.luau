--!strict
--[[
	Types.luau
	Shared type definitions. This module has no runtime code on purpose.

	Only types that do NOT depend on Roblox classes live here, so the pure
	logic can be type-checked and tested outside Roblox (with Lune).
	Types that need Vector3 / Player (HitRequest, HitResult, ...) are added
	later, next to the Roblox-facing code (Net/Server).
]]

-- How an ability finds its victims. All shapes are measured from the attacker:
--   Ray    : a line, `range` studs long, along the aim direction (hits only the CLOSEST target)
--   Sphere : everything within `range` studs of the attacker
--   Cone   : within `range` studs AND inside `coneAngle` degrees of the aim direction
export type HitShape = "Ray" | "Sphere" | "Cone"

export type AbilityDef = {
	id: string,
	damage: number, -- base damage, >= 0
	range: number, -- studs, > 0
	cooldown: number, -- seconds, >= 0
	windup: number?, -- seconds before the hit resolves, >= 0
	hitShape: HitShape,
	coneAngle: number?, -- degrees (full angle), required for Cone, 0 < angle <= 360
	requiresLineOfSight: boolean?,
	tags: { string }?,
}

-- A plain 3D point or direction. The pure logic uses this instead of Roblox's
-- Vector3, so it can run (and be tested) outside Roblox. Net/Server converts.
export type Vec3 = { x: number, y: number, z: number }

-- Answers "can `from` see `to`?" (no wall in between). In the game this is a raycast;
-- in tests it is a simple fake. Injected so the hit logic stays pure.
export type LineOfSightFn = (from: Vec3, to: Vec3) -> boolean

-- Something an ability could hit: an id (a player's UserId or an NPC id) and where it is.
export type Target = { id: number, position: Vec3 }

-- Why a request did not (fully) work. See docs/Design.md for when each one is used.
export type RejectReason =
	"Cooldown"
	| "RateLimited"
	| "OutOfRange"
	| "NoLineOfSight"
	| "BadArgs"
	| "Dead"
	| "UnknownAbility"
	| "StaleRequest"

export type HitInfo = {
	targetId: number,
	finalDamage: number, -- damage after all modifiers
	killed: boolean, -- true when this hit took the target to 0 health
}

-- The answer to a request.
--   accepted = false : nothing happened; `reason` says why (and `hits` is empty).
--   accepted = true  : the ability was used (the cooldown started).
--                      `hits` lists who was damaged. If nobody was hit, `reason` is
--                      "OutOfRange" or "NoLineOfSight". With a windup, `hits` is empty here
--                      because the hit resolves later.
export type HitResult = {
	accepted: boolean,
	reason: RejectReason?,
	hits: { HitInfo },
}

-- Information a damage modifier can read. It is FROZEN: modifiers cannot change it.
export type DamageContext = {
	attackerId: number,
	victimId: number,
	abilityId: string,
	tags: { string }, -- the ability's tags ({} when it has none)
	baseDamage: number, -- the ability's damage before any modifier
}

-- A step in the damage pipeline (armor, buff, crit, ...).
-- Lower `priority` runs first; equal priorities run in the order they were added.
-- `apply` receives the damage so far and returns the new damage. It must not yield.
export type Modifier = {
	id: string,
	priority: number,
	apply: (damage: number, ctx: DamageContext) -> number,
}

-- What happened when damage was applied to an entity.
export type DamageResult = {
	applied: number, -- health actually removed (never more than the entity had)
	health: number, -- health after the hit
	killed: boolean, -- true only on the hit that takes health to 0
	blocked: ("Dead" | "Invulnerable" | "Unknown")?, -- why nothing was applied, if so
}

-- Settings for the whole framework. Every field has a default (see Config.luau).
export type Config = {
	rateLimitBurst: number, -- max requests a player can send in a quick burst
	rateLimitRefillPerSecond: number, -- how many request tokens come back per second
	timeToleranceSeconds: number, -- allowed gap between client time and server time
	targetRadius: number, -- studs; how "fat" a target is when checking hits
	debugLogging: boolean,
}

-- What a game passes to StrikeCore.init: any subset of Config.
export type PartialConfig = {
	rateLimitBurst: number?,
	rateLimitRefillPerSecond: number?,
	timeToleranceSeconds: number?,
	targetRadius: number?,
	debugLogging: boolean?,
}

return {}
