extends Control
## Crisp English automotive telemetry HUD for the SimcadeDrive v2.0 demo.

const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const ChaseCamera = preload("res://addons/simcade_drive/camera/simcade_chase_camera.gd")
const Handling = preload("res://addons/simcade_drive/handling.gd")
const SuspensionTuning = preload("res://addons/simcade_drive/suspension_tuning.gd")
const Track = preload("track.gd")

const PANEL_BG := Color("0d141ce6")
const PANEL_BORDER := Color("2b3a4a")
const TEXT := Color("f4f7fa")
const MUTED := Color("9bb0c2")
const CONTACT := Color("4de8b0")
const ACCENT := Color("ff9f2e")
const DANGER := Color("ff4d57")
const INFO := Color("59b7ff")

const DRIFT_LABELS := ["GRIP", "DRIFT ENTRY", "DRIFT HOLD", "RECOVER"]
const FEEL_LABELS := ["Balanced", "Agile", "Smooth"]
const VIEW_LABELS := ["Chase Far", "Chase Near", "Hood", "Low Orbit"]

var car: Drive
var zone_index: int = 0
var impact_lane: int = 0
var feel_preset: int = 0
var view_mode: int = 0
var show_help: bool = true
var show_telemetry: bool = false
var active_surface_name: String = "Dry Asphalt"
var active_surface_grip: float = 1.0
var active_surface_color: Color = CONTACT
var hit: Drive.Guard.Impact
var hit_timer: float = 0.0
var hud_hidden: bool = false

var _panel := StyleBoxFlat.new()
var _pill := StyleBoxFlat.new()


func _ready() -> void:
	_panel.bg_color = PANEL_BG
	_panel.border_color = PANEL_BORDER
	_panel.set_border_width_all(1)
	_panel.set_corner_radius_all(10)
	_pill.bg_color = Color("162230f0")
	_pill.border_color = PANEL_BORDER
	_pill.set_border_width_all(1)
	_pill.set_corner_radius_all(7)


func show_impact(impact: Drive.Guard.Impact) -> void:
	hit = impact
	hit_timer = 4.5


func tick(delta: float) -> void:
	if hit_timer > 0.0:
		hit_timer = maxf(0.0, hit_timer - delta)
		if hit_timer == 0.0:
			hit = null


func _draw() -> void:
	if hud_hidden or car == null:
		return
	var data := car.telemetry
	var profile := car.profile
	var cfg := car.get_compiled_config()
	if data == null or profile == null or cfg == null:
		return

	_draw_top_strip(data, profile)
	_draw_cluster(data, profile, cfg)
	_draw_wheels_and_status(data)
	if show_telemetry:
		_draw_extended_telemetry(data, cfg)


func _draw_top_strip(data: Drive.Telemetry, profile: Drive.Profile) -> void:
	# Compact zone & vehicle header top-left
	var zone_title: String = Track.ZONE_NAMES[clampi(zone_index, 0, Track.ZONE_NAMES.size() - 1)]
	if zone_index == 4:
		zone_title = "CollisionGuard · %s" % Track.IMPACT_LANES[clampi(impact_lane, 0, Track.IMPACT_LANES.size() - 1)]
	var bw := 518.0
	draw_style_box(_panel, Rect2(20, 18, bw, 56 if not show_help else 108))
	_left(zone_title.to_upper(), 34, 41, 15, ACCENT, 330)
	var device_tag := "GAMEPAD" if car.controls.device_type == Drive.Controls.Device.GAMEPAD else "KEYBOARD"
	_right("%s  ·  %s" % [VIEW_LABELS[clampi(view_mode, 0, VIEW_LABELS.size() - 1)], device_tag], 20 + bw - 14, 41, 12, MUTED, 195)
	var mode_txt := "MANUAL" if car.manual_transmission else "AUTO"
	var contact_txt := "5-RAY PATCH" if car.get_suspension().tuning.contact_mode == SuspensionTuning.ContactMode.PATCH else "SPHERE CAST"
	_left("%s  ·  Feel: %s  ·  %s  ·  %s" % [profile.display_name, FEEL_LABELS[feel_preset], mode_txt, contact_txt], 34, 62, 12, TEXT, bw - 28)
	if show_help:
		draw_line(Vector2(32, 72), Vector2(20 + bw - 14, 72), PANEL_BORDER)
		_left("WASD / Stick: Drive  ·  Shift/Space: Handbrake  ·  1-3: FWD/RWD/AWD  ·  4-8: Zones", 34, 91, 11, MUTED, bw - 28)
		_left("U/I/O: Feel  ·  M+Q/E: Manual  ·  V: Probe  ·  C: Camera  ·  T: Telemetry  ·  R: Reset  ·  H: Help", 34, 110, 11, MUTED, bw - 28)


func _draw_cluster(data: Drive.Telemetry, profile: Drive.Profile, cfg: Drive.Config) -> void:
	var x0 := 22.0
	var y0 := size.y - 166.0
	draw_style_box(_panel, Rect2(x0, y0, 326, 146))

	# Vehicle drive badge & RPM readout
	var drive_str: String = Drive.Profile.DriveType.keys()[profile.drive_type]
	_left("%s  %d HP" % [drive_str, roundi(profile.power_hp)], x0 + 16, y0 + 24, 15, ACCENT, 145)
	_right("%d RPM" % roundi(data.rpm), x0 + 310, y0 + 24, 14, TEXT, 110)

	# RPM Bar
	var rpm_frac := clampf((data.rpm - 800.0) / maxf(1000.0, cfg.redline - 800.0), 0.0, 1.0)
	draw_rect(Rect2(x0 + 16, y0 + 33, 294, 8), Color("222e3a"))
	var rpm_col := DANGER if rpm_frac > 0.88 else (ACCENT if rpm_frac > 0.72 else CONTACT)
	draw_rect(Rect2(x0 + 16, y0 + 33, 294.0 * rpm_frac, 8), rpm_col)

	# Gear box + Speed readout
	var gear_bg := DANGER if data.braking else (INFO if data.gear < 0 else ACCENT)
	draw_rect(Rect2(x0 + 16, y0 + 52, 42, 50), gear_bg)
	var gear_txt := "R" if data.gear < 0 else str(data.gear)
	_center(gear_txt, x0 + 37, y0 + 88, 28, Color("0d141c"), 42)
	_center(str(roundi(data.speed_kmh)), x0 + 114, y0 + 86, 44, TEXT, 102)
	_center("km/h", x0 + 114, y0 + 104, 12, MUTED, 80)

	# Pedal & steer bars
	var bx := x0 + 174
	_mini_bar(bx, y0 + 54, 134, "THR", car.controls.throttle, CONTACT)
	_mini_bar(bx, y0 + 70, 134, "BRK", car.controls.brake, DANGER)
	_mini_bar(bx, y0 + 86, 134, "HBR", data.lock_amount, ACCENT)
	# Center-zero steering bar
	_left("STR", bx, y0 + 108, 10, MUTED, 30)
	draw_rect(Rect2(bx + 32, y0 + 100, 102, 7), Color("222e3a"))
	var st_norm := clampf(car.controls.steer, -1.0, 1.0)
	var mid := bx + 32 + 51.0
	if st_norm >= 0.0:
		draw_rect(Rect2(mid, y0 + 100, 51.0 * st_norm, 7), INFO)
	else:
		draw_rect(Rect2(mid + 51.0 * st_norm, y0 + 100, -51.0 * st_norm, 7), INFO)

	# Bottom surface & drift status line
	draw_line(Vector2(x0 + 16, y0 + 116), Vector2(x0 + 310, y0 + 116), PANEL_BORDER)
	var surf_txt := "%s (%.2fx)" % [active_surface_name, active_surface_grip]
	_left(surf_txt, x0 + 16, y0 + 136, 12, active_surface_color, 170)
	var drift_txt := "%s  %.1f°" % [DRIFT_LABELS[data.drift_state], absf(rad_to_deg(data.rear_slip))]
	var drift_col := ACCENT if data.drift_state != Drive.Telemetry.Drift.GRIP or data.body_slip_deg > 10.0 else MUTED
	_right(drift_txt, x0 + 310, y0 + 136, 12, drift_col, 140)


func _draw_wheels_and_status(data: Drive.Telemetry) -> void:
	var w := 248.0
	var h := 146.0
	var x0 := size.x - w - 22.0
	var y0 := size.y - h - 22.0
	draw_style_box(_panel, Rect2(x0, y0, w, h))
	_left("SUSPENSION & SLIP", x0 + 14, y0 + 23, 12, MUTED, 150)
	var perf_txt := "%d Hz" % Engine.physics_ticks_per_second
	if not OS.has_feature("movie") and Engine.get_frames_per_second() >= 25:
		perf_txt = "%d FPS" % Engine.get_frames_per_second()
	_right(perf_txt, x0 + w - 14, y0 + 23, 12, CONTACT, 70)

	var max_travel := maxf(0.10, car.get_suspension_max_travel())
	var labels := ["FL", "FR", "RL", "RR"]
	for i: int in 4:
		var wh := data.wheels[i]
		var col_i := i % 2
		var row_i := i / 2
		var wx := x0 + 18.0 + col_i * 112.0
		var wy := y0 + 36.0 + row_i * 44.0
		_left(labels[i], wx, wy + 13, 12, TEXT, 28)
		var bar_rect := Rect2(wx + 28, wy + 2, 70, 12)
		draw_rect(bar_rect, Color("202b36"))
		if wh.grounded:
			var frac := clampf(wh.compression_m / max_travel, 0.0, 1.0)
			var slip := maxf(rad_to_deg(absf(wh.slip_angle)) / 18.0, absf(wh.slip_ratio) * 2.2)
			var col := DANGER if frac > 0.85 else (ACCENT if slip > 0.70 else CONTACT)
			draw_rect(Rect2(bar_rect.position, Vector2(bar_rect.size.x * frac, bar_rect.size.y)), col)
		else:
			_center("AIR", wx + 63, wy + 12, 10, MUTED, 60)
		_left("%.0fmm  %.1fkN" % [wh.compression_m * 1000.0, wh.load_n * 0.001], wx + 28, wy + 29, 10, MUTED, 84)

	# Impact toast banner above the wheel card when CollisionGuard triggers
	if hit != null:
		var zone_names := ["SCRAPE", "OBLIQUE", "FRONTAL", "VEHICLE"]
		var toast := "%s %.0f°  ·  %.0f -> %.0f km/h" % [
			zone_names[hit.zone],
			hit.angle_deg,
			hit.speed_before * 3.6,
			hit.speed_after * 3.6,
		]
		if data.recovery_left > 0.0:
			toast += "  ·  REC +%.1fs" % data.recovery_left
		draw_style_box(_pill, Rect2(x0 - 120, y0 - 44, w + 120, 34))
		_center(toast, x0 - 120 + (w + 120) * 0.5, y0 - 22, 13, DANGER if hit.hard else ACCENT, w + 110)


func _draw_extended_telemetry(data: Drive.Telemetry, cfg: Drive.Config) -> void:
	var w := 342.0
	var h := 214.0
	var x0 := size.x - w - 22.0
	var y0 := 18.0
	draw_style_box(_panel, Rect2(x0, y0, w, h))
	_left("EXTENDED TELEMETRY (T)", x0 + 14, y0 + 23, 13, INFO, 220)
	_right("120 Hz JOLT", x0 + w - 14, y0 + 23, 11, MUTED, 90)
	draw_line(Vector2(x0 + 14, y0 + 32), Vector2(x0 + w - 14, y0 + 32), PANEL_BORDER)

	var y := y0 + 50.0
	_left("Speed: %.1f km/h (Fwd %.1f  Lat %.1f m/s)" % [data.speed_kmh, data.forward_mps, data.side_mps], x0 + 14, y, 12, TEXT, w - 28)
	y += 18.0
	_left("RPM: %d / %d  Sync: %d  Load: %.0f%%" % [roundi(data.rpm), roundi(cfg.redline), roundi(data.sync_rpm), data.engine_load * 100.0], x0 + 14, y, 12, TEXT, w - 28)
	y += 18.0
	_left("Steer: %.1f°  Body Slip: %.1f°  Hold: %s" % [rad_to_deg(data.steering), data.body_slip_deg, "ON" if data.hold_active else "OFF"], x0 + 14, y, 12, TEXT, w - 28)
	y += 22.0
	_left("WH   COMP     LOAD    SLIP_A   SLIP_R   GRIP", x0 + 14, y, 11, MUTED, w - 28)
	y += 16.0
	var tags := ["FL", "FR", "RL", "RR"]
	for i: int in 4:
		var wh := data.wheels[i]
		var line := "%s  %4.0fmm  %5.2fkN  %5.1f°   %5.2f    %.2f" % [
			tags[i],
			wh.compression_m * 1000.0,
			wh.load_n * 0.001,
			rad_to_deg(wh.slip_angle),
			wh.slip_ratio,
			wh.grip_scale,
		]
		_left(line, x0 + 14, y, 11, CONTACT if wh.grounded else MUTED, w - 28)
		y += 16.0


func _mini_bar(x: float, y: float, w: float, label: String, val: float, col: Color) -> void:
	_left(label, x, y + 8, 10, MUTED, 30)
	draw_rect(Rect2(x + 32, y, w - 32, 7), Color("222e3a"))
	draw_rect(Rect2(x + 32, y, (w - 32) * clampf(val, 0.0, 1.0), 7), col)


func _center(value: String, x: float, y: float, px: int, tint: Color, width: float) -> void:
	draw_string(ThemeDB.fallback_font, Vector2(x - width * 0.5, y), value, HORIZONTAL_ALIGNMENT_CENTER, width, px, tint)


func _left(value: String, x: float, y: float, px: int, tint: Color, width: float) -> void:
	draw_string(ThemeDB.fallback_font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, width, px, tint)


func _right(value: String, x: float, y: float, px: int, tint: Color, width: float) -> void:
	draw_string(ThemeDB.fallback_font, Vector2(x - width, y), value, HORIZONTAL_ALIGNMENT_RIGHT, width, px, tint)
