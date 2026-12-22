# API Reference — SimcadeDrive Complete Vehicle Framework

Concise reference of public classes, methods, signals, and telemetry contracts across all 6 addons.

---

## 1. `addons/simcade_drive/`

### `SimcadeBody` (`extends RigidBody3D`)
- **Exports:** `profile: VehicleProfile`
- **Public Properties:**
  - `controls: VehicleInputState` (`throttle`, `brake`, `steer`, `handbrake`, `shift_request`, `device_type`)
  - `telemetry: VehicleTelemetry` (live speed, forward/side/ground m/s, gear, RPM, sync RPM, engine load, steering, drift state, body slip deg, 4× `Wheel` sub-structs)
  - `terrain_contact: Callable` — `func(wheel_idx: int, wheel: VehicleTelemetry.Wheel, state: PhysicsDirectBodyState3D) -> bool`
  - `surface_response: Callable` — `func(wheel: VehicleTelemetry.Wheel) -> void`
  - `manual_transmission: bool`
- **Methods:**
  - `switch_profile(next: VehicleProfile, spawn: Transform3D) -> void`
  - `apply_feel_preset(preset: SimcadeHandlingTuning.FeelPreset) -> void`
  - `set_contact_mode(mode: SimcadeSuspensionTuning.ContactMode) -> void`
  - `request_shift(delta: int) -> void` (`+1` upshift, `-1` downshift)
  - `reset_to(pose: Transform3D) -> void`
  - `get_suspension() -> SimcadeSuspension`
  - `get_compiled_config() -> ProfileCompiler`
  - `get_suspension_droop(front: bool) -> float` / `get_suspension_max_travel() -> float`
- **Signals:** `impact_occurred(impact)`, `gear_changed(gear: int)`, `drift_state_changed(mode: VehicleTelemetry.Drift)`

### `SimcadeChaseCamera` (`extends Node`)
- **Views:** `ViewMode.CHASE_FAR`, `CHASE_NEAR`, `HOOD`, `ORBIT_LOW`
- **Methods:** `follow(dt, camera, body, orbiting)`, `cycle_view()`, `get_view_name()`, `orbit_mouse(delta)`, `set_orbit(yaw_rad, pitch_rad)`, `recenter_orbit()`, `teleport(keep_orbit = false)`, `on_impact(hit)`

### `SimcadeBodyMotion` (`extends RefCounted`)
- **Methods:** `configure_from_dimensions(wheelbase_m, track_m, mass_kg, front_hz)`, `step(dt, accel, stroke, steer, braking, contacts) -> Vector3`, `reset()`

### `SimcadeInputCollector` (`extends RefCounted`)
- **Methods:** `sample(dt: float, body: SimcadeBody) -> void` (handles Keyboard + Gamepad, auto-reverse hold, and analog steering)

### `SimcadeSurface` & `SimcadeSurfaceSampler`
- Lightweight built-in surface presets (`asphalt()`, `wet_asphalt()`, `gravel()`, `mud()`, `ice()`) for projects not using full GPU `simcade_dirt`.

---

## 2. `addons/simcade_destruction/`

### `Car` (`addons/simcade_destruction/car.gd`)
- **Properties:** `body: ImpactBody`, `field: DentField`, `structure: FrontStructure`, `kit: BodyKit`, `surfaces: MaterialDamage`, `wheels: WheelDamage`, `slot: FrontBumperSlotController`, `bumper`, `hood`, `contact_events: int`
- **Methods:**
  - `build(scene: Node3D, spec: Dictionary, use_mod: bool, skin: SkinBinder, modern := true, full := true) -> bool`
  - `tick(dt: float, settings: Car.Settings) -> void`
  - `apply_contact(hit: ImpactBody.Hit, config: Car.Settings) -> void`
  - `get_motor_audio_telemetry() -> Dictionary` — returns the 7-key mechanical health contract:
    ```gdscript
    {
        "EngineHealth": float,         # 0.0..1.0
        "CoolingHealth": float,        # 0.0..1.0
        "TransmissionHealth": float,   # 0.0..1.0
        "EngineTemperature": float,    # deg C (82..138)
        "MisfireIntensity": float,     # 0.0..1.0
        "EngineStalled": bool,
        "DrivetrainEfficiency": float, # 0.0..1.0
    }
    ```
  - `repair() -> void` — clears 3D dent field, wear atlas, glass fractures, mechanical faults, and reattaches all panels.
  - `ready_fields() -> bool` / `failed_fields() -> bool`

### `DamageState` (`addons/simcade_destruction/runtime08/damage_state.gd`)
- `await export_damage(car) -> PackedByteArray` — serializes GPU 3D dent logs, wear, panel states, and mechanical health.
- `DamageState.unpack(packet: PackedByteArray) -> Dictionary`
- `DamageState.restore_damage(car, data: Dictionary, settings) -> bool`

### `CollisionSound` (`addons/simcade_destruction/collision_sound.gd`)
- `setup(settings) -> bool` — loads the 36 CC0 WAV clips across 10 families (`body`, `crush`, `plastic`, `glass`, `wood`, `rail`, `stone`, `drop`, `drag`, `rim`).
- `tick(dt: float)`, `car_contact(body, hit, depth)`, `fracture(pos, energy, lens)`, `environment(kind, pos, speed, kg, ratio)`, `slide(owner, pos, speed, kg, rubber)`

---

## 3. `addons/simcade_dirt/`

### `DirtRuntime` (`addons/simcade_dirt/runtime/dirt_runtime.gd`)
- `start(area: Region, config: Settings) -> Error` — initializes tiled Vulkan heightfield + tread compute pipeline.
- `is_ready() -> bool`
- `bind_simcade(body: SimcadeBody) -> void` / `unbind_simcade() -> void`
- `attach_coat(shell: Node3D, pivots: Array[Node3D], radii: Vector4, atlas: Texture2D) -> void` / `detach_vehicle() -> void`
- `set_surface(index: int) -> void` (`0 = Dry Dirt`, `1 = Damp Soil`, `2 = Deep Mud`)
- `set_weather(rain: float, wetness: float, puddles: float) -> void`
- `step(dt: float, frame: WheelFrame, preview := -1) -> void`
- `render(dt: float, jets: PackedVector4Array, angles: Vector4, source: int) -> void`
- `sample(p: Vector2) -> Dictionary` — returns `height_m`, `rut_m`, `firmness`, `compaction`, `wetness`, `normal`, `physics`.
- `teleport(destination: Vector3) -> void` / `close() -> void`

### `VehicleCoat` (`addons/simcade_dirt/contamination/vehicle_coat.gd`)
- `clean() -> void` — washes all accumulated mud, dust, and water film from the vehicle.
- `toggle() -> void`, `adjust(delta_pct: int) -> void`, `set_mud_material(roughness, bump, wetness) -> void`

---

## 4. `addons/simcade_audio/`

### `VnsEngineSynthesizer` (`extends Node`)
- `load_profile(profile: EngineAudioProfile) -> void`
- `step_audio(dt, physical_rpm, throttle, engine_load, gear, manual_dyno_direct = false, sync_rpm = -1.0) -> void`
- `set_engine_layer_gain(g: float)` / `set_exhaust_layer_gain(g: float)` / `set_events_gain(g: float)` / `set_master_gain(g: float)`
- `get_telemetry_dict() -> Dictionary`
- **Public sub-objects:** `bridge: VnsDrivetrainBridge`, `mod_state: AudioModState` (`exhaust_type`, `muffler_level`, `engine_damage_level`, `rev_limiter_bump_rpm`)

### `EngineAudioProfile` (`extends Resource`)
- `static load_from_json(json_path: String) -> EngineAudioProfile` (supports `res://` and absolute paths).

---

## 5. `addons/simcade_mods/`

### `FrontBumperSlotController` & `ModularSlotController` (`extends RefCounted`)
- `setup(...) -> void` — registers stock node, unmounts it cleanly into off-tree inventory.
- `register_mod_variant(...) -> void` — registers aftermarket GLB part carrying its canonical local pivot.
- `equip_variant(idx: int) -> void` — unmounts all inactive variants and mounts strictly one active assembly.
- `set_detached(detached: bool) -> void` — detaches active part without resurrecting stock geometry.
- `audit_destruction_contract() -> Dictionary` / `audit_contract() -> Dictionary` — returns `{passed, pivot_err_mm, stock_in_tree, ...}`.
- `free_offtree_nodes() -> void`

---

## 6. `addons/simcade_materials/`

### `AutomotiveMaterialController` (`extends RefCounted`)
- `PRESETS` — 8 built-in finishes (`Emerald Metallic`, `Crimson Pearl`, `Midnight Sapphire`, `Sunset Copper`, `Liquid Silver`, `Solar Gold`, `Stealth Matte`, `Ultraviolet Pearl`).
- `attach_vehicle(shell: Node3D, initial_preset := -1) -> void`
- `apply_preset(index: int) -> Dictionary` / `cycle_preset(delta := 1) -> Dictionary` / `get_active_preset() -> Dictionary`
- `set_rain(intensity: float) -> void` / `toggle_rain() -> bool`
- `step(dt: float, speed_kmh: float, parallel := false) -> void`
