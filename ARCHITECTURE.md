# SimcadeDrive — Architecture & Physics Reference (v2.0)

**License:** MIT  
**Target Engine:** Godot 4.7+ (verified on Godot 4.7.2-stable and Godot 4.8-stable, built-in Jolt Physics 3D)  
**Language:** Statically typed GDScript (`addons/simcade_drive/`)

---

## 1. Design Identity & Core Principles

SimcadeDrive is a **zero-dependency** simcade vehicle physics core designed to feel responsive on digital keyboards out of the box while scaling naturally to analog gamepads and steering wheels.

- **Authentic Cornering & Weight Transfer:** Entering a corner too fast pushes mass wide; trail braking, throttle modulation, and clean lines are rewarded over rails-style arcade steering.
- **Alive Suspension & Readable Body Motion:** The rigid body stays stable and predictable while the 5-ray digressive suspension and decoupled visual body solver convey brake dive, acceleration squat, corner roll, kerb impacts, and jumps.
- **Controlled Collision Response (`CollisionGuard`):** Wall scrapes preserve momentum and align cleanly, oblique hits shed energy with a heavy feel, and head-on impacts stop squarely without pinball launches—while preserving genuine mass ratios against dynamic `RigidBody3D` targets.
- **Zero Core Dependencies:** Core scripts in `addons/simcade_drive/` never reference `Input`, `Camera3D`, `AudioStreamPlayer3D`, `GPUParticles3D`, or `MeshInstance3D`. Optional presentation, camera, surface, and input modules live in cleanly separated subfolders.

---

## 2. Rigid Body, Timing & Jolt Physics Settings

Godot's built-in `VehicleBody3D` / `VehicleWheel3D` nodes are not used.

- **Physics Body (`SimcadeBody`):** Dynamic `RigidBody3D` with `custom_integrator = false`, `continuous_cd = true`, `can_sleep = false`, `center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM`, `linear_damp = 0.0`, `angular_damp = 0.0`.
- **Simulation Cadence:** `physics_ticks_per_second = 120` (dt = 8.33 ms) with **Physics Interpolation ON** (`physics_jitter_fix = 0.0`). Cameras and visuals read `get_global_transform_interpolated()`, and teleports call `reset_physics_interpolation()`.
- **Recommended Jolt Settings:**
  - `physics/3d/physics_engine = "Jolt Physics"`
  - `physics/jolt_physics_3d/simulation/use_enhanced_internal_edge_removal = true`
  - `physics/jolt_physics_3d/queries/use_enhanced_internal_edge_removal = true`
  - `physics/jolt_physics_3d/motion_queries/use_enhanced_internal_edge_removal = true`
  - `physics/jolt_physics_3d/simulation/velocity_steps = 10`, `position_steps = 4`
- **Collision Hull:** Single bevelled `ConvexPolygonShape3D` with 20° lower bumper bevels and rounded corners, `PhysicsMaterial(friction = 0.0, bounce = 0.0)` so wall friction is governed deterministically by `CollisionGuard`.
- **Track Topology:** Welded vertices under a single `StaticBody3D` allow Jolt's enhanced internal edge removal to eliminate ghost seam hits.

---

## 3. Suspension, Multi-Ray Contact & Surface Hooks

- **Five-Ray Tread Patch (`ContactMode.PATCH`, default):** Samples five rays arranged along a curved longitudinal tread footprint and gently crowned lateral shoulders. The highest valid support carries the wheel while incident normals are blended across the footprint, avoiding single-ray snagging on kerbs and seams.
- **Legacy Sphere Cast (`ContactMode.SPHERE`):** Preserves the `v1.0` single `SphereShape3D` `ShapeCast3D` probe (radius 0.85 × wheel radius) for backwards compatibility or lightweight AI/traffic LOD.
- **Normal Slope Filter:** Contacts with `normal.dot(up) < cos(45°)` are rejected so walls cannot trigger vertical spring kicks.
- **Frequency-Based 4-Rate Digressive Suspension:**
  - Wheel spring rates are derived automatically from axle mass share (`front_weight_distribution`) and natural frequencies (`front_frequency_hz`, `rear_frequency_hz`), guaranteeing exact static equilibrium at ride height.
  - Four damping ratios (`bump_low`, `bump_high`, `rebound_low`, `rebound_high`) join continuously at a `0.22 m/s` knee velocity so sharp kerbs are absorbed without floaty body motion.
  - Progressive quadratic bumpstop engages past `bumpstop_start` (default 74% travel) alongside rising compression damping.
  - Clamped equal-and-opposite axle anti-roll bars transfer roll load without pulling unloaded inside tires negative.
  - **Landing Damping:** Only genuine four-wheel airborne flight (`>= 50 ms`) followed by descent arms temporary extra compression damping for the first landing stroke.
- **External Terrain & Surface Hooks:**
  - `SimcadeBody.terrain_contact`: Optional per-wheel callback that can completely override ground contact (e.g., deformable terrain / heightfield systems).
  - `SimcadeBody.surface_response`: Lightweight per-wheel callback (`SimcadeSurfaceSampler`) modifying `grip_scale`, `soil_drag`, `soil_softness`, and `surface_name` after built-in contact queries.

---

## 4. Tire Model & Coupled 120 Hz Powertrain

- **Analytic C1 Slip Curve (`SimcadeTire.curve`):** Controlled by `peak_slip`, `peak_mu`, `slide_ratio`, and `falloff_width` with zero derivative at the peak for progressive, controllable breakaway.
- **Combined Superellipse & Load Sensitivity:** Longitudinal and lateral forces share a superellipse friction envelope (`p = 2.45`). Dynamic load sensitivity scales friction smoothly while clamping extreme unloaded spikes (`load_ratio >= 0.30`).
- **Implicit 120 Hz Driven-Wheel Inertia (`_drive_contact`):** Driven wheels balance engine drive demand against contact patch reaction using reflected wheel inertia (`I / r²`). Excess torque spins the rim smoothly instead of clipping away, feeding wheel speed directly back into engine RPM and slip ratios.
- **Yielding Surfaces:** Surfaces with `soil_drag > 0` dissipate rolling energy capped to remaining stopping impulse, while `soil_softness > 0` lets excess torque spin treads past peak traction on loose gravel or mud.
- **Drivetrain & Transmission (`SimcadePowertrain`):**
  - Supports `FWD`, `RWD`, and `AWD` (with configurable `front_split`) plus load- and speed-sensitive TBR axle differentials.
  - Automatic transmission includes slip/drift gear-hold (preventing false downshifts when sideways) and coasting downshift hysteresis (56% vs 76% cutoff on closed throttle).
  - Manual transmission (`manual_transmission = true`, `request_shift(+1/-1)`) with overspeed downshift guard and stall prevention at rest.
  - Standing burnout support on 2WD layouts (throttle + brake at low speed in 1st gear).

---

## 5. Steering Control & Skill-Based Drifting

- **Digital Keyboard Engineering (`DrivingControl`):** Progressive turn-in rate tapers toward full lock, unwinds rapidly on key release, and accelerates opposite-lock direction changes—while scaling grip-limited lock smoothly with speed.
- **Direct Analog Support:** Setting `controls.device_type = GAMEPAD` or `WHEEL` bypasses the digital keyboard ramp completely, feeding analog steering directly into the speed-sensitive steering rack.
- **Manual Countersteer Rack Budget (`SimcadeDriftTuning`):** As rear slip builds, extra steering lock opens *strictly in the direction the player is steering*. Neutral input always centers to zero; no artificial yaw torque or automatic countersteering is ever injected.
- **Progressive Rear Scrub Recovery:** Rear lateral grip recovers smoothly over `drift.recovery` seconds rather than snapping back in one physics tick, avoiding violent tank-slappers while rewarding clean throttle modulation.

---

## 6. CollisionGuard (`_integrate_forces`)

Evaluates horizontal contact normals against pre-step velocity:

1. **Glancing Scrape (`< 22°`):** Low restitution, controlled tangential wall friction, and gentle nose alignment toward the barrier tangent.
2. **Oblique Impact (`22°–58°`):** Controlled 30–50% planar speed loss, visual chassis jolt, immediate recovery downshift, and temporary low-RPM torque recovery window.
3. **Frontal Impact (`> 58°`):** Solid stop with minimal rebound, capped vertical pop (`<= 1.5 m/s`), and immediate recovery downshift.
4. **Dynamic Bodies (`Zone.VEHICLE`):** Preserves Jolt's real momentum transfer and mass ratios against unfrozen `RigidBody3D` vehicles/props (and anchored breakables tagged with metadata `"simcade_breakable"`).
5. **Tunable Rollover & Seam Guard:** Single-tick flat-ground seam spikes are filtered out, while tunable side-delta, one-sided trip-ramp, and tilted-landing thresholds allow authentic rollovers when exceeded.

---

## 7. Optional Decoupled Modules

Located in subfolders under `addons/simcade_drive/` so projects can adopt only what they need:

| Module | Class | Responsibility |
| --- | --- | --- |
| `camera/simcade_chase_camera.gd` | `SimcadeChaseCamera` | Horizon-locked chase arm, Far/Near/Hood/Low-Orbit views, obstacle sweep, speed FOV, accel pull / brake push, subtle speed vibration, mouse orbit, impact kick |
| `presentation/simcade_body_motion.gd` | `SimcadeBodyMotion` | Presentation-only sprung chassis roll, brake dive, squat, heave, and wheel-arch clearance clamping |
| `input/simcade_input_collector.gd` | `SimcadeInputCollector` | Auto-switching keyboard + gamepad adapter with analog stick curves, trigger deadzones, shoulder shifting, and reverse hold |
| `surface/simcade_surface.gd`, `simcade_surface_sampler.gd` | `SimcadeSurface`, `SimcadeSurfaceSampler` | Built-in Asphalt, Wet Asphalt, Gravel, Mud, and Ice surface presets + XZ zone sampling |
