extends "res://addons/simcade_drive/powertrain.gd"

# The shared automatic still selects its gear, computes ratios and splits
# axle torque. Only the 05 vehicle installs this instance after a reset.
const Damage = preload("res://addons/simcade_destruction/mechanical_damage.gd")
var damage: Damage

func _init(state: Damage) -> void:
	damage = state

func step(cmd: Controls, data: Data, p: Profile, cfg: Config, dt: float, hard_hit: bool) -> void:
	var d := damage
	d.step(dt,cmd.throttle if cmd.brake<=0 else 0.0,clampf(data.rpm/cfg.redline,0,1),data.forward_mps)
	var previous := data.gear
	var limited := d.gear_limit<cfg.speeds.size()
	if data.gear>d.gear_limit:
		data.gear = d.gear_limit
	var cap: float = cfg.vmax*cfg.speeds[d.gear_limit-1]
	# Keep the stock shift lock through a delayed clutch engagement or at
	# the last usable ratio. The stock torque interpolation stays in range.
	var at_limit: bool = limited and data.gear==d.gear_limit and absf(data.forward_mps)>cap*0.95
	if (at_limit or d.shift_time>dt) and _shift_left<=dt:
		_shift_left = dt+0.000001
	if limited and data.gear>=d.gear_limit and manual_gear_delta>0:
		manual_gear_delta = 0
	super(cmd,data,p,cfg,dt,hard_hit)
	if data.gear>d.gear_limit:
		data.gear = d.gear_limit
	if previous!=data.gear and previous>0 and data.gear>0 and d.gearbox<1.0:
		d.shift_total = _shift_span+0.74*pow(1.0-d.gearbox,1.35)
		d.shift_time = d.shift_total
	var clutch := 1.0
	if d.shift_time>0.0:
		clutch = 0.18+0.82*smoothstep(0.0,0.88,1.0-d.shift_time/d.shift_total)
	var limiter := 1.0
	if limited and data.gear==d.gear_limit and cmd.throttle>0:
		limiter -= smoothstep(0.94,1.01,absf(data.forward_mps)/cap)
	if d.stalled:
		data.rpm = 0.0
	if d.rack<1.0:
		var drift: float = (1.0-d.rack)*d.settings.rack_offset
		data.steering += clampf(d.skew*drift*0.095,-0.16,0.16)
	if d.stalled or d.torque<1.0 or d.efficiency<1.0 or clutch<1.0 or limiter<1.0:
		var delivered := d.torque*d.efficiency*clutch*limiter
		for i in 4:
			var wheel := data.wheels[i]
			if d.stalled:
				wheel.drive_n = 0.0
			elif cmd.throttle>0.0 or d.shift_time>0.:
				var axle := 1.0
				if (i%2==0)==(d.diff_side<0.0):
					axle -= clampf(0.44*(1.0-d.differential)*d.settings.drive_loss,0.0,0.85)
				wheel.drive_n *= delivered*axle
