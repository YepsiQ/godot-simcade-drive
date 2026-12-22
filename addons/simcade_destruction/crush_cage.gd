extends RefCounted

# Body-space crush structure. Slots 0..3 run left to right, then up, then aft.
# These coordinates also define the interpolation cells in dent_01.comp.
const XS := [-0.84, -0.32, 0.32, 0.84]
const YS := [0.23, 0.53, 0.84]
const ZS := [-2.12, -1.74, -1.34, -0.88, 0.0, 1.02, 1.64, 2.10]
const COUNT := 96
const ITERATIONS := 6
const STEP := 1.0/120.0

class Beam:
	var a: int
	var b: int
	var initial: float
	var rest: float
	var multiplier := 0.0
	var compliance: float
	var yield_ratio: float

var beams: Array[Beam] = []
var base := PackedVector3Array()
var points := PackedVector3Array()
var _mobility := PackedFloat32Array()
# xyz is permanent displacement at the upper crossmember. w locates the
# plastic hinge along each hood strip (0 cowl, 1 latch).
var rails := PackedVector4Array()
var lift := Vector4.ZERO
var events := 0
var full_body := false

var custom_grid := false
var xs := XS
var ys := YS
var zs := ZS

func _init(profile := {}) -> void:
	if not profile.is_empty():
		custom_grid = true
		xs = profile.cage.x
		ys = profile.cage.y
		zs = profile.cage.z
	for z in 8:
		for y in 3:
			for x in 4:
				base.append(Vector3(xs[x],ys[y],zs[z]))
				var freedom := 1.0
				if z in [3,4,5]:
					freedom = 0.0 if x in [1,2] else (0.12 if y == 2 else 0.56)
				elif z == 2 and y < 2:
					freedom = 0.12 # suspension towers
				elif y == 0:
					freedom = 0.58
				_mobility.append(freedom)
	for i in COUNT:
		var x := i % 4
		var y := (i / 4) % 3
		var z := i / 12
		if x < 3: _beam(i,i+1)
		if y < 2: _beam(i,i+4)
		if z < 7: _beam(i,i+12)
		# Mirrored braces keep a centered hit symmetric.
		if x < 3 and z < 7:
			if x == 0 or (x == 1 and (z+y)%2 == 0):
				_beam(i,i+13,true)
			else:
				_beam(i+1,i+12,true)
		if x in [0,3] and y < 2 and z < 7:
			_beam(i,i+16,true)
		if z in [0,7] and x < 3 and y < 2:
			_beam(i,i+5,true)
	reset()

func _beam(a: int, b: int, diagonal := false) -> void:
	var bar := Beam.new()
	bar.a = a
	bar.b = b
	bar.initial = base[a].distance_to(base[b])
	var rail := absf(base[a].z-base[b].z)>0.1 and not diagonal
	bar.compliance = 0.000004 if rail else (0.000017 if diagonal else 0.000009)
	bar.yield_ratio = 0.048 if rail else 0.079
	beams.append(bar)

func reset() -> void:
	points = base.duplicate()
	for bar in beams:
		bar.rest = bar.initial
		bar.multiplier = 0.0
	rails.resize(4)
	rails.fill(Vector4(0,0,0,0.7))
	lift = Vector4.ZERO
	events = 0

func offset(index: int) -> Vector3:
	return points[index] - base[index]

func _solve(bar: Beam, mobility: PackedFloat32Array, stiffness: float) -> void:
	var a := bar.a
	var b := bar.b
	var w := mobility[a] + mobility[b]
	if w < 0.0001:
		return
	var delta := points[a] - points[b]
	var length := delta.length()
	if length < 0.0001:
		return
	var alpha := bar.compliance / (STEP*STEP*stiffness)
	var dl := (bar.rest - length - alpha*bar.multiplier) / (w + alpha)
	bar.multiplier += dl
	var correction := delta * (dl/length)
	points[a] += mobility[a]*correction
	points[b] -= mobility[b]*correction

# Collision-only quasistatic XPBD. Freeze the far field and constrain the
# driven nodes to the actual contact patch. No per-frame soft-body integration.
func strike(p: Vector3, direction: Vector3, half_span: Vector3, depth: float,
		stiffness: float, fold_scale: float) -> PackedByteArray:
	events += 1
	var before := points.duplicate()
	var mobility := _mobility.duplicate()
	var targets := points.duplicate()
	var drive := PackedFloat32Array()
	drive.resize(COUNT)
	var travel := minf(0.54,depth*1.30/pow(stiffness,0.63))
	var radius := 0.69 + 0.87*travel
	# A wide side contact must not re-solve already yielded end members.
	# Leave the approved corner and front impact load paths untouched.
	var side_hit := full_body and p.z>float(zs[3])-0.18 and p.z<float(zs[5])+0.04 and absf(direction.x)>0.63
	for i in COUNT:
		var q := base[i] - p
		q -= half_span * clampf(q.dot(half_span)/maxf(0.0001,half_span.length_squared()),-1,1)
		# Transmit vertical load through the crossmember, along the rails.
		var distance := (q*Vector3(1.0,0.51,1.0)).length()
		var influence := 1.0-smoothstep(0.10,radius,distance)
		mobility[i] *= 1.0-smoothstep(radius, radius+0.65, distance)
		if side_hit:
			var cut := float(zs[6]) if custom_grid else 1.61
			mobility[i] *= 1.0-smoothstep(float(zs[5]),cut,absf(base[i].z))
		var load := influence*minf(1.0,1.6*mobility[i])
		drive[i] = 0.94*load
		targets[i] += direction*travel*load
		points[i] = targets[i]
	for bar in beams:
		bar.multiplier = 0
	for iteration in ITERATIONS:
		for k in beams.size():
			_solve(beams[k if iteration%2 == 0 else -1-k],mobility,stiffness)
		for i in COUNT:
			points[i] = points[i].lerp(targets[i],drive[i])
	# Bounded permanent set, with elastic recovery below the yield limit.
	for bar in beams:
		if mobility[bar.a]+mobility[bar.b] < 0.0001:
			continue
		var extension := points[bar.a].distance_to(points[bar.b])-bar.rest
		var excess := absf(extension)-bar.yield_ratio*bar.rest*sqrt(stiffness)
		if excess > 0.0:
			bar.rest = clampf(bar.rest + signf(extension)*excess*0.86,bar.initial*0.35,bar.initial*1.22)
	var packet := PackedFloat32Array()
	packet.resize(4*COUNT)
	for i in COUNT:
		var change := points[i]-before[i]
		var plastic := smoothstep(0.002,0.022,change.length())*0.94
		var final := (before[i]-base[i]+change*plastic).limit_length(0.53*_mobility[i])
		points[i] = base[i]+final
		var delta := points[i]-before[i]
		packet[4*i] = delta.x
		packet[4*i+1] = delta.y
		packet[4*i+2] = delta.z
		packet[4*i+3] = delta.length()*fold_scale
	_update_strips(p,direction,fold_scale)
	return packet.to_byte_array()

func _update_strips(p: Vector3, direction: Vector3, fold_scale: float) -> void:
	for x in 4:
		var front := offset(8+x).lerp(offset(4+x),0.37)
		var old := rails[x]
		var squeeze := clampf(front.z,0.0,0.51)
		# Locate the fold from the centroid of longitudinal shortening. A
		# skewed impact walks the hinge across the width of the hood.
		var moment := 0.0
		var weight := 0.0
		for row in 3:
			var i := x+8+row*12
			var shortening := maxf(0.0,offset(i).z-offset(i+12).z)
			weight += shortening
			moment += shortening*(1.0-(float(row)+0.5)/3.0)
		var skew: float = (float(xs[x])-p.x)*clampf(direction.x*0.52-p.x*0.19,-0.26,0.26)
		var hinge := clampf(0.55 + 0.36*moment/maxf(0.001,weight) + skew,0.47,0.83)
		var growth := maxf(0.0,squeeze-maxf(old.z,0.0))
		var blend := growth / maxf(squeeze,0.0001)
		rails[x] = Vector4(front.x,front.y,front.z,lerpf(old.w,hinge,blend))
		lift[x] = lerpf(lift[x],fold_scale,blend)
