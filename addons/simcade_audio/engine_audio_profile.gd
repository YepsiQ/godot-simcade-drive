class_name EngineAudioProfile
extends Resource

## Reusable Engine Audio Profile & Bank Contract for SimcadeAudio (MotorAudio VNS).
## Decouples the VNS playback core from any single vehicle or recording bank,
## supporting 9 engine families and strict legal separation between local evaluation
## references and commercial-licensed production banks.

enum EngineFamily {
	INLINE_4,
	BOXER_4,
	INLINE_6,
	FLAT_6,
	V6,
	CROSS_PLANE_V8,
	FLAT_PLANE_V8,
	V10,
	V12,
	WANKEL_ROTARY,
}

const FAMILY_NAMES := {
	EngineFamily.INLINE_4: "INLINE_4",
	EngineFamily.BOXER_4: "BOXER_4",
	EngineFamily.INLINE_6: "INLINE_6",
	EngineFamily.FLAT_6: "FLAT_6",
	EngineFamily.V6: "V6",
	EngineFamily.CROSS_PLANE_V8: "CROSS_PLANE_V8",
	EngineFamily.FLAT_PLANE_V8: "FLAT_PLANE_V8",
	EngineFamily.V10: "V10",
	EngineFamily.V12: "V12",
	EngineFamily.WANKEL_ROTARY: "WANKEL_ROTARY",
}

var profile_id: String = ""
var display_name: String = ""
var engine_family: EngineFamily = EngineFamily.V12
var cylinders: int = 12
var combustion_cycle: String = "four_stroke"
var combustion_events_per_rev: float = 4.0

## Legal separation contract: "local_eval_reference" vs "production_licensed"
var bank_tier: String = "local_eval_reference"
var commercial_redistribution: bool = false
var license_note: String = ""
var audio_root_abs: String = ""

## RPM & drivetrain bounds
var idle_rpm: float = 1150.0
var redline_rpm: float = 8900.0
var rev_limit_rpm: float = 9000.0
var maximum_theoretical_rpm: float = 9500.0
var is_turbo: bool = false
var max_boost_bar: float = 0.0
var gears: Array[float] = [3.15, 2.15, 1.56, 1.18, 0.94, 0.77]
var diff_ratio: float = 3.90

## Profile default sub-dictionaries
var transmission_defaults: Dictionary = {}
var limiter_defaults: Dictionary = {}
var layers: Dictionary = {}
var events: Dictionary = {}
var raw_audition_clips: Array = []

static func parse_family(name_str: String) -> EngineFamily:
	var u := name_str.to_upper()
	for k in FAMILY_NAMES.keys():
		if FAMILY_NAMES[k] == u:
			return k
	return EngineFamily.V12

static func default_combustion_events_per_rev(family: EngineFamily, cyl_count: int, cycle: String) -> float:
	if family == EngineFamily.WANKEL_ROTARY:
		return float(maxi(1, cyl_count))
	if cycle == "two_stroke":
		return float(maxi(1, cyl_count))
	return float(maxi(1, cyl_count)) * 0.5

static func load_from_json(json_abs_path: String) -> EngineAudioProfile:
	var txt := FileAccess.get_file_as_string(json_abs_path)
	if txt.is_empty():
		push_error("EngineAudioProfile: cannot read %s" % json_abs_path)
		return null
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("EngineAudioProfile: invalid JSON %s" % json_abs_path)
		return null
	var d: Dictionary = parsed

	var p: EngineAudioProfile = load("res://addons/simcade_audio/engine_audio_profile.gd").new()
	p.profile_id = String(d.get("profile_id", json_abs_path.get_file().get_basename()))
	p.display_name = String(d.get("display_name", p.profile_id))
	p.engine_family = parse_family(String(d.get("engine_family", "V12")))
	p.cylinders = int(d.get("cylinders", 12))
	p.combustion_cycle = String(d.get("combustion_cycle", "four_stroke"))
	p.combustion_events_per_rev = float(d.get(
		"combustion_events_per_rev",
		default_combustion_events_per_rev(p.engine_family, p.cylinders, p.combustion_cycle)
	))
	p.bank_tier = String(d.get("bank_tier", "local_eval_reference"))
	p.commercial_redistribution = bool(d.get("commercial_redistribution", false))
	p.license_note = String(d.get("license_note", ""))

	var rel_root := String(d.get("audio_root_rel", ""))
	if rel_root.is_empty():
		p.audio_root_abs = json_abs_path.get_base_dir()
	else:
		var base_dir := json_abs_path.get_base_dir()
		if base_dir.begins_with("res://"):
			var rel_joined := base_dir.trim_prefix("res://").path_join(rel_root).simplify_path()
			p.audio_root_abs = "res://" + rel_joined.trim_prefix("/")
		else:
			p.audio_root_abs = base_dir.path_join(rel_root).simplify_path()

	p.idle_rpm = float(d.get("idle_rpm", 1000.0))
	p.redline_rpm = float(d.get("redline_rpm", 8000.0))
	p.rev_limit_rpm = float(d.get("rev_limit_rpm", p.redline_rpm + 150.0))
	p.maximum_theoretical_rpm = float(d.get("maximum_theoretical_rpm", p.rev_limit_rpm + 500.0))
	p.is_turbo = bool(d.get("is_turbo", false))
	p.max_boost_bar = float(d.get("max_boost_bar", 0.0))
	p.gears.clear()
	for g in d.get("gears", [3.15, 2.15, 1.56, 1.18, 0.94, 0.77]):
		p.gears.append(float(g))
	p.diff_ratio = float(d.get("diff_ratio", 3.90))
	p.transmission_defaults = d.get("transmission_defaults", {})
	p.limiter_defaults = d.get("limiter_defaults", {})
	p.layers = d.get("layers", {})
	p.events = d.get("events", {})
	p.raw_audition_clips = d.get("raw_audition_clips", [])
	return p
