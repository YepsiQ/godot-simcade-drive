class_name HermiteCurve
extends RefCounted

## 1:1 Unity AnimationCurve cubic Hermite evaluator + 256-sample baked lookup table,
## preserving exact ATG VehicleNoiseSynthesizer v1.9.3fix-2 curve shapes.

const BAKE_RESOLUTION := 256

var _keys: Array[Dictionary] = []
var _baked: PackedFloat32Array = PackedFloat32Array()

static func from_array(raw_keys: Array, fallback_val: float = 1.0) -> HermiteCurve:
	var c: HermiteCurve = load("res://addons/simcade_audio/hermite_curve.gd").new()
	for k in raw_keys:
		if typeof(k) == TYPE_DICTIONARY:
			c._keys.append({
				"t": float(k.get("t", 0.0)),
				"v": float(k.get("v", fallback_val)),
				"in": float(k.get("in", 0.0)),
				"out": float(k.get("out", 0.0)),
			})
	if c._keys.is_empty():
		c._keys.append({"t": 0.0, "v": fallback_val, "in": 0.0, "out": 0.0})
		c._keys.append({"t": 1.0, "v": fallback_val, "in": 0.0, "out": 0.0})
	c._keys.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
	c._bake()
	return c

func _bake() -> void:
	_baked.resize(BAKE_RESOLUTION)
	var step := 1.0 / float(BAKE_RESOLUTION - 1)
	for i in range(BAKE_RESOLUTION):
		_baked[i] = evaluate_exact(float(i) * step)

func evaluate_exact(t: float) -> float:
	if _keys.is_empty():
		return 0.0
	if _keys.size() == 1 or t <= float(_keys[0]["t"]):
		return float(_keys[0]["v"])
	var last := _keys.size() - 1
	if t >= float(_keys[last]["t"]):
		return float(_keys[last]["v"])

	var i := 0
	while i < last - 1 and t > float(_keys[i + 1]["t"]):
		i += 1
	var k0 := _keys[i]
	var k1 := _keys[i + 1]
	var dt := float(k1["t"]) - float(k0["t"])
	if dt <= 1e-6:
		return float(k0["v"])
	var u := (t - float(k0["t"])) / dt
	var u2 := u * u
	var u3 := u2 * u
	var h00 := 2.0 * u3 - 3.0 * u2 + 1.0
	var h10 := u3 - 2.0 * u2 + u
	var h01 := -2.0 * u3 + 3.0 * u2
	var h11 := u3 - u2
	return h00 * float(k0["v"]) + h10 * (float(k0["out"]) * dt) + h01 * float(k1["v"]) + h11 * (float(k1["in"]) * dt)

func sample_baked(t: float) -> float:
	var tc := clampf(t, 0.0, 1.0)
	var scaled := tc * float(BAKE_RESOLUTION - 1)
	var lo := int(scaled)
	var hi := lo + 1
	if hi >= BAKE_RESOLUTION:
		return _baked[BAKE_RESOLUTION - 1]
	return lerpf(_baked[lo], _baked[hi], scaled - float(lo))
