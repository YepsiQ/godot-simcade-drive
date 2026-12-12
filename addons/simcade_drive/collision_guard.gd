class_name CollisionGuard
extends RefCounted

const Tuning = preload("advanced_overrides.gd")
const Data = preload("vehicle_telemetry.gd")
const Profile = preload("vehicle_profile.gd")

enum Zone { SCRAPE, OBLIQUE, FRONTAL, VEHICLE }

# Olay başına yeni bir kayıt. Hızlar m/s, normal ve hız farkı dünya uzayında.
class Impact:
	var zone: Zone
	var normal: Vector3
	var angle_deg: float
	var speed_before: float
	var speed_after: float
	var delta_v: Vector3
	var hard: bool

var _normal: Vector3
var _grace: float = 0.0
var _protection: float = 0.0
var _scraping: bool = false
var _lift: float = 0.0
var _tumbling: bool = false
var _trip_guard: float = 0.0

func step(state: PhysicsDirectBodyState3D, pre: Vector3, data: Data, tune: Tuning, profile: Profile) -> Impact:
	var dt := state.step
	_grace = maxf(_grace - dt, 0.0)
	_protection = maxf(_protection - dt, 0.0)
	_lift = maxf(0.0, _lift - dt)
	var contacts := state.get_contact_count()
	_check_terrain(state, pre, data, profile, tune)
	if contacts == 0 and _protection <= 0.0:
		if not _tumbling:
			_seam_guard(state, pre, data, false)
		return null
	var normal := Vector3.ZERO
	var dynamic := false
	var flat := false
	var best := -INF
	# Jolt temas normallerini dünya eksenlerinde bildirir. Aynı manifoldu tek kez çöz.
	for i: int in contacts:
		var n := state.get_contact_local_normal(i)
		if absf(n.y) >= 0.7071:
			flat = flat or n.y > 0.985
			continue
		n = n.slide(Vector3.UP).normalized()
		var other := state.get_contact_collider_object(i)
		var moving := other is RigidBody3D and not (other as RigidBody3D).freeze
		var closing := (state.linear_velocity - pre).dot(n) if moving else -pre.dot(n)
		if closing > best:
			normal = n
			best = closing
			dynamic = moving
	var impact: Impact
	if normal != Vector3.ZERO:
		# Sıyırmadan sonra arka köşenin aynı yüzeye hafif dönüşü yeni darbe sayılmaz.
		var rebound := _protection > 0.0 and best < 3.0
		var repeat := (_grace > 0.0 or rebound) and _normal.dot(normal) > 0.94
		if not repeat and best > 0.8:
			impact = Impact.new()
			impact.normal = normal
			impact.speed_before = pre.slide(Vector3.UP).length()
			if dynamic:
				# Araçlar arasındaki doğrusal momentumu ve kütle oranını Jolt çözer.
				impact.zone = Zone.VEHICLE
				impact.angle_deg = rad_to_deg(asin(clampf(absf(normal.dot(state.transform.basis.z)), 0.0, 1.0)))
			else:
				_wall_hit(state, pre, impact, tune)
			impact.speed_after = state.linear_velocity.slide(Vector3.UP).length()
			impact.delta_v = state.linear_velocity - pre
			impact.hard = impact.zone != Zone.SCRAPE and impact.delta_v.length() >= 8.0
			if impact.hard and not _tumbling:
				_unload(state, pre, impact, profile)
				impact.delta_v = state.linear_velocity - pre
			_protection = tune.damping_seconds
			_scraping = impact.zone == Zone.SCRAPE
		elif not dynamic and best > -0.6:
			_rub(state, pre, normal, tune)
		if not dynamic or best > 0.8:
			_normal = normal
			_grace = 0.10
	if not dynamic and _lift <= 0.0 and not _tumbling:
		_seam_guard(state, pre, data, flat)
	if _protection > 0.0:
		_stabilize(state, tune, impact)
	return impact

# Yalnız darbenin ilk temasında, şasi eksenlerinde yük boşalması.
func _unload(state: PhysicsDirectBodyState3D, pre: Vector3, hit: Impact, profile: Profile) -> void:
	var axes := state.transform.basis
	var side := hit.delta_v.dot(axes.x)
	var omega := state.angular_velocity
	var vertical := state.linear_velocity.y
	if absf(side) >= profile.rollover_side_delta_mps:
		_tumbling = true
		omega -= axes.z * clampf(side * 0.25, -9.0, 9.0)
		vertical = maxf(vertical, 1.35)
	else:
		if axes.y.y < 0.85:
			return
		var strength := smoothstep(9.0, 33.0, hit.delta_v.length())
		var front := hit.normal.dot(axes.z)
		var pitch := signf(front) * smoothstep(0.64, 0.96, absf(front))
		var roll := -hit.normal.dot(axes.x)
		omega += (axes.z * roll * 2.7 - axes.x * pitch * 2.1) * strength
		vertical = maxf(vertical, strength * (0.7 + 0.55 * absf(pitch)))
		_lift = 0.17 * strength
	state.angular_velocity = omega
	var velocity := state.linear_velocity
	velocity.y = minf(vertical, pre.y + 1.5)
	state.linear_velocity = velocity

func _check_terrain(state: PhysicsDirectBodyState3D, pre: Vector3, data: Data,
		profile: Profile, tune: Tuning) -> void:
	var axes := state.transform.basis
	var up := axes.y
	_trip_guard = maxf(_trip_guard - state.step, 0.0)
	var supported := 0
	var trip := 0.0
	var slope := 1.0
	for wheel: Data.Wheel in data.wheels:
		if not wheel.grounded:
			continue
		supported += 1
		if wheel.normal.y < 0.985:
			trip += signf(wheel.hub.x) * maxf(0.0, -pre.dot(wheel.normal))
			slope = minf(slope, wheel.normal.y)
	if not _tumbling:
		if absf(trip) > 3.0 and up.y > 0.75:
			# Simetrik rampada iki tarafın geliş hızları birbirini götürür.
			if data.speed_kmh >= profile.rollover_trip_kmh and slope <= cos(deg_to_rad(profile.rollover_trip_deg)):
				_tumbling = true
				state.angular_velocity += axes.z * clampf(trip * 0.42, -7.0, 7.0)
			else:
				_trip_guard = 0.28
				_protection = tune.damping_seconds
		if pre.y < -profile.rollover_landing_mps and up.y < cos(deg_to_rad(profile.rollover_landing_deg)):
			# İniş sırasında teker veya gövde gerçekten yere değmiş olmalı.
			if supported > 0:
				_tumbling = true
			for i: int in state.get_contact_count():
				if state.get_contact_local_normal(i).y > 0.70:
					_tumbling = true
					break
	if _tumbling:
		var v := state.linear_velocity
		v.y = minf(v.y, 4.5)
		state.linear_velocity = v
		state.angular_velocity = state.angular_velocity.limit_length(10.0)
		if supported >= 3 and up.y > 0.95 and state.angular_velocity.length() < 1.0:
			_tumbling = false
	elif _trip_guard > 0.0:
		var v := state.linear_velocity
		v.y = minf(v.y, 2.3)
		state.linear_velocity = v
	elif supported > 0 and up.y < 0.90:
		# Koruma olağan virajlarda yalnız devrilme riski oluştuğunda devreye girer.
		var tilt := state.angular_velocity.slide(Vector3.UP)
		state.angular_velocity += (up.cross(Vector3.UP) * 62.0 - tilt * 9.0) * state.step

func _wall_hit(state: PhysicsDirectBodyState3D, pre: Vector3, hit: Impact, tune: Tuning) -> void:
	var n := hit.normal
	var incoming := -pre.dot(n)
	var tangent := pre.slide(Vector3.UP).slide(n)
	var speed := hit.speed_before
	var angle := rad_to_deg(asin(clampf(incoming / speed, 0.0, 1.0)))
	hit.angle_deg = angle
	var outward := incoming * tune.scrape_restitution
	if angle < 22.0:
		hit.zone = Zone.SCRAPE
		tangent = tangent.move_toward(Vector3.ZERO, tune.wall_friction * incoming)
	elif angle <= 58.0:
		hit.zone = Zone.OBLIQUE
		var loss := clampf(tune.oblique_loss + (angle - 40.0) / 180.0, 0.30, 0.50)
		outward = minf(outward, 1.5)
		var target := speed * (1.0 - loss)
		tangent = tangent.normalized() * sqrt(maxf(0.0, target * target - outward * outward))
	else:
		hit.zone = Zone.FRONTAL
		tangent *= lerpf(0.92, 0.40, smoothstep(58.0, 90.0, angle))
		outward = minf(0.40, incoming * tune.frontal_restitution)
	var result := tangent + n * outward
	result.y = minf(state.linear_velocity.y, pre.y + 1.5)
	state.linear_velocity = result

func _rub(state: PhysicsDirectBodyState3D, pre: Vector3, n: Vector3, tune: Tuning) -> void:
	# Sürtünme temas süresine bağlı. Ek yerinde ikinci bir sekme üretme.
	var v := state.linear_velocity
	var tangent := v.slide(Vector3.UP).slide(n)
	var drag := tune.wall_friction * (14.0 + 0.65 * tangent.length())
	tangent = tangent.move_toward(Vector3.ZERO, drag * state.step)
	var out := clampf(v.dot(n), 0.0, maxf(0.35, pre.dot(n)))
	state.linear_velocity = tangent + n * out + Vector3.UP * minf(v.y, pre.y + 1.5)

func _seam_guard(state: PhysicsDirectBodyState3D, pre: Vector3, data: Data, flat: bool) -> void:
	# Önceki adımda düz zeminde yuvarlanan araçta tek adımlık yukarı darbeyi süz.
	# Rampa, uçuş ve inişte yayların doğal tepkisine dokunma.
	var v := state.linear_velocity
	if absf(pre.y) > 0.45 or v.y - pre.y < 0.65:
		return
	var supports := 0
	for wheel: Data.Wheel in data.wheels:
		if wheel.grounded and wheel.normal.y > 0.998:
			supports += 1
	# Tekerlek sorguları da gövdeye doğrudan temas olmadan ek yerini geçebilir.
	if supports == 4 or (flat and supports >= 3):
		v.y = pre.y + 0.25
		state.linear_velocity = v

func _stabilize(state: PhysicsDirectBodyState3D, tune: Tuning, hit: Impact) -> void:
	var up := state.transform.basis.y
	var omega := state.angular_velocity
	var weight := _protection / tune.damping_seconds
	var limit := tune.max_impact_yaw
	if hit != null and hit.zone == Zone.VEHICLE and hit.normal.dot(state.transform.basis.z) < 0.4:
		limit *= 0.65 # Yandan veya arkadan alınan darbe.
	var yaw := clampf(omega.y, -limit, limit) * exp(-5.5 * weight * state.step)
	if _scraping and _grace > 0.0:
		var nose := -state.transform.basis.z.slide(Vector3.UP).normalized()
		var along := nose.slide(_normal).normalized()
		var error := nose.signed_angle_to(along, Vector3.UP)
		var turn := clampf(error * 4.0, -1.4, 1.4)
		yaw = lerpf(yaw, turn, 0.75 if hit != null else 1.0 - exp(-12.0 * state.step))
	var tilt := omega.slide(Vector3.UP)
	if _tumbling:
		state.angular_velocity = tilt.limit_length(10.0) + Vector3.UP * yaw
		return
	# İlk yük boşalmasından sonra dikliğe dönüş kademeli olarak devreye girer.
	tilt = tilt.limit_length(2.2)
	var settle := 1.0 - smoothstep(0.0, 0.17, _lift)
	tilt *= exp(-lerpf(2.0, 10.0, settle) * weight * state.step)
	tilt += up.cross(Vector3.UP) * (65.0 * weight * settle * state.step)
	state.angular_velocity = tilt.limit_length(2.2) + Vector3.UP * yaw
