extends RefCounted

# A small table of independent stick/slip histories. The shader picks a
# history by bead size and site seed. No mesh, screen-space or fluid grid.
# Each entry stores integrated downhill and aerodynamic distances in metres.
const COUNT := 192
const BINS := 8
# Typical downhill and aft vectors for deciding when to break contact.
# Actual transport uses the local surface tangent in water.gdshaderinc.
const DOWN := [Vector2(0,-.14),Vector2(0,-.035),Vector2(0,-1),Vector2(0,-1),
	Vector2(0,-.53),Vector2(0,.28),Vector2(0,-1),Vector2(0,-1)]
const AFT := [Vector2(0,.89),Vector2(0,1.25),Vector2.RIGHT,Vector2(.16,.04),
	Vector2(0,1.39),Vector2(0,.46),Vector2.RIGHT,Vector2(.16,.04)]

class Site:
	var size: float
	var rank: float
	var wait: float
	var grip: float
	var life: float
	var pace: float
	var angle: float
	var seed: float
	var clock := 0.0
	var pickup := 0.0
	var age := 0.0
	var fade := 0.0
	var refill := 1.0
	var velocity := Vector2.ZERO
	var travel := Vector2.ZERO
	var memory := Vector2.ZERO
	var path := 0.0
	var reach := .032

	func reset(rng: RandomNumberGenerator) -> void:
		rank = rng.randf()
		grip = rng.randf_range(.58,1.48)
		life = rng.randf_range(.66,1.94)
		pace = rng.randf_range(.62,1.51)
		angle = rng.randf_range(-.21,.21)
		seed = rng.randf_range(0.,TAU)
		wait = rng.randf_range(.24,2.9)
		age = 0.
		fade = 0.
		pickup = 0.
		refill = 0.
		path = 0.
		reach = .032
		velocity = Vector2.ZERO
		travel = Vector2.ZERO
		memory = Vector2.ZERO

var tracks: Array[Site] = []
var rng := RandomNumberGenerator.new()
var airborne := RandomNumberGenerator.new()
var data := Image.create(COUNT,DOWN.size()*4,false,Image.FORMAT_RGBAF)
var texture: ImageTexture

func _init() -> void:
	rng.seed = 17531
	airborne.seed = 9359
	# Retain the first bank and its RNG exactly at rest. The second bank
	# represents the three formerly immobile sites of each 2 by 2 block.
	for zone in range(DOWN.size()*2):
		var random := rng if zone<DOWN.size() else airborne
		for i in COUNT:
			var s := Site.new()
			s.size = (floorf(float(i*BINS)/COUNT)+.5)/BINS
			s.reset(random)
			s.refill = 1.
			s.wait *= random.randf()
			s.clock = random.randf_range(0.,20.)
			tracks.append(s)
			data.set_pixel(i,zone*2,Color(0,0,1,1))
			data.set_pixel(i,zone*2+1,Color(0,0,0,0))
	texture = ImageTexture.create_from_image(data)

func advance(dt: float, c: Dictionary, wind: float, pressure: float, supply: float, beads: float) -> void:
	if dt<=0. or c.flow<=0.:
		return
	var mixiness: float = c.variety
	var base_step: float = dt*c.flow/(.46+.58*c.adhesion)
	for row in range(DOWN.size()*2):
		var z := row%DOWN.size()
		var extra := row>=DOWN.size()
		var random := airborne if extra else rng
		var mobility: float = c.pane_motion if z>=4 and z<=6 else (.51 if z==7 else 1.)
		if mobility<=0.:
			continue
		var step := base_step*mobility
		var g: Vector2 = DOWN[z]
		var w: Vector2 = AFT[z]
		var force := Vector2(c.gravity,wind*1.92)
		var drive := (g*force.x+w*force.y).length()
		var aero := pressure*w.length()
		var pull := smoothstep(.07,1.65,aero)
		var sweep := smoothstep(.22,5.5,aero)
		var shed := smoothstep(3.3,11.,aero)
		var threshold: float = c.threshold*(.51+.54*c.adhesion)
		for i in COUNT:
			var s := tracks[row*COUNT+i]
			s.clock += step
			var weight := .34+.92*s.size*s.size
			var gain := lerpf(1.,s.pace,mixiness)
			var resistance := threshold*lerpf(1.,s.grip,mixiness)
			# A small contact can accumulate enough water to cross its threshold.
			if s.age==0.:
				s.refill = minf(1.,s.refill+step*supply*(1.42+2.45*sweep-.92*shed*s.size))
				s.wait = maxf(0.,s.wait-step*(.33+drive*.63+1.45*sweep*s.size))
				var collected: float = (pull if extra else 1.)*c.merge*beads*(.5+.5*sin(s.clock*gain*2.1+s.seed))
				s.pickup = lerpf(s.pickup,collected,1.-exp(-step*3.4))
				var stress := minf(drive,1.85*aero) if extra else drive
				var load_factor: float = stress*(weight+.46*s.pickup)*c.radius
				var chance: float = c.mobile_share*minf(1.,.36+.46*drive+.16*s.size)
				chance = minf(1.,chance*(1.+sweep*(.2+.54*s.size)))
				if extra:
					chance *= smoothstep(.09,.95,aero)*(.38+.62*s.size)
				if s.refill>=1. and s.wait<=0. and s.rank<chance and load_factor>resistance and beads>.01:
					s.age = .0001
				elif s.wait<=0. and supply>.01 and (not extra or aero>.09):
					# Change the contact barrier without replacing a visible drop.
					s.wait = random.randf_range(.24,1.6)
					s.rank = random.randf()
					s.grip = random.randf_range(.58,1.48)
			if s.age>0.:
				s.age += step
				var pulse := sin(s.age*gain*10.+s.seed)+.47*sin(s.age*17.3+s.seed*2.)
				var slip := lerpf(1.,clampf(.79+.57*pulse,.12,1.44),mixiness)
				var run := gain*slip*(.60+.46*weight)
				# Add aerodynamic slip beyond the old terminal-speed plateau.
				# Keep integrated displacement through braking, even when grip returns.
				var terminal := force*(.057*run/(.68+.46*drive))
				terminal.y *= 1.+.35*pull+1.28*sweep+.82*shed
				s.reach = maxf(s.reach,.032+(.024*pull+.039*sweep)*(.74+.26*s.size))
				var lift := shed*s.size*(.78+.22*sin(s.seed))
				if s.path>s.reach*(1.-.39*lift) or s.age>s.life or s.fade>0.:
					s.fade = minf(1.,s.fade+step*(1.+1.35*sweep+3.2*lift)/(c.vanish*(.70+.33*s.life)))
					terminal *= (1.-smoothstep(.0,.52,s.fade))*(.28+.36*lift)
				s.velocity = s.velocity.lerp(terminal,1.-exp(-step*13.*gain))
				s.travel += s.velocity*step
				s.path += (g*s.velocity.x+w*s.velocity.y).length()*step
				s.memory = s.memory.lerp(s.travel,1.-exp(-step*6.8))
				if s.fade>=1.:
					s.reset(random)
			var visible := smoothstep(.0,1.,s.refill)*(1.-smoothstep(.0,1.,s.fade))
			var turn := mixiness*(s.angle+.068*sin(s.age*7.+s.seed))
			var pickup := s.pickup*(1.-smoothstep(.0,.62,s.age))
			data.set_pixel(i,2*row,Color(s.travel.x,s.travel.y,visible,1.+.13*pickup))
			data.set_pixel(i,2*row+1,Color(s.memory.x,s.memory.y,turn,pickup))

# Image is private to this release table. Only the main thread publishes it.
func upload() -> void:
	texture.update(data)
