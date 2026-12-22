class_name SimcadeInputCollector
extends RefCounted
## Optional keyboard and gamepad input adapter for [SimcadeBody].
##
## Automatically switches between [enum VehicleInputState.Device.KEYBOARD] and
## [enum VehicleInputState.Device.GAMEPAD] whenever active input is received,
## ensuring keyboards get the progressive digital ramp while gamepads feed
## direct analog steering and analog triggers into the physics core.

const Body = preload("../simcade_body.gd")
const Controls = preload("../vehicle_input_state.gd")

## Joypad device index to read (default 0).
var joypad_device: int = 0
## Left-stick deadzone for gamepad steering.
var stick_deadzone: float = 0.10
## Steering response exponent for gamepad left stick (1.0 = linear, >1.0 = softer center).
var stick_curve: float = 1.35
## Analog trigger deadzone for RT/LT.
var trigger_deadzone: float = 0.05
## Hold duration (seconds) at rest before brake/reverse engages Reverse gear.
var reverse_hold_seconds: float = 0.30
## Active detected input device.
var active_device: Controls.Device = Controls.Device.KEYBOARD

var _reverse_hold: float = 0.0
var _joy_steer: float = 0.0
var _joy_throttle: float = 0.0
var _joy_brake: float = 0.0
var _joy_handbrake: float = 0.0
var _event_joy_active: bool = false


func reset() -> void:
	_reverse_hold = 0.0


## Optional event feed (useful for deterministic input tests or event-driven gamepad handling).
func handle_input_event(event: InputEvent, body: Body = null) -> void:
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if motion.device != joypad_device:
			return
		match motion.axis:
			JOY_AXIS_LEFT_X:
				_joy_steer = _shape_stick(motion.axis_value)
				if absf(_joy_steer) > 0.0:
					active_device = Controls.Device.GAMEPAD
					_event_joy_active = true
			JOY_AXIS_TRIGGER_RIGHT:
				_joy_throttle = _shape_trigger(motion.axis_value)
				if _joy_throttle > 0.0:
					active_device = Controls.Device.GAMEPAD
					_event_joy_active = true
			JOY_AXIS_TRIGGER_LEFT:
				_joy_brake = _shape_trigger(motion.axis_value)
				if _joy_brake > 0.0:
					active_device = Controls.Device.GAMEPAD
					_event_joy_active = true
	elif event is InputEventJoypadButton:
		var btn := event as InputEventJoypadButton
		if btn.device != joypad_device:
			return
		if btn.button_index == JOY_BUTTON_A or btn.button_index == JOY_BUTTON_B:
			_joy_handbrake = 1.0 if btn.pressed else 0.0
			if btn.pressed:
				active_device = Controls.Device.GAMEPAD
				_event_joy_active = true
		elif btn.pressed and body != null:
			if btn.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				body.request_shift(1)
				active_device = Controls.Device.GAMEPAD
			elif btn.button_index == JOY_BUTTON_LEFT_SHOULDER:
				body.request_shift(-1)
				active_device = Controls.Device.GAMEPAD
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_SHIFT]:
			active_device = Controls.Device.KEYBOARD
			_event_joy_active = false


## Polls keyboard and gamepad state and writes normalized inputs into [param body.controls].
func poll(dt: float, body: Body) -> void:
	if body == null:
		return
	var kb_right := Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var kb_left := Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var kb_gas := Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var kb_brake := Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	var kb_hand := Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_SPACE)
	var kb_any := kb_right or kb_left or kb_gas or kb_brake or kb_hand
	if kb_any:
		active_device = Controls.Device.KEYBOARD
		_event_joy_active = false

	var joy_steer := _joy_steer
	var joy_gas := _joy_throttle
	var joy_brake := _joy_brake
	var joy_hand := _joy_handbrake
	if not _event_joy_active and Input.get_connected_joypads().has(joypad_device):
		joy_steer = _shape_stick(Input.get_joy_axis(joypad_device, JOY_AXIS_LEFT_X))
		joy_gas = _shape_trigger(Input.get_joy_axis(joypad_device, JOY_AXIS_TRIGGER_RIGHT))
		joy_brake = _shape_trigger(Input.get_joy_axis(joypad_device, JOY_AXIS_TRIGGER_LEFT))
		var btn_hand := Input.is_joy_button_pressed(joypad_device, JOY_BUTTON_A) or Input.is_joy_button_pressed(joypad_device, JOY_BUTTON_B)
		joy_hand = 1.0 if btn_hand else 0.0
		if absf(joy_steer) > 0.0 or joy_gas > 0.0 or joy_brake > 0.0 or joy_hand > 0.0:
			active_device = Controls.Device.GAMEPAD

	var gas: float
	var brake: float
	var steer: float
	var handbrake: float
	if active_device == Controls.Device.GAMEPAD:
		steer = joy_steer
		gas = joy_gas
		brake = joy_brake
		handbrake = joy_hand
	else:
		steer = float(kb_right) - float(kb_left)
		gas = float(kb_gas)
		brake = float(kb_brake)
		handbrake = float(kb_hand)

	var c := body.controls
	var t := body.telemetry
	c.device_type = active_device
	c.steer = clampf(steer, -1.0, 1.0)
	c.handbrake = clampf(handbrake, 0.0, 1.0)

	# Reverse engagement: hold brake at near-stop (without throttle for burnout) to engage Reverse.
	var reverse := t.gear < 0
	var can_reverse := absf(t.forward_mps) < 0.25 and gas < 0.08 and t.speed_kmh < 1.8
	if not reverse and brake > 0.20 and can_reverse:
		_reverse_hold += dt
	else:
		_reverse_hold = 0.0
	if _reverse_hold >= reverse_hold_seconds:
		reverse = true
	elif reverse and gas > 0.10 and t.forward_mps >= -0.25:
		reverse = false

	c.shift_request = -1 if reverse else 1
	c.throttle = brake if reverse else gas
	c.brake = gas if reverse else brake


func _shape_stick(raw: float) -> float:
	var mag := absf(raw)
	if mag <= stick_deadzone:
		return 0.0
	var norm := clampf((mag - stick_deadzone) / maxf(0.01, 1.0 - stick_deadzone), 0.0, 1.0)
	return signf(raw) * pow(norm, stick_curve)


func _shape_trigger(raw: float) -> float:
	if raw <= trigger_deadzone:
		return 0.0
	return clampf((raw - trigger_deadzone) / maxf(0.01, 1.0 - trigger_deadzone), 0.0, 1.0)
