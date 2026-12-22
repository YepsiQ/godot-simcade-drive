# Vehicle Setup & Tuning Guide

This guide explains how to create a new vehicle, wire visuals to `SimcadeBody`, tune handling in the Godot Inspector, and configure multi-surface interaction.

---

## 1. Quick Start Scene Setup

1. Create a `StaticBody3D` floor on collision layer `1`.
2. Add a `SimcadeBody` node (or attach `res://addons/simcade_drive/simcade_body.gd` to a `RigidBody3D`).
3. Position `SimcadeBody` at `y = profile.front_wheel_radius_m` (default `0.34 m`) above the floor, facing local **`-Z`** (`+Y` up, `+X` right).
4. Assign a `VehicleProfile` resource (create one in the Inspector or load `demo/profiles/fwd.tres`, `rwd.tres`, or `awd.tres`).
5. Feed inputs each physics frame via `car.controls` (or use `SimcadeInputCollector`).
6. Sync your 3D car mesh and wheels in `_process(delta)` using `car.get_global_transform_interpolated()` and `car.telemetry`.

See [`examples/minimal_vehicle.tscn`](../examples/minimal_vehicle.tscn) and [`examples/minimal_vehicle.gd`](../examples/minimal_vehicle.gd) for a complete ~50-line working scene.

---

## 2. Creating a Custom `VehicleProfile`

In the Godot Inspector, create a new **`VehicleProfile`** resource (`.tres`). You can start with just the **Core Specs** group and leave all modular sub-resources unset—sensible defaults are compiled automatically.

### Core Specs
| Parameter | Typical Range | Effect |
| --- | --- | --- |
| `mass_kg` | `850 – 2200` | Vehicle curb mass; springs and dampers auto-scale to preserve natural frequencies. |
| `drive_type` | `FWD / RWD / AWD` | Driven axle layout. |
| `front_split` | `0.25 – 0.50` | Front-axle torque fraction when `drive_type == AWD`. |
| `power_hp` | `90 – 900` | Peak engine power in mechanical horsepower. |
| `top_speed_kmh` | `160 – 380` | Target top speed; auto-derives aero drag when `drag_coefficient == 0.0`. |
| `grip` | `0.95 – 1.45` | Base tire friction coefficient multiplier. |
| `balance` | `0.35 – 0.70` | Higher shifts lateral grip bias toward the front axle (sharper turn-in / looser rear). |
| `stability` | `0.55 – 0.90` | Increases post-peak grip retention and slip falloff width. |
| `responsiveness` | `0.50 – 0.90` | Sharpens steering turn-in and default redline scaling. |
| `drift_ability` | `0.40 – 0.95` | Raises differential torque bias ratio (TBR). |
| `downforce_kg_at_200` | `0 – 250` | Aerodynamic downforce (kg-equivalent at 200 km/h), scales quadratically with speed. |

### Dimensions & Chassis
Match these to your 3D car model so the auto-generated bevelled convex hull and wheel probes align accurately:
- `wheelbase_m`, `front_track_m`, `rear_track_m`
- `front_wheel_radius_m`, `rear_wheel_radius_m`
- `front_weight_distribution` (e.g. `0.59` for FWD hatchbacks, `0.51` for balanced RWD coupes, `0.54` for AWD GTs)
- `cg_height_m` (lower reduces body roll and rollover tendency; `0.34–0.46 m` works well)
- `hull_size_m` (`Vector3(width, height, length)`)
- `custom_inertia` (leave at `Vector3.ZERO` to let Jolt calculate inertia from the convex hull)

### Drivetrain & Brakes
- Leave `gear_ratios` empty for automatic 6-speed ratios scaled to `top_speed_kmh`, or supply exact mechanical ratios (e.g. `[3.48, 2.24, 1.58, 1.21, 0.98, 0.81]`) together with `final_drive` and `redline_rpm`.
- Tune `brake_strength` (`0.85–1.00`) and `brake_bias_front` (`0.58–0.68`).

---

## 3. Modular Tuning Sub-Resources

Assign any of these optional `Resource`s on `VehicleProfile` for fine control in the Inspector:

- **`SimcadeSuspensionTuning` (`profile.suspension`):**
  - Switch between `ContactMode.PATCH` (5-ray curved tread footprint, default) and `ContactMode.SPHERE` (v1.0 sphere cast).
  - Tune `front_frequency_hz`, `rear_frequency_hz`, `travel_m`, 4-rate digressive damper ratios (`bump_low_ratio`, `bump_high_ratio`, `rebound_low_ratio`, `rebound_high_ratio`), `bumpstop_start`, `bumpstop_gain`, and `front_anti_roll` / `rear_anti_roll`.
- **`SimcadeHandlingTuning` (`profile.handling`):**
  - Tune keyboard `rise` / `unwind` rates, `speed_gain`, `front_grip`, `rear_grip`, `peak_deg`, `slide`, and `falloff_deg`.
- **`SimcadeDriftTuning` (`profile.drift`):**
  - Tune `hand_force`, `power_share`, `slide_grip`, `recovery` (rear scrub recovery time constant), `rack_gain` (extra manual countersteer lock), and `transition`.
- **`SimcadePowertrainTuning` (`profile.powertrain`):**
  - Tune `midrange`, `response` (throttle lag), `engine_brake`, `rolling`, `air_drag`, `shift_time`, `differential` locking, `gear_hold`, and `scrub_relief`.
- **`AdvancedOverrides` (`profile.advanced`):**
  - Tune `CollisionGuard` wall friction, restitution, oblique speed loss, post-impact yaw stabilization, and post-impact torque recovery.

---

## 4. Built-in Live Feel Presets

Three calibrated feel presets can be swapped at runtime without resetting vehicle speed or position:

```gdscript
car.apply_feel_preset(SimcadeHandlingTuning.FeelPreset.BALANCED)
car.apply_feel_preset(SimcadeHandlingTuning.FeelPreset.AGILE)
car.apply_feel_preset(SimcadeHandlingTuning.FeelPreset.SMOOTH)
```

Or build a modified profile resource up front:

```gdscript
var agile_profile := my_profile.with_feel_preset(SimcadeHandlingTuning.FeelPreset.AGILE)
car.switch_profile(agile_profile, spawn_transform)
```

- **Balanced:** Crisp turn-in with predictable rear progression (default).
- **Agile:** Faster keyboard rise/unwind, higher front bite, quicker direction changes.
- **Smooth:** Gentler steering ramps, lower engine braking and drag for longer coasting and relaxed transitions.

---

## 5. Connecting Visuals & Wheels

Always disable physics interpolation on your visual wrapper node (`physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF`) and drive it from `car.get_global_transform_interpolated()` in `_process(delta)`:

```gdscript
func _process(delta: float) -> void:
	var frame := car.get_global_transform_interpolated()
	visual_root.global_transform = frame

	var t := Engine.get_physics_interpolation_fraction()
	for i in 4:
		var w := car.telemetry.wheels[i]
		var comp := lerpf(w.previous_compression, w.compression_m, t)
		var travel := comp - car.get_suspension_droop(i < 2)
		wheel_nodes[i].position = w.hub + Vector3.UP * travel
		wheel_nodes[i].rotation = Vector3(
			lerp_angle(w.previous_spin, w.spin_rad, t),
			lerpf(w.previous_steer, w.steer_rad, t),
			0.0
		)
```

For rich secondary body roll, brake dive, squat, bump heave, and wheel-arch clearance clamping, drive your sprung body mesh with `SimcadeBodyMotion` (see `demo/studio_car.gd`).

---

## 6. Multi-Surface Interaction

Bind a `SimcadeSurfaceSampler` (or your own per-wheel callback) to `car.surface_response`:

```gdscript
var sampler := SimcadeSurfaceSampler.new()
sampler.add_zone(Rect2(-20, -120, 40, 80), SimcadeSurface.wet_asphalt(), 10)
sampler.add_zone(Rect2(-20, -200, 40, 80), SimcadeSurface.gravel(), 10)
car.surface_response = sampler.apply_to_wheel
```

Built-in presets: `SimcadeSurface.asphalt()`, `wet_asphalt()`, `gravel()`, `mud()`, and `ice()`.
