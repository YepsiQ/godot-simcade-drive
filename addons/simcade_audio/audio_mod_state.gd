class_name AudioModState
extends RefCounted

## Extensible future modification & performance hook contract (ModFactory + Upgrade integration).
## All hooks default to neutral / stock so core VNS sound character stays 100% pure until modified.

enum ExhaustType { STOCK, SPORT }

## Stock vs Sport exhaust tuning (affects exhaust LPF ceiling, gain balance, and event headroom).
var exhaust_type: ExhaustType = ExhaustType.SPORT

## Muffler damping [0.0 = open straight-pipe, 1.0 = heavily muffled street].
## At 0.0 (default) applies zero artificial muffling over the profile's native curves.
var muffler_level: float = 0.0

## Forced induction hooks (ready for future dedicated Turbo / Supercharger VNS layers).
var turbo_enabled: bool = false
var turbo_boost_bar: float = 0.0
var supercharger_enabled: bool = false
var supercharger_whine_gain: float = 0.0
var bov_enabled: bool = false

## Engine swap hook (target EngineAudioProfile ID; empty = active profile).
var engine_swap_profile_id: String = ""

## Rev-limiter ECU upgrade (+0 .. +1500 RPM headroom above stock profile redline).
var rev_limiter_bump_rpm: float = 0.0

## Mechanical engine damage hook [0.0 = healthy, 1.0 = severe misfire/knock].
var engine_damage_level: float = 0.0

func effective_exhaust_lpf_multiplier() -> float:
	var base := 0.72 if exhaust_type == ExhaustType.STOCK else 1.0
	return clampf(base * lerpf(1.0, 0.42, clampf(muffler_level, 0.0, 1.0)), 0.25, 1.0)

func effective_exhaust_gain_multiplier() -> float:
	var base := 0.78 if exhaust_type == ExhaustType.STOCK else 1.0
	return clampf(base * lerpf(1.0, 0.58, clampf(muffler_level, 0.0, 1.0)), 0.25, 1.2)
