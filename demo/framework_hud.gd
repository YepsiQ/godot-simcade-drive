class_name FrameworkHUD
extends CanvasLayer
## Clean, modern English studio HUD for the SimcadeDrive Complete Vehicle Framework demo.

signal vehicle_requested(delta: int)
signal zone_requested(zone_idx: int)
signal kit_toggled()
signal paint_cycled()
signal rain_toggled()
signal audio_bank_cycled()
signal exhaust_toggled()
signal transmission_toggled()
signal soil_cycled()
signal wash_requested()
signal repair_requested()
signal save_damage_requested()
signal load_damage_requested()
signal reset_yard_requested()
signal lighting_cycled()
signal headlights_toggled()
signal camera_cycled()
signal feel_cycled()

const Car = preload("res://addons/simcade_destruction/car.gd")
const BG := Color(0.06, 0.08, 0.11, 0.84)
const BORDER := Color(0.24, 0.30, 0.38, 0.72)
const ACCENT := Color("38bdf8")
const AMBER := Color("f59e0b")
const GREEN := Color("22c55e")
const RED := Color("ef4444")
const TEXT_DIM := Color("94a3b8")

var studio_panel: PanelContainer
var telemetry_panel: PanelContainer
var top_bar: PanelContainer
var toast_label: Label

var _car_title: Label
var _zone_label: Label
var _module_pills: Label
var _speed_label: Label
var _gear_label: Label
var _rpm_bar: ProgressBar
var _rpm_text: Label
var _drift_label: Label
var _wheel_label: Label
var _mech_label: Label
var _dirt_label: Label

var _btn_kit: Button
var _btn_paint: Button
var _btn_rain: Button
var _btn_audio: Button
var _btn_exhaust: Button
var _btn_trans: Button
var _btn_soil: Button
var _btn_light: Button
var _btn_feel: Button


func _ready() -> void:
	layer = 5
	_build_top_bar()
	_build_studio_panel()
	_build_telemetry_panel()
	_build_toast()


func set_cinema_mode(cinema: bool) -> void:
	studio_panel.visible = not cinema
	top_bar.visible = not cinema


func toggle_studio_panel() -> void:
	studio_panel.visible = not studio_panel.visible


func toggle_all_hud() -> void:
	var next := not telemetry_panel.visible
	telemetry_panel.visible = next
	top_bar.visible = next
	studio_panel.visible = next


func refresh(world, vehicle, feel_name: String) -> void:
	if not is_instance_valid(vehicle):
		return
	var t = vehicle.body.telemetry
	var health: Dictionary = vehicle.get_motor_audio_telemetry()
	var preset: Dictionary = vehicle.materials.get_active_preset()
	var zone_name := String(world.ZONES[world.active_zone].name)
	var hide_fps := OS.has_feature("movie") or "--capture-shots" in OS.get_cmdline_user_args() or "--capture-showcase" in OS.get_cmdline_user_args()
	var fps_str := "120 Hz Physics" if hide_fps else "%d FPS · 120 Hz" % Engine.get_frames_per_second()

	_car_title.text = "%s  ·  %s  ·  %.0f HP" % [vehicle.spec.label, vehicle.spec.layout, float(vehicle.spec.hp)]
	_zone_label.text = "Zone %d: %s   |   %s" % [world.active_zone + 1, zone_name, fps_str]

	var eng_pct := roundi(float(health.get("EngineHealth", 1.0)) * 100.0)
	var dents: int = vehicle.damage.field.stamps
	var coat_str := "ON" if world.mud_coat_enabled else "OFF"
	_module_pills.text = (
		"Drive: %s  •  Destruction: %d dents / %d%% HP  •  DirtLab: %s (Coat %s)  •  Audio: %s (%s)  •  Mod: %s  •  Paint: %s" % [
			feel_name,
			dents,
			eng_pct,
			world.SOIL_NAMES[world.soil_mode],
			coat_str,
			vehicle.get_active_audio_label(),
			"Sport" if vehicle.sport_exhaust else "Stock",
			vehicle.get_kit_status_label(),
			preset.name,
		]
	)

	_speed_label.text = "%03d" % roundi(t.speed_kmh)
	var gear_str := "R" if t.gear < 0 else ("N" if t.gear == 0 else str(t.gear))
	_gear_label.text = "%s  (%s)" % [gear_str, "MAN" if vehicle.body.manual_transmission else "AUTO"]
	var redline := float(vehicle.spec.rpm)
	_rpm_bar.max_value = redline
	_rpm_bar.value = clampf(t.rpm, 0.0, redline)
	var audio_rpm: float = float(vehicle.audio.bridge.audio_rpm) if is_instance_valid(vehicle.audio) else float(t.rpm)
	_rpm_text.text = "%4d RPM   (VNS Audio %4d)" % [roundi(t.rpm), roundi(audio_rpm)]

	var drift_names := ["GRIP", "DRIFT ENTRY", "DRIFT HOLD", "RECOVER"]
	var d_idx := clampi(int(t.drift_state), 0, 3)
	_drift_label.text = "%s   |   Slip %.1f°   |   %s" % [
		drift_names[d_idx],
		absf(t.body_slip_deg),
		vehicle.camera_mode_label() if vehicle.has_method("camera_mode_label") else "Chase",
	]
	_drift_label.add_theme_color_override("font_color", AMBER if d_idx in [1, 2] else ACCENT)

	var max_sink := 0.0
	var avg_grip := 0.0
	var grounded := 0
	for i: int in 4:
		if world.dirt.terrain:
			max_sink = maxf(max_sink, world.dirt.terrain.sink[i])
		if t.wheels[i].grounded:
			grounded += 1
			avg_grip += t.wheels[i].grip_scale
	if grounded > 0:
		avg_grip /= float(grounded)
	_wheel_label.text = "Wheels %d/4  |  Grip %.2f  |  Soil Sink %.1f cm" % [grounded, avg_grip, max_sink * 100.0]

	var cool_pct := roundi(float(health.get("CoolingHealth", 1.0)) * 100.0)
	var gear_pct := roundi(float(health.get("TransmissionHealth", 1.0)) * 100.0)
	var temp_c := float(health.get("EngineTemperature", 87.0))
	var stalled := bool(health.get("EngineStalled", false))
	_mech_label.text = "Mech: Eng %d%%  Cool %d%%  Gear %d%%  %.0f°C%s" % [
		eng_pct, cool_pct, gear_pct, temp_c, "  [STALLED]" if stalled else "",
	]
	_mech_label.add_theme_color_override("font_color", RED if eng_pct < 45 or stalled else (AMBER if eng_pct < 85 else GREEN))

	var detached_count := 0
	for p in [vehicle.damage.bumper, vehicle.damage.hood] + vehicle.damage.kit.parts:
		if p.state == Car.Part.State.DETACHED:
			detached_count += 1
	_dirt_label.text = "Body: %d impacts · %d detached  |  Spray: %s" % [
		vehicle.damage.contact_events,
		detached_count,
		world.fx.state,
	]

	# Keep interactive studio buttons synchronized
	_btn_kit.text = "[K] Body Kit: %s" % vehicle.get_kit_status_label()
	_btn_kit.disabled = not bool(vehicle.spec.has_kit)
	_btn_paint.text = "[P] Paint: %s" % preset.name
	_btn_rain.text = "[U] Rain Film: %s" % ("ON" if vehicle.materials.rain_enabled else "OFF")
	_btn_audio.text = "[N] Engine Audio: %s" % vehicle.get_active_audio_label()
	_btn_exhaust.text = "[O] Exhaust: %s" % ("Sport" if vehicle.sport_exhaust else "Stock")
	_btn_trans.text = "[M] Gearbox: %s" % ("Manual (E/Q)" if vehicle.body.manual_transmission else "Automatic")
	_btn_soil.text = "[J] Soil: %s" % world.SOIL_NAMES[world.soil_mode]
	_btn_light.text = "[G] Sky: %s" % world.LIGHTING_PRESETS[world.lighting_index].name
	_btn_feel.text = "[Tab] Feel: %s" % feel_name

	var suppress_toast := "--capture-shots" in OS.get_cmdline_user_args() or "--capture-showcase" in OS.get_cmdline_user_args()
	toast_label.visible = (not suppress_toast) and (not world.status_toast.is_empty())
	toast_label.text = world.status_toast


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.border_color = BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _build_top_bar() -> void:
	top_bar = PanelContainer.new()
	top_bar.add_theme_stylebox_override("panel", _panel_style())
	top_bar.position = Vector2(16, 14)
	top_bar.custom_minimum_size = Vector2(960, 0)
	add_child(top_bar)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	top_bar.add_child(vb)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 18)
	vb.add_child(top_row)

	_car_title = _lbl("SimcadeDrive Complete Vehicle Framework", 17, Color.WHITE)
	top_row.add_child(_car_title)

	_zone_label = _lbl("Zone 1", 13, ACCENT)
	top_row.add_child(_zone_label)

	_module_pills = _lbl("", 12, TEXT_DIM)
	vb.add_child(_module_pills)


func _build_studio_panel() -> void:
	studio_panel = PanelContainer.new()
	studio_panel.add_theme_stylebox_override("panel", _panel_style())
	studio_panel.position = Vector2(16, 86)
	studio_panel.custom_minimum_size = Vector2(284, 0)
	add_child(studio_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	studio_panel.add_child(vb)

	vb.add_child(_lbl("FRAMEWORK STUDIO   [F1 Hide]", 13, ACCENT))

	var car_row := HBoxContainer.new()
	car_row.add_theme_constant_override("separation", 6)
	vb.add_child(car_row)
	car_row.add_child(_btn("[Z] Prev Car", func(): vehicle_requested.emit(-1)))
	car_row.add_child(_btn("[X] Next Car", func(): vehicle_requested.emit(1)))

	vb.add_child(_lbl("PROVING GROUND ZONES [1-7]", 11, TEXT_DIM))
	var z_grid := GridContainer.new()
	z_grid.columns = 2
	z_grid.add_theme_constant_override("h_separation", 5)
	z_grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(z_grid)
	var zone_short := ["1 Handling", "2 Dirt / Mud", "3 Drift Pad", "4 Straight", "5 Parked Crash", "6 Head-On", "7 Break Props"]
	for i: int in zone_short.size():
		z_grid.add_child(_btn(zone_short[i], func(): zone_requested.emit(i)))

	vb.add_child(_lbl("MODULES", 11, TEXT_DIM))
	_btn_kit = _btn("[K] Body Kit", func(): kit_toggled.emit())
	vb.add_child(_btn_kit)
	_btn_paint = _btn("[P] Paint", func(): paint_cycled.emit())
	vb.add_child(_btn_paint)
	_btn_rain = _btn("[U] Rain Film", func(): rain_toggled.emit())
	vb.add_child(_btn_rain)
	_btn_audio = _btn("[N] Engine Audio", func(): audio_bank_cycled.emit())
	vb.add_child(_btn_audio)
	_btn_exhaust = _btn("[O] Exhaust", func(): exhaust_toggled.emit())
	vb.add_child(_btn_exhaust)
	_btn_trans = _btn("[M] Gearbox", func(): transmission_toggled.emit())
	vb.add_child(_btn_trans)
	_btn_soil = _btn("[J] Soil", func(): soil_cycled.emit())
	vb.add_child(_btn_soil)

	var wash_row := HBoxContainer.new()
	wash_row.add_theme_constant_override("separation", 5)
	vb.add_child(wash_row)
	wash_row.add_child(_btn("[V] Wash Car", func(): wash_requested.emit()))
	wash_row.add_child(_btn("[Y] Repair", func(): repair_requested.emit()))

	var dmg_row := HBoxContainer.new()
	dmg_row.add_theme_constant_override("separation", 5)
	vb.add_child(dmg_row)
	dmg_row.add_child(_btn("[F6] Save Dmg", func(): save_damage_requested.emit()))
	dmg_row.add_child(_btn("[F7] Load Dmg", func(): load_damage_requested.emit()))

	vb.add_child(_btn("[Bksp] Reset Yard & Props", func(): reset_yard_requested.emit()))

	_btn_feel = _btn("[Tab] Feel", func(): feel_cycled.emit())
	vb.add_child(_btn_feel)
	_btn_light = _btn("[G] Sky", func(): lighting_cycled.emit())
	vb.add_child(_btn_light)

	var cam_row := HBoxContainer.new()
	cam_row.add_theme_constant_override("separation", 5)
	vb.add_child(cam_row)
	cam_row.add_child(_btn("[C] Camera", func(): camera_cycled.emit()))
	cam_row.add_child(_btn("[L] Lights", func(): headlights_toggled.emit()))

	vb.add_child(_lbl("Drive: WASD/Arrows/Gamepad · Space Handbrake\n[R] Reset · RMB Orbit · [F2] Cinema · [H] HUD", 11, TEXT_DIM))


func _build_telemetry_panel() -> void:
	telemetry_panel = PanelContainer.new()
	telemetry_panel.add_theme_stylebox_override("panel", _panel_style())
	telemetry_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	telemetry_panel.offset_left = -350
	telemetry_panel.offset_top = -182
	telemetry_panel.offset_right = -16
	telemetry_panel.offset_bottom = -16
	add_child(telemetry_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	telemetry_panel.add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	vb.add_child(top)
	_speed_label = _lbl("000", 38, Color.WHITE)
	top.add_child(_speed_label)
	var unit_vb := VBoxContainer.new()
	unit_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(unit_vb)
	unit_vb.add_child(_lbl("KM/H", 12, TEXT_DIM))
	_gear_label = _lbl("1 (AUTO)", 16, AMBER)
	unit_vb.add_child(_gear_label)

	_rpm_bar = ProgressBar.new()
	_rpm_bar.custom_minimum_size = Vector2(300, 12)
	_rpm_bar.show_percentage = false
	vb.add_child(_rpm_bar)

	_rpm_text = _lbl("900 RPM", 12, Color.WHITE)
	vb.add_child(_rpm_text)
	_drift_label = _lbl("GRIP", 12, ACCENT)
	vb.add_child(_drift_label)
	_wheel_label = _lbl("Wheels 4/4", 12, TEXT_DIM)
	vb.add_child(_wheel_label)
	_mech_label = _lbl("Mech: 100%", 12, GREEN)
	vb.add_child(_mech_label)
	_dirt_label = _lbl("Body: Intact", 12, TEXT_DIM)
	vb.add_child(_dirt_label)


func _build_toast() -> void:
	toast_label = Label.new()
	toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_label.offset_left = -280
	toast_label.offset_right = 280
	toast_label.offset_top = 86
	toast_label.offset_bottom = 114
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 15)
	toast_label.add_theme_color_override("font_color", Color("fef08a"))
	toast_label.visible = false
	add_child(toast_label)


func _lbl(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(cb)
	return b
