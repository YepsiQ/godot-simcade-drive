# API Reference

All public classes in `addons/simcade_drive/` are statically typed GDScript classes with `class_name` declarations and relative preloads.

---

## `SimcadeBody` (`addons/simcade_drive/simcade_body.gd`)

Extends `RigidBody3D`. Core 120 Hz vehicle rigid body.

### Exports & Properties
| Member | Type | Description |
| --- | --- | --- |
| `profile` | `VehicleProfile` | Active vehicle specification resource. |
| `controls` | `VehicleInputState` | Normalized driver inputs consumed every physics tick. |
| `telemetry` | `VehicleTelemetry` | Live physics snapshot written every physics tick. |
| `manual_transmission` | `bool` | Enables manual forward shifting via `request_shift()`. |
| `terrain_contact` | `Callable` | Optional full per-wheel ground provider: `func(idx: int, wheel: VehicleTelemetry.Wheel, state: PhysicsDirectBodyState3D) -> bool`. |
| `surface_response` | `Callable` | Optional lightweight surface modifier: `func(wheel: VehicleTelemetry.Wheel) -> void`. |

### Signals
| Signal | Signature | Description |
| --- | --- | --- |
| `impact_occurred` | `(impact: CollisionGuard.Impact)` | Emitted once per discrete barrier or dynamic-body impact. |
| `gear_changed` | `(gear: int)` | Emitted whenever `telemetry.gear` changes (`-1` = R, `1..N` = forward). |
| `drift_state_changed` | `(mode: VehicleTelemetry.Drift)` | Emitted when `telemetry.drift_state` transitions. |

### Methods
| Method | Description |
| --- | --- |
| `switch_profile(next: VehicleProfile, spawn: Transform3D) -> void` | Swaps profile, rebuilds mass/COM/inertia/hull/probes, and resets to `spawn`. |
| `reset_to(pose: Transform3D) -> void` | Safely teleports vehicle on next physics step, clearing velocities, history, and interpolation. |
| `apply_feel_preset(preset: SimcadeHandlingTuning.FeelPreset) -> void` | Applies `BALANCED`, `AGILE`, or `SMOOTH` live without resetting speed or position. |
| `set_contact_mode(mode: SimcadeSuspensionTuning.ContactMode) -> void` | Switches live between `PATCH` (5-ray) and `SPHERE` contact probes. |
| `request_shift(delta: int) -> void` | Requests `+1` upshift or `-1` downshift when `manual_transmission == true`. |
| `get_suspension_droop(front: bool) -> float` | Static equilibrium suspension compression (m) for front or rear axle. |
| `get_suspension_max_travel() -> float` | Maximum suspension compression travel (m). |
| `get_compiled_config() -> ProfileCompiler` | Active compiled physics config for live inspection or tuning. |
| `get_suspension() -> SimcadeSuspension` | Active suspension solver instance. |

---

## `VehicleInputState` (`addons/simcade_drive/vehicle_input_state.gd`)

- `enum Device { KEYBOARD, GAMEPAD, WHEEL, OTHER }`
- `steer: float` (`-1.0` left .. `+1.0` right)
- `throttle: float` (`0.0 .. 1.0`)
- `brake: float` (`0.0 .. 1.0`)
- `handbrake: float` (`0.0 .. 1.0`, rear axle only)
- `shift_request: int` (`-1` reverse, `0` hold current direction, `+1` forward)
- `external_boost: float` (`0.0 .. 1.0`, reserved hook)
- `device_type: Device` (`KEYBOARD` applies digital ramp; `GAMEPAD`/`WHEEL` apply direct analog steering)

---

## `VehicleTelemetry` (`addons/simcade_drive/vehicle_telemetry.gd`)

- `enum Drift { GRIP, DRIFT_ENTRY, DRIFT_HOLD, RECOVER }`
- `wheels: Array[Wheel]` — 4 corners (`0=FL`, `1=FR`, `2=RL`, `3=RR`), each exposing:
  - `radius`, `hub`, `grounded`, `point`, `normal`
  - `compression_m`, `previous_compression`, `support_n`, `load_n`, `drive_n`, `force_n`
  - `slip_angle`, `slip_ratio`, `rolling_slip`, `rear_scrub`, `lateral_grip`
  - `steer_rad`, `previous_steer`, `spin_rad`, `previous_spin`, `spin_rate`
  - `grip_scale`, `soil_drag`, `soil_softness`, `soil_spin_mps`, `resistance_n`, `surface_name`
- Vehicle-level fields:
  - `speed_kmh`, `forward_mps`, `side_mps`, `ground_mps`
  - `gear`, `rpm`, `sync_rpm`, `engine_load`, `hold_active`, `burnout`, `wheelspin_active`
  - `drift_state`, `rear_slip`, `lock_amount`, `drift_factor`, `body_slip_deg`
  - `steering`, `braking`, `recovery_left`, `pose: VisualChassisSolver.VisualChassisPose`

---

## `CollisionGuard.Impact` (`addons/simcade_drive/collision_guard.gd`)

- `enum Zone { SCRAPE, OBLIQUE, FRONTAL, VEHICLE }`
- `zone: Zone`
- `normal: Vector3` (world-space contact normal)
- `angle_deg: float` (wall impact angle measured from barrier tangent)
- `speed_before: float`, `speed_after: float` (planar speeds in m/s)
- `delta_v: Vector3` (world-space velocity delta in m/s)
- `hard: bool` (`true` on hard oblique/frontal/vehicle hits with `|delta_v| >= 8.0 m/s`)

---

## Optional Companion Modules

### `SimcadeChaseCamera` (`addons/simcade_drive/camera/simcade_chase_camera.gd`)
Extends `Node`.
- `enum ViewMode { CHASE_FAR, CHASE_NEAR, HOOD, ORBIT_LOW }`
- `follow(dt: float, camera: Camera3D, body: SimcadeBody, orbiting: bool = false) -> void`
- `on_impact(hit: CollisionGuard.Impact) -> void`
- `cycle_view() -> ViewMode`, `orbit_mouse(delta: Vector2) -> void`, `recenter_orbit() -> void`, `teleport() -> void`
- Inspector groups: **Follow Arm**, **Speed Presentation** (`base_fov`, `fov_gain`, `accel_pull_m`, `brake_push_m`, `comfort_mode`), **Vibration & Impact**.

### `SimcadeBodyMotion` (`addons/simcade_drive/presentation/simcade_body_motion.gd`)
Extends `RefCounted`.
- `configure_from_dimensions(wheelbase_m: float, track_m: float, mass_kg: float, front_hz: float = 1.80) -> void`
- `step(dt: float, accel: Vector3, stroke: Vector4, steer: float, braking: bool, contacts: int) -> Vector3` (returns `Vector3(pitch_rad, roll_rad, heave_m)`)
- `reset() -> void`

### `SimcadeInputCollector` (`addons/simcade_drive/input/simcade_input_collector.gd`)
Extends `RefCounted`.
- `handle_input_event(event: InputEvent, body: SimcadeBody = null) -> void`
- `poll(dt: float, body: SimcadeBody) -> void`
- `reset() -> void`
- Configurable properties: `joypad_device`, `stick_deadzone`, `stick_curve`, `trigger_deadzone`, `reverse_hold_seconds`, `active_device`.

### `SimcadeSurface` & `SimcadeSurfaceSampler` (`addons/simcade_drive/surface/`)
- Presets: `SimcadeSurface.asphalt()`, `wet_asphalt()`, `gravel()`, `mud()`, `ice()`.
- `SimcadeSurfaceSampler.add_zone(xz_rect: Rect2, surface: SimcadeSurface, priority: int = 0)`
- `SimcadeSurfaceSampler.sample_at(world_pos: Vector3) -> SimcadeSurface`
- `SimcadeSurfaceSampler.apply_to_wheel(wheel: VehicleTelemetry.Wheel)` (binds directly to `SimcadeBody.surface_response`).
