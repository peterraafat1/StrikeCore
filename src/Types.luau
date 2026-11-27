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
--   Ray    : a line, `range` studs long, along the aim direction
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

-- Settings for the whole framework. Every field has a default (see Config.luau).
export type Config = {
	rateLimitBurst: number, -- max requests a player can send in a quick burst
	rateLimitRefillPerSecond: number, -- how many request tokens come back per second
	timeToleranceSeconds: number, -- allowed gap between client time and server time
	debugLogging: boolean,
}

-- What a game passes to StrikeCore.init: any subset of Config.
export type PartialConfig = {
	rateLimitBurst: number?,
	rateLimitRefillPerSecond: number?,
	timeToleranceSeconds: number?,
	debugLogging: boolean?,
}

return {}
