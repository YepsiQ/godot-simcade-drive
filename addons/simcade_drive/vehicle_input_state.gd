class_name VehicleInputState
extends RefCounted
## Normalized driver input command consumed each physics tick by [SimcadeBody].
##
## The physics core never reads Godot's global [Input] singleton directly;
## supply values here from your own input layer, AI driver, or
## [SimcadeInputCollector].

enum Device {
	KEYBOARD,
	GAMEPAD,
	WHEEL,
	OTHER,
}

## Steering command in [-1.0, 1.0] (-1.0 = full left, +1.0 = full right).
var steer: float = 0.0
## Accelerator pedal in [0.0, 1.0].
var throttle: float = 0.0
## Service brake pedal in [0.0, 1.0].
var brake: float = 0.0
## Handbrake lever in [0.0, 1.0]. Locks only the rear axle.
var handbrake: float = 0.0
## Direction request: -1 = reverse, 0 = keep current direction, +1 = forward.
var shift_request: int = 0
## Reserved hook for external boost/nitro systems in [0.0, 1.0].
var external_boost: float = 0.0
## Input device type. KEYBOARD applies the progressive steering ramp;
## GAMEPAD and WHEEL feed analog steering directly into the speed-limited rack.
var device_type: Device = Device.KEYBOARD
