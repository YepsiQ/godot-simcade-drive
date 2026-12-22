class_name FrameworkFleet
extends RefCounted
## Representative CarFab vehicle catalog for the SimcadeDrive Complete Vehicle Framework demo.
##
## Every vehicle model, body-kit GLB, damage profile, and MIT MotorAudio engine bank
## is 100% original or verified MIT/CC0 and bundled inside this repository.

const Profile = preload("res://addons/simcade_drive/vehicle_profile.gd")
const SuspensionTuning = preload("res://addons/simcade_drive/suspension_tuning.gd")
const HandlingTuning = preload("res://addons/simcade_drive/handling.gd")
const DriftTuning = preload("res://addons/simcade_drive/drift_tuning.gd")
const PowertrainTuning = preload("res://addons/simcade_drive/motor_tuning.gd")
const Overrides = preload("res://addons/simcade_drive/advanced_overrides.gd")

const AUDIO_PROFILES := [
	{
		"id": "kurogane_20t_i4_mit",
		"label": "Kurogane 2.0T I4",
		"path": "res://addons/simcade_audio/profiles/kurogane_20t_i4_mit.json",
	},
	{
		"id": "ironclad_62_v8_mit",
		"label": "Ironclad 6.2L V8",
		"path": "res://addons/simcade_audio/profiles/ironclad_62_v8_mit.json",
	},
	{
		"id": "valkyrie_48_v10_mit",
		"label": "Valkyrie 4.8L V10",
		"path": "res://addons/simcade_audio/profiles/valkyrie_48_v10_mit.json",
	},
]

const VEHICLES := [
	{
		"id": "cf05",
		"code": "CF_05",
		"label": "CF-05 Street Sedan",
		"tier": "FWD · Compact",
		"layout": "FWD",
		"character": "Light front-wheel-drive 4-door sedan with predictable lift-off rotation and full 6-slot street body kit.",
		"has_kit": true,
		"default_kit": true,
		"default_paint": 2, # Midnight Sapphire
		"audio_index": 0,   # Kurogane 2.0T I4 MIT
		"kg": 1015.0,
		"front": 0.61,
		"cg": 0.48,
		"inertia": Vector3(1530.0, 1650.0, 410.0),
		"base": 2.54,
		"track": Vector2(1.506, 1.500),
		"radius": Vector2(0.308, 0.308),
		"size": Vector3(1.736, 1.410, 4.350),
		"hp": 103.0,
		"rpm": 6500.0,
		"vmax": 174.0,
		"ratios": [3.54, 2.12, 1.55, 1.23, 1.01],
		"final": 4.10,
		"grip": 1.20,
		"lock": 40.0,
		"brake": 0.87,
		"bias": 0.66,
		"down": 2.0,
		"front_split": 1.0,
		"drag_k": 0.62885,
		"springs": [1.66, 1.76, 0.225, 0.42, 0.155, 0.71, 0.30, 0.27, 0.24],
		"feel": {
			"rise": 1.0, "unwind": 1.0, "front_grip": -0.02, "rear_grip": -0.02,
			"peak_deg": 0.25, "hand_force": 0.04, "power_share": -0.12,
			"differential": -0.20, "shift_time": 0.055, "midrange": 0.05, "rolling": -0.05,
		},
		"effect_end": Vector3(155.0, 150.0, 175.0),
	},
	{
		"id": "cf08",
		"code": "CF_08",
		"label": "CF-08 Turbo Fastback",
		"tier": "RWD · Drift",
		"layout": "RWD",
		"character": "Balanced rear-wheel-drive turbo coupe tuned for smooth drift transitions and full 6-slot aero kit.",
		"has_kit": true,
		"default_kit": true,
		"default_paint": 3, # Sunset Copper
		"audio_index": 0,   # Kurogane 2.0T I4 MIT
		"kg": 1255.0,
		"front": 0.535,
		"cg": 0.41,
		"inertia": Vector3(1749.0, 2010.0, 490.0),
		"base": 2.52,
		"track": Vector2(1.504, 1.514),
		"radius": Vector2(0.315, 0.315),
		"size": Vector3(1.75512, 1.29797, 4.53762),
		"hp": 212.0,
		"rpm": 7350.0,
		"vmax": 229.0,
		"ratios": [3.50, 2.20, 1.52, 1.19, 0.985, 0.815],
		"final": 4.322,
		"grip": 1.245,
		"lock": 41.0,
		"brake": 0.92,
		"bias": 0.60,
		"down": 13.0,
		"front_split": 0.0,
		"drag_k": 0.57763,
		"springs": [1.80, 1.86, 0.210, 0.43, 0.155, 0.735, 0.31, 0.285, 0.31],
		"feel": {
			"rise": 0.5, "unwind": 0.0, "speed_gain": -0.04, "front_grip": 0.005,
			"rear_grip": -0.045, "peak_deg": 0.15, "slide": 0.01, "falloff_deg": 2.0,
			"hand_force": -0.055, "power_share": 0.08, "slide_grip": -0.01,
			"rack_gain": 0.10, "differential": 0.17, "shift_time": 0.015,
			"midrange": 0.09, "response": 0.007, "engine_brake": 0.015,
			"rolling": 0.04, "air_drag": -0.025,
		},
		"effect_end": Vector3(205.0, 215.0, 230.0),
	},
	{
		"id": "cf_j01",
		"code": "CF_J01",
		"label": "CF-J01 V3 Sport Coupe",
		"tier": "RWD · Reference",
		"layout": "RWD",
		"character": "Reference 50/50 RWD sport coupe showcasing Automotive Materials clearcoat and 6.2L V8 torque.",
		"has_kit": false,
		"default_kit": false,
		"default_paint": 0, # Emerald Metallic
		"audio_index": 1,   # Ironclad 6.2L V8 MIT
		"kg": 1090.0,
		"front": 0.50,
		"cg": 0.32,
		"inertia": Vector3.ZERO,
		"base": 2.60,
		"track": Vector2(1.546, 1.570),
		"radius": Vector2(0.336, 0.336),
		"size": Vector3(1.820, 1.312, 4.400),
		"hp": 312.0,
		"rpm": 7400.0,
		"vmax": 262.0,
		"ratios": [3.54, 2.29, 1.69, 1.34, 1.10, 0.91],
		"final": 3.69,
		"grip": 1.3056,
		"lock": 42.0,
		"brake": 1.00,
		"bias": 0.50,
		"down": 12.0,
		"front_split": 0.0,
		"drag_k": 0.57376,
		"springs": [1.80, 1.95, 0.210, 0.44, 0.16, 0.76, 0.32, 0.32, 0.25],
		"feel": {},
		"effect_end": Vector3(235.0, 240.0, 255.0),
	},
	{
		"id": "cf14",
		"code": "CF_14",
		"label": "CF-14 Grand Tourer",
		"tier": "AWD · V10 GT",
		"layout": "AWD",
		"character": "698 HP all-wheel-drive V10 grand tourer with 34/66 torque split, 339 km/h pace, and 6-slot GT aero kit.",
		"has_kit": true,
		"default_kit": true,
		"default_paint": 1, # Crimson Pearl
		"audio_index": 2,   # Valkyrie 4.8L V10 MIT
		"kg": 1740.0,
		"front": 0.535,
		"cg": 0.395,
		"inertia": Vector3(2784.0, 3200.0, 819.0),
		"base": 2.86,
		"track": Vector2(1.646, 1.684),
		"radius": Vector2(0.35025, 0.35025),
		"size": Vector3(1.98985, 1.33441, 4.7515),
		"hp": 698.0,
		"rpm": 6250.0,
		"vmax": 339.0,
		"ratios": [3.65, 2.51, 1.86, 1.50, 1.23, 1.02, 0.84],
		"final": 2.678,
		"grip": 1.445,
		"lock": 35.0,
		"brake": 1.08,
		"bias": 0.585,
		"down": 148.0,
		"front_split": 0.34,
		"drag_k": 0.55462,
		"springs": [2.055, 2.145, 0.185, 0.49, 0.19, 0.815, 0.35, 0.40, 0.34],
		"feel": {
			"rise": 0.0, "unwind": 1.0, "speed_gain": 0.15, "front_grip": 0.025,
			"rear_grip": 0.055, "peak_deg": -0.19, "slide": -0.025, "falloff_deg": -2.0,
			"hand_force": -0.045, "power_share": -0.11, "slide_grip": 0.025,
			"rack_gain": -0.015, "differential": 0.18, "shift_time": -0.055,
			"midrange": 0.23, "response": -0.006, "engine_brake": 0.035,
			"rolling": 0.115, "air_drag": 0.01,
		},
		"effect_end": Vector3(300.0, 320.0, 340.0),
	},
]


static func find_index(id_or_code: String) -> int:
	var needle := id_or_code.to_lower()
	for i: int in VEHICLES.size():
		if String(VEHICLES[i].id).to_lower() == needle or String(VEHICLES[i].code).to_lower() == needle:
			return i
	return 0


static func build_profile(spec: Dictionary, feel_preset: HandlingTuning.FeelPreset = HandlingTuning.FeelPreset.BALANCED) -> Profile:
	var p := Profile.new()
	p.display_name = String(spec.label)
	p.drive_type = Profile.DriveType[String(spec.layout)]
	p.front_split = float(spec.front_split)
	p.downforce_kg_at_200 = float(spec.down)
	p.mass_kg = float(spec.kg)
	p.power_hp = float(spec.hp)
	p.top_speed_kmh = float(spec.vmax)
	p.grip = float(spec.grip)
	p.responsiveness = inverse_lerp(6500.0, 7900.0, 7400.0)
	p.balance = 0.84
	p.stability = 0.68
	p.drift_ability = 0.62

	p.wheelbase_m = float(spec.base)
	p.front_track_m = float(spec.track.x)
	p.rear_track_m = float(spec.track.y)
	p.front_wheel_radius_m = float(spec.radius.x)
	p.rear_wheel_radius_m = float(spec.radius.y)
	p.front_weight_distribution = float(spec.front)
	p.cg_height_m = float(spec.cg)
	p.hull_size_m = spec.size
	p.custom_inertia = spec.inertia

	p.redline_rpm = float(spec.rpm)
	p.gear_ratios = PackedFloat32Array(spec.ratios)
	p.final_drive = float(spec.final)
	p.max_steer_lock_deg = float(spec.lock)
	p.brake_strength = float(spec.brake)
	p.brake_bias_front = float(spec.bias)
	p.drag_coefficient = float(spec.drag_k)

	var susp := SuspensionTuning.new()
	var s: Array = spec.springs
	susp.front_frequency_hz = float(s[0])
	susp.rear_frequency_hz = float(s[1])
	susp.travel_m = float(s[2])
	susp.bump_low_ratio = float(s[3])
	susp.bump_high_ratio = float(s[4])
	susp.rebound_low_ratio = float(s[5])
	susp.rebound_high_ratio = float(s[6])
	susp.front_anti_roll = float(s[7])
	susp.rear_anti_roll = float(s[8])
	p.suspension = susp

	p.handling = HandlingTuning.new()
	p.drift = DriftTuning.new()
	p.powertrain = PowertrainTuning.new()
	HandlingTuning.apply_preset(feel_preset, p.handling, p.drift, p.powertrain)
	p.handling.enabled = true
	p.drift.enabled = true
	p.powertrain.enabled = true
	_apply_feel_offsets(p.handling, p.drift, p.powertrain, spec.feel)

	p.advanced = Overrides.new()
	p.advanced.lateral_scale = 1.38
	p.advanced.peak_slip_deg = 7.0
	p.advanced.slide_ratio = 0.88
	p.advanced.falloff_width_deg = 17.0
	p.advanced.torque_bias_ratio = 2.76
	p.advanced.drift_assist = 0.24
	return p


static func _apply_feel_offsets(h: HandlingTuning, d: DriftTuning, m: PowertrainTuning, feel: Dictionary) -> void:
	if feel.is_empty():
		return
	var keys_h := ["rise", "unwind", "speed_gain", "front_grip", "rear_grip", "peak_deg", "slide", "falloff_deg"]
	var keys_d := ["hand_force", "power_share", "slide_grip", "recovery", "rack_gain", "transition"]
	var keys_m := ["power", "midrange", "response", "engine_brake", "rolling", "air_drag", "shift_time", "differential", "gear_hold", "scrub_relief"]
	for k: String in feel.keys():
		var delta := float(feel[k])
		if k in keys_h:
			h.set(k, float(h.get(k)) + delta)
		elif k in keys_d:
			d.set(k, float(d.get(k)) + delta)
		elif k in keys_m:
			m.set(k, float(m.get(k)) + delta)
