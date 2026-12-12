class_name VehicleInputState
extends RefCounted

enum Device { KEYBOARD, GAMEPAD, WHEEL, OTHER }

var steer: float = 0.0 # -1 sol, +1 sağ
var throttle: float = 0.0
var brake: float = 0.0
var handbrake: float = 0.0
var shift_request: int = 0 # -1 geri, 0 mevcut yönü koru, +1 ileri
var external_boost: float = 0.0
var device_type: Device = Device.KEYBOARD
