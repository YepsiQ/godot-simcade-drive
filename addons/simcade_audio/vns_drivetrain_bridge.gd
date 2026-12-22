class_name VnsDrivetrainBridge
extends RefCounted

const ProfileScript = preload("res://addons/simcade_audio/engine_audio_profile.gd")

## Separates Physical RPM from Acoustic (Audio) RPM & Load!
## Solves the two primary VNS criticisms cleanly without altering SimcadeDrive physics:
##   1. Natural gear-shift audio transitions (clutch unload -> smooth S-curve RPM glide ->
##      torque recovery, plus crisp downshift rev-match blips) for Manual / Auto / Sport DCT.
##   2. Clean separated Soft / Hard Rev-Limiter & independent Exhaust/Intake Redline +
##      Overrun event emission (eliminating continuous annoying "pat pat" by default).

enum TransmissionMode { MANUAL, AUTOMATIC, SPORT_DCT }
enum LimiterMode { SOFT, HARD, OFF }

signal throttle_tip_in(throttle: float, rpm: float, load: float)
signal throttle_tip_out(rpm: float, load: float)
signal dct_shift_burble_requested(rpm: float, intensity: float)
signal exhaust_redline_pop_requested(volume: float)
signal intake_redline_pop_requested(volume: float)
signal overrun_pop_requested(volume: float)

# === Live Tunable Gear-Shift Parameters (Section 2) ===
var transmission_mode: TransmissionMode = TransmissionMode.SPORT_DCT
var shift_smooth_ms: float = 145.0        # 0 .. 400 ms
var rpm_follow_speed: float = 32.0        # 5 .. 60 /s (snappy non-shift agility)
var shift_load_cut: float = 0.72          # 0 .. 1 (torque/load cut depth during shift)
var shift_fx_intensity: float = 0.55      # 0 .. 1 (pitch osc + DCT burble intensity)

# === Live Tunable Rev-Limiter & Redline Parameters (Section 3) ===
var limiter_mode: LimiterMode = LimiterMode.SOFT
var exhaust_redline_enabled: bool = false # OFF by default — no annoying "pat pat"!
var intake_redline_enabled: bool = false  # OFF by default
var overrun_pop_enabled: bool = false     # Completely separate from rev-limiter
var limiter_pop_volume: float = 0.35      # 0 .. 1
var limiter_pop_rate_hz: float = 5.5      # 2 .. 14 Hz
var limiter_trigger_ratio: float = 0.985  # Near true redline only
var soft_cut_band_rpm: float = 220.0
var hard_cut_drop_rpm: float = 190.0
var hard_cut_interval_s: float = 0.065

# Original VNS reference redline behavior (used ONLY during A/B Original VNS comparison)
var orig_vns_redline_min_rpm: float = 8550.0
var orig_vns_redline_vol: float = 0.819
var orig_vns_redline_min_delay: float = 0.0128
var orig_vns_redline_max_delay: float = 0.123

# Engine bounds (configured from active EngineAudioProfile)
var idle_rpm: float = 1150.0
var redline_rpm: float = 8900.0
var rev_limit_rpm: float = 9000.0

# === Outputs fed to VnsEngineSynthesizer ===
var physical_rpm: float = 1150.0
var audio_rpm: float = 1150.0
var audio_load: float = 0.12
var raw_filter_load: float = 0.12
var shift_pitch_osc: float = 0.0
var is_shifting: bool = false
var shift_progress: float = 0.0
var is_in_limiter: bool = false

# Internal state
var _last_gear: int = 1
var _prev_throttle: float = 0.0
var _shift_timer: float = 0.0
var _shift_duration: float = 0.145
var _shift_start_rpm: float = 1150.0
var _shift_is_upshift: bool = true
var _downshift_blend_timer: float = 0.0
var _downshift_blip_load: float = 0.0
var _downshift_blip_peak: float = 0.0

# Driveline pitch oscillator (ported cleanly from VNS EnginePitchOscillator)
var _osc_intensity: float = 0.0
var _osc_phase: float = 0.0
var _osc_harm_phase: float = 0.0
var _osc_last_rpm: float = 1150.0

# Limiter & separate Overrun timers
var _hard_cut_timer: float = 0.0
var _hard_cut_offset_rpm: float = 0.0
var _redline_pop_timer: float = 0.0
var _overrun_arm_timer: float = 0.0
var _overrun_cooldown: float = 0.0
var _rng := RandomNumberGenerator.new()

func _init() -> void:
	_rng.seed = 20261216

func configure_from_profile(profile: ProfileScript) -> void:
	idle_rpm = profile.idle_rpm
	redline_rpm = profile.redline_rpm
	rev_limit_rpm = profile.rev_limit_rpm

	var td := profile.transmission_defaults
	var mode_str := String(td.get("mode", "sport_dct")).to_lower()
	if mode_str == "manual":
		transmission_mode = TransmissionMode.MANUAL
	elif mode_str == "automatic":
		transmission_mode = TransmissionMode.AUTOMATIC
	else:
		transmission_mode = TransmissionMode.SPORT_DCT
	shift_smooth_ms = float(td.get("shift_smooth_ms", 145.0))
	rpm_follow_speed = float(td.get("rpm_follow_speed", 32.0))
	shift_load_cut = float(td.get("shift_load_cut", 0.72))
	shift_fx_intensity = float(td.get("shift_fx_intensity", 0.55))

	var ld := profile.limiter_defaults
	var lmode := String(ld.get("mode", "soft")).to_lower()
	if lmode == "hard":
		limiter_mode = LimiterMode.HARD
	elif lmode == "off":
		limiter_mode = LimiterMode.OFF
	else:
		limiter_mode = LimiterMode.SOFT
	soft_cut_band_rpm = float(ld.get("soft_cut_band_rpm", 220.0))
	hard_cut_drop_rpm = float(ld.get("hard_cut_drop_rpm", 190.0))
	hard_cut_interval_s = float(ld.get("hard_cut_interval_s", 0.065))
	exhaust_redline_enabled = bool(ld.get("exhaust_redline_enabled", false))
	intake_redline_enabled = bool(ld.get("intake_redline_enabled", false))
	overrun_pop_enabled = bool(ld.get("overrun_pop_enabled", false))
	limiter_pop_volume = float(ld.get("pop_volume", 0.35))
	limiter_pop_rate_hz = float(ld.get("pop_rate_hz", 5.5))
	limiter_trigger_ratio = float(ld.get("trigger_rpm_ratio", 0.985))
	orig_vns_redline_min_rpm = float(ld.get("original_vns_redline_min_rpm", redline_rpm * 0.96))
	orig_vns_redline_vol = float(ld.get("original_vns_redline_volume", 0.819))
	orig_vns_redline_min_delay = float(ld.get("original_vns_redline_min_delay", 0.0128))
	orig_vns_redline_max_delay = float(ld.get("original_vns_redline_max_delay", 0.123))

	reset(idle_rpm, 1)

func apply_transmission_preset(mode: TransmissionMode) -> void:
	transmission_mode = mode
	match mode:
		TransmissionMode.MANUAL:
			shift_smooth_ms = 175.0
			rpm_follow_speed = 32.0
			shift_load_cut = 0.68
			shift_fx_intensity = 0.32
		TransmissionMode.AUTOMATIC:
			shift_smooth_ms = 195.0
			rpm_follow_speed = 28.0
			shift_load_cut = 0.52
			shift_fx_intensity = 0.25
		TransmissionMode.SPORT_DCT:
			shift_smooth_ms = 125.0
			rpm_follow_speed = 36.0
			shift_load_cut = 0.72
			shift_fx_intensity = 0.60

func reset(start_rpm: float, start_gear: int = 1) -> void:
	physical_rpm = start_rpm
	audio_rpm = start_rpm
	audio_load = 0.12
	raw_filter_load = 0.12
	shift_pitch_osc = 0.0
	_last_gear = start_gear
	_osc_last_rpm = start_rpm
	_osc_intensity = 0.0
	_shift_timer = 0.0
	_downshift_blend_timer = 0.0
	_downshift_blip_load = 0.0
	_downshift_blip_peak = 0.0
	is_shifting = false
	is_in_limiter = false
	_hard_cut_offset_rpm = 0.0
	_redline_pop_timer = 0.0
	_overrun_arm_timer = 0.0

func step(
	dt: float,
	p_physical_rpm: float,
	throttle: float,
	base_load: float,
	gear: int,
	original_vns_ab: bool,
	rev_limiter_bump_rpm: float = 0.0,
	manual_dyno_direct: bool = false,
	p_sync_rpm: float = -1.0
) -> void:
	dt = clampf(dt, 0.001, 0.05)
	physical_rpm = maxf(idle_rpm * 0.75, p_physical_rpm)
	var sync_rpm := maxf(idle_rpm * 0.75, p_sync_rpm) if p_sync_rpm > 0.0 else physical_rpm
	var eff_redline := redline_rpm + rev_limiter_bump_rpm
	var eff_rev_limit := rev_limit_rpm + rev_limiter_bump_rpm

	# 1. Detect gear change & throttle tip-in / tip-out events
	var gear_changed := (gear != _last_gear)
	var upshift := gear_changed and gear > _last_gear and _last_gear >= 1
	var downshift := gear_changed and gear < _last_gear and gear >= 1
	_last_gear = gear

	if _prev_throttle < 0.20 and throttle >= 0.78:
		throttle_tip_in.emit(throttle, audio_rpm, maxf(0.5, base_load))
	elif _prev_throttle > 0.78 and throttle <= 0.20:
		# Tip-out: in original VNS mode triggers Intake_Redline flutter; in 1A respects toggle
		if original_vns_ab or intake_redline_enabled:
			throttle_tip_out.emit(audio_rpm, base_load)
		# Arm separate overrun exhaust burble window on high-RPM lift-off (NOT tied to rev-limiter!)
		if not original_vns_ab and overrun_pop_enabled and audio_rpm > idle_rpm + (eff_redline - idle_rpm) * 0.42:
			_overrun_arm_timer = 1.15
			_overrun_cooldown = 0.12
	_prev_throttle = throttle

	# =========================================================================
	# PATH A: ORİJİNAL VNS A/B REFERANS MODU (No smooth shift bridge, original redline!)
	# =========================================================================
	if original_vns_ab:
		is_shifting = false
		shift_progress = 0.0
		_downshift_blend_timer = 0.0
		_downshift_blip_load = 0.0
		audio_rpm = physical_rpm
		audio_load = clampf(base_load, 0.0, 1.0)
		raw_filter_load = audio_load
		if upshift or downshift:
			_osc_intensity = 1.0
			dct_shift_burble_requested.emit(audio_rpm, 1.0)
		shift_pitch_osc = _step_pitch_oscillator(audio_rpm, audio_load, 1.0, dt)
		# Original VNS Exhaust_Redline rapid repeat above 8550 RPM
		is_in_limiter = audio_rpm >= orig_vns_redline_min_rpm
		_redline_pop_timer = maxf(0.0, _redline_pop_timer - dt)
		if is_in_limiter and _redline_pop_timer <= 0.0:
			exhaust_redline_pop_requested.emit(orig_vns_redline_vol)
			_redline_pop_timer = _rng.randf_range(orig_vns_redline_min_delay, orig_vns_redline_max_delay)
		return

	# =========================================================================
	# PATH B: MOTORAUDIO 1A.1 (VNS EVRİMİ) — Smooth Shift Bridge + Clean Limiter
	# =========================================================================
	if upshift and not manual_dyno_direct and shift_smooth_ms > 2.0:
		# Preserved approved Automatic / Sport DCT upshift; seamless rapid-shift chaining in Manual
		var was_shifting := is_shifting
		_shift_is_upshift = true
		_shift_start_rpm = audio_rpm
		var dur_scale := 0.82 if (was_shifting and transmission_mode == TransmissionMode.MANUAL) else 1.0
		_shift_duration = clampf(shift_smooth_ms * 0.001 * dur_scale, 0.075 if transmission_mode == TransmissionMode.MANUAL else 0.015, 0.42)
		_shift_timer = _shift_duration
		_downshift_blend_timer = 0.0
		_downshift_blip_load = 0.0
		is_shifting = true
		_osc_intensity = clampf(shift_fx_intensity * (0.55 if transmission_mode == TransmissionMode.MANUAL else 1.0), 0.0, 1.0)
		if shift_fx_intensity > 0.04 and not was_shifting:
			dct_shift_burble_requested.emit(audio_rpm, shift_fx_intensity)
	elif upshift:
		_downshift_blend_timer = 0.0
		_downshift_blip_load = 0.0
		_osc_intensity = clampf(shift_fx_intensity, 0.0, 1.0)
		if shift_fx_intensity > 0.04:
			dct_shift_burble_requested.emit(audio_rpm, shift_fx_intensity)
	elif downshift and not manual_dyno_direct:
		# Single-authoritative continuous downshift rev-match (supports rapid consecutive manual downshifts!)
		var was_shifting := is_shifting
		var target_rise := maxf(0.0, sync_rpm - audio_rpm)
		_shift_is_upshift = false
		_shift_start_rpm = audio_rpm
		var dur_scale := 0.80 if (was_shifting and transmission_mode == TransmissionMode.MANUAL) else 1.0
		var ds_dur := clampf((shift_smooth_ms * 0.001) * 0.72 * dur_scale, 0.085, 0.24)
		if shift_smooth_ms <= 2.0:
			ds_dur = 0.085
		_shift_duration = ds_dur
		_shift_timer = ds_dur
		_downshift_blend_timer = 0.14
		is_shifting = true
		# Scale rev-match blip peak cleanly above VNS load_crossover_point so ACC stays continuous
		var rise_factor := clampf(target_rise / 1600.0, 0.35, 1.0)
		var mode_blip := 0.64 if transmission_mode != TransmissionMode.AUTOMATIC else 0.50
		_downshift_blip_peak = clampf(mode_blip * rise_factor, 0.44, 0.70)
		# Do NOT blast pitch oscillator on downshift (eliminates 9.5 Hz sputter/warble)
		_osc_intensity *= 0.25

	# 2. Compute Acoustic RPM & Load with Shift Envelope
	var target_load := clampf(base_load, 0.0, 1.0)
	var in_downshift_active := false
	if is_shifting and _shift_timer > 0.0:
		_shift_timer = maxf(0.0, _shift_timer - dt)
		var u := 1.0 - (_shift_timer / maxf(0.001, _shift_duration))
		shift_progress = clampf(u, 0.0, 1.0)

		if _shift_is_upshift:
			if transmission_mode == TransmissionMode.MANUAL:
				# Single C1-continuous Hermite S-curve from exact current audio_rpm -> physical_rpm
				# (zero hold_end flare cliff, crisp sporty manual unload without harsh ACC/DEC bounce)
				var s_curve := u * u * (3.0 - 2.0 * u)
				var eased := lerpf(s_curve, u * u * u * (u * (u * 6.0 - 15.0) + 10.0), 0.35)
				audio_rpm = lerpf(_shift_start_rpm, physical_rpm, eased)
				var cut_env := sin(u * PI)
				var safe_cut := minf(clampf(shift_load_cut, 0.0, 0.72), 0.72)
				target_load = maxf(0.24, target_load * (1.0 - safe_cut * cut_env))
			else:
				# Preserved approved Automatic / Sport DCT upshift behavior (7fed852)
				var hold_end := 0.10 if transmission_mode == TransmissionMode.SPORT_DCT else 0.14
				if u < hold_end:
					audio_rpm = lerpf(audio_rpm, _shift_start_rpm, minf(1.0, dt * 30.0))
				else:
					var g_u := clampf((u - hold_end) / maxf(0.05, 1.0 - hold_end), 0.0, 1.0)
					var s_curve := g_u * g_u * (3.0 - 2.0 * g_u)
					if transmission_mode == TransmissionMode.SPORT_DCT:
						s_curve = lerpf(s_curve, 1.0 - pow(1.0 - g_u, 2.2), 0.45)
					audio_rpm = lerpf(_shift_start_rpm, physical_rpm, s_curve)

				# Load unload & clutch-bite recovery envelope
				var cut_env := 0.0
				if u < 0.55:
					cut_env = sin((u / 0.55) * PI * 0.5)
				else:
					cut_env = cos(((u - 0.55) / 0.45) * PI * 0.5)
				target_load *= (1.0 - clampf(shift_load_cut, 0.0, 0.98) * clampf(cut_env, 0.0, 1.0))
		else:
			# Downshift: ONE single C1-continuous Hermite S-curve straight to live synchronous RPM
			in_downshift_active = true
			var s_curve := u * u * (3.0 - 2.0 * u)
			var ds_target := minf(sync_rpm, eff_rev_limit * 0.985)
			audio_rpm = lerpf(_shift_start_rpm, ds_target, s_curve)
			# Crisp rev-match throttle blip: fast attack above crossover -> smooth plateau -> gentle release
			if u < 0.78:
				_downshift_blip_load = lerpf(_downshift_blip_load, _downshift_blip_peak, 1.0 - exp(-dt / 0.012))
			else:
				_downshift_blip_load = lerpf(_downshift_blip_load, 0.0, 1.0 - exp(-dt / 0.075))
			target_load = maxf(target_load, _downshift_blip_load)

		if _shift_timer <= 0.0:
			is_shifting = false
			shift_progress = 0.0
	else:
		# Smooth post-downshift handoff from sync_rpm -> physical_rpm (prevents any backward RPM dip)
		var track_rpm := physical_rpm
		if _downshift_blend_timer > 0.0:
			_downshift_blend_timer = maxf(0.0, _downshift_blend_timer - dt)
			var blend_u := 1.0 - (_downshift_blend_timer / 0.14)
			track_rpm = lerpf(sync_rpm, physical_rpm, blend_u)
		if _downshift_blip_load > 0.002:
			_downshift_blip_load = lerpf(_downshift_blip_load, 0.0, 1.0 - exp(-dt / 0.075))
			target_load = maxf(target_load, _downshift_blip_load)
		else:
			_downshift_blip_load = 0.0

		# Normal agile driving: crisp RPM tracking (zero sluggishness!)
		var follow_alpha := 1.0 - exp(-clampf(rpm_follow_speed, 5.0, 80.0) * dt)
		audio_rpm = lerpf(audio_rpm, track_rpm, follow_alpha)

	# 3. Clean Soft / Hard Rev-Limiter (separated from pop events!)
	is_in_limiter = false
	var lim_trigger_rpm := eff_rev_limit * clampf(limiter_trigger_ratio, 0.92, 1.0)
	_redline_pop_timer = maxf(0.0, _redline_pop_timer - dt)

	if limiter_mode == LimiterMode.SOFT and not manual_dyno_direct:
		# Smooth fuel-trim soft ceiling: holds cleanly near redline with gentle load taper, NO harsh bounce!
		if audio_rpm >= eff_rev_limit - soft_cut_band_rpm and throttle > 0.25:
			var over := clampf((audio_rpm - (eff_rev_limit - soft_cut_band_rpm)) / maxf(40.0, soft_cut_band_rpm), 0.0, 1.0)
			if audio_rpm >= lim_trigger_rpm:
				is_in_limiter = true
				# Subtle 25 RPM organic breathing on soft limiter ceiling
				audio_rpm = minf(audio_rpm, eff_rev_limit) - 18.0 * (0.5 + 0.5 * sin(_osc_phase * 2.5))
			target_load = lerpf(target_load, maxf(0.28, target_load * 0.55), over * 0.65)
	elif limiter_mode == LimiterMode.HARD and not manual_dyno_direct:
		if audio_rpm >= lim_trigger_rpm and throttle > 0.25:
			is_in_limiter = true
			_hard_cut_timer += dt
			if _hard_cut_timer >= hard_cut_interval_s:
				_hard_cut_timer = 0.0
				_hard_cut_offset_rpm = _rng.randf_range(hard_cut_drop_rpm * 0.75, hard_cut_drop_rpm * 1.15)
			else:
				_hard_cut_offset_rpm = lerpf(_hard_cut_offset_rpm, 0.0, minf(1.0, dt * 22.0))
			audio_rpm = minf(audio_rpm, eff_rev_limit) - _hard_cut_offset_rpm
			if _hard_cut_offset_rpm > hard_cut_drop_rpm * 0.45:
				target_load *= 0.18
		else:
			_hard_cut_timer = 0.0
			_hard_cut_offset_rpm = lerpf(_hard_cut_offset_rpm, 0.0, minf(1.0, dt * 20.0))
	else:
		is_in_limiter = (audio_rpm >= lim_trigger_rpm and throttle > 0.25)

	# Independent optional Redline sound events (strictly gated by user toggles & rate Hz!)
	if is_in_limiter and _redline_pop_timer <= 0.0:
		var interval := 1.0 / clampf(limiter_pop_rate_hz, 1.5, 16.0)
		var jitter := _rng.randf_range(0.82, 1.22)
		if exhaust_redline_enabled and limiter_pop_volume > 0.01:
			exhaust_redline_pop_requested.emit(limiter_pop_volume)
		if intake_redline_enabled and limiter_pop_volume > 0.01:
			intake_redline_pop_requested.emit(limiter_pop_volume * 0.75)
		_redline_pop_timer = interval * jitter

	# 4. Separate Overrun (Throttle Lift-Off Coasting) Burbles — NEVER triggers at redline!
	if _overrun_arm_timer > 0.0:
		_overrun_arm_timer -= dt
		_overrun_cooldown -= dt
		if throttle > 0.20 or audio_rpm < idle_rpm * 1.35 or not overrun_pop_enabled:
			_overrun_arm_timer = 0.0
		elif _overrun_cooldown <= 0.0:
			overrun_pop_requested.emit(clampf(limiter_pop_volume * 0.75, 0.1, 0.85))
			_overrun_cooldown = _rng.randf_range(0.14, 0.34)

	# 5. Final load & driveline oscillation
	audio_load = lerpf(audio_load, target_load, 1.0 - exp(-28.0 * dt))
	var in_downshift_envelope := in_downshift_active or _downshift_blip_load > 0.02 or _downshift_blend_timer > 0.0
	raw_filter_load = audio_load if in_downshift_envelope else target_load
	shift_pitch_osc = _step_pitch_oscillator(audio_rpm, audio_load, shift_fx_intensity, dt, in_downshift_envelope)

func _step_pitch_oscillator(cur_rpm: float, eng_load: float, scale: float, dt: float, suppress_trigger: bool = false) -> float:
	var rpm_delta := cur_rpm - _osc_last_rpm
	_osc_last_rpm = cur_rpm
	if scale <= 0.01:
		_osc_intensity = 0.0
		return 0.0
	if not suppress_trigger and absf(rpm_delta) > (180.0 if rpm_delta > 0.0 else 110.0):
		_osc_intensity = maxf(_osc_intensity, 0.55 * scale)
	if _osc_intensity > 0.0:
		_osc_intensity *= exp(-(12.0 if suppress_trigger else 5.8) * dt)
		if _osc_intensity < 0.001:
			_osc_intensity = 0.0
	var base_spd := 8.0 * (1.0 + cur_rpm / 1000.0)
	_osc_phase = fposmod(_osc_phase + base_spd * dt, TAU)
	_osc_harm_phase = fposmod(_osc_harm_phase + base_spd * 2.0 * dt, TAU)
	var combined := (sin(_osc_phase) + sin(_osc_harm_phase) * 0.3) / 1.3
	return combined * 0.095 * minf(1.0, _osc_intensity) * (1.0 + eng_load * 0.3) * scale
