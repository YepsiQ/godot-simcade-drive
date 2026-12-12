extends Control

const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const Track = preload("track.gd")
const TEXT := Color("f4f6f9")
const MUTED := Color("b2bfca")
const CONTACT := Color("5cedbc")
const ACCENT := Color("ffb339")
const MODES := ["Tutuş", "Drifte giriş", "Drift", "Toparlanma"]
var data: Drive.Telemetry
var profile: Drive.Profile
var open_pad: bool = false
var lane: int = -1
var hit: Drive.Guard.Impact
var _panel := StyleBoxFlat.new()

func _ready() -> void:
	_panel.bg_color = Color("101821e8")
	_panel.set_corner_radius_all(12)

func show_impact(impact: Drive.Guard.Impact) -> void:
	hit = impact

func _draw() -> void:
	if data == null:
		return
	draw_set_transform(Vector2(26, size.y - 142))
	draw_style_box(_panel, Rect2(0, -24, 286, 140))
	var drive: String = Drive.Profile.DriveType.keys()[profile.drive_type]
	_text("%s   %d HP" % [drive, profile.power_hp], 78, 1, 16, ACCENT, 135)
	_text("%d dev/dk" % roundi(data.rpm), 218, 1, 15, MUTED, 120)
	draw_line(Vector2(18, 11), Vector2(268, 11), Color("42505c"))
	var badge := Color("ff5358") if data.braking else ACCENT
	draw_rect(Rect2(18, 24, 34, 42), badge)
	_text(str(data.gear) if data.gear > 0 else "R", 35, 54, 24, Color("161e26"), 34)
	_text(str(roundi(data.speed_kmh)), 105, 52, 44, TEXT, 94)
	_text("km/sa", 105, 73, 14, MUTED, 94)
	draw_line(Vector2(155, 16), Vector2(155, 74), Color("42505c"))
	_text("ÖN", 184, 36, 12, MUTED, 44)
	_text("ARKA", 184, 64, 12, MUTED, 44)
	for i: int in 4:
		var wheel := data.wheels[i]
		var pos := Vector2(211 + (i % 2) * 31, 24 if i < 2 else 52)
		var ratio := wheel.compression_m / Drive.Suspension.MAX_COMPRESSION
		draw_rect(Rect2(pos, Vector2(25, 14)), Color("394552"))
		if wheel.grounded:
			var level := maxf(2.0, 14.0 * ratio)
			draw_rect(Rect2(pos + Vector2(0, 14 - level), Vector2(25, level)), ACCENT if ratio > 0.85 else CONTACT)
		else:
			draw_line(pos + Vector2(6, 7), pos + Vector2(19, 7), MUTED, 2)
	draw_line(Vector2(18, 83), Vector2(268, 83), Color("42505c"))
	var status := "%s   %.1f°" % [MODES[data.drift_state], absf(rad_to_deg(data.rear_slip))]
	_text(status, 84, 105, 14, CONTACT if data.drift_state == 0 else ACCENT, 155)
	var area := "Daire" if open_pad else "Düzlük"
	if lane >= 0:
		area = Track.LANES[lane] if lane >= 3 else "Bariyer " + Track.LANES[lane]
	_text("El freni" if data.lock_amount > 0.01 else area, 227, 105, 14, badge if data.lock_amount > 0.01 else MUTED, 108)
	draw_set_transform(Vector2(size.x - 594, size.y - 99))
	draw_style_box(_panel, Rect2(0, -64, 568, 137))
	_text("Darbe", 47, -39, 14, MUTED, 76)
	for i: int in Track.LANES.size():
		_text("%d   %s" % [4 + i, Track.LANES[i]], 123 + i * 96, -39, 15, ACCENT if i == lane else TEXT, 92)
	var info := "W ile düz hızlan" if lane >= 0 else "4–8 ile şerit seç"
	if lane == 4:
		info = "Tek taraflı rampa    ·    3 ile AWD seç ve W ile düz hızlan"
	if hit != null:
		info = "%.0f°    %.0f → %.0f km/sa" % [hit.angle_deg, hit.speed_before * 3.6, hit.speed_after * 3.6]
		if data.recovery_left > 0.0:
			info += "    +%.1f sn" % data.recovery_left
	_text(info, 284, -10, 14, CONTACT if hit != null else MUTED, 548)
	draw_line(Vector2(18, 0), Vector2(550, 0), Color("42505c"))
	for i: int in 3:
		var label := "%d   %s" % [i + 1, Drive.Profile.DriveType.keys()[i]]
		_text(label, 47 + i * 82, 26, 15, ACCENT if i == profile.drive_type else TEXT, 80)
	draw_line(Vector2(257, 12), Vector2(257, 29), Color("42505c"))
	_text("Tab   Pist değiştir      C   Kamera      R   Sıfırla", 411, 26, 13, TEXT, 292)
	_text("W / S   İleri · Geri           A / D   Yön           Boşluk   Fren           Shift   El freni",
		284, 55, 14, TEXT, 554)

func _text(value: String, x: float, y: float, px: int, tint: Color, width: float) -> void:
	draw_string(ThemeDB.fallback_font, Vector2(x - width * 0.5, y), value,
		HORIZONTAL_ALIGNMENT_CENTER, width, px, tint)
