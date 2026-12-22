# Changelog

All notable changes to **SimcadeDrive** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.0.0] - 2026-12-22

Major physics, modularity, and developer-experience release bringing the latest accepted SimcadeDrive handling, suspension, powertrain, surface, and camera architecture to the open-source repository while preserving backwards compatibility with `v1.0.0` integrations.

### Added
- **5-Ray Patch Contact & Digressive Suspension (`SimcadeSuspension`, `SimcadeSuspensionTuning`):**
  - Default five-ray curved tread footprint contact probe (`ContactMode.PATCH`) for smooth kerb, bump, and road-seam traversal alongside the legacy single-sphere `ContactMode.SPHERE` option.
  - 4-rate digressive dampers (`bump_low`, `bump_high`, `rebound_low`, `rebound_high`) blended across a 0.22 m/s knee velocity, progressive bumpstops, clamped equal-and-opposite anti-roll bars, and four-wheel-flight landing damping.
  - Custom per-wheel hooks: `SimcadeBody.terrain_contact` (full external contact override) and `SimcadeBody.surface_response` (lightweight surface modifier).
- **Coupled 120 Hz Powertrain (`SimcadePowertrain`, `SimcadePowertrainTuning`):**
  - Implicit 120 Hz driven-wheel rotational inertia (`_drive_contact`) coupling wheel speed, tire grip, and engine RPM.
  - Tunable torque curve midrange, throttle response smoothing, clutch shift ramps, handbrake clutch disengagement, automatic slip/drift gear-hold, coasting downshift hysteresis, standing burnout on 2WD layouts, and load/speed-sensitive axle differential locking.
  - Manual transmission support (`SimcadeBody.manual_transmission` and `SimcadeBody.request_shift(delta)`).
- **Calibrated Handling & Drift Controls (`SimcadeHandlingTuning`, `SimcadeDriftTuning`):**
  - Refined digital keyboard steering ramp with quick initial bite, progressive full-lock taper, fast centering, and opposite-lock transition boost.
  - Bounded manual countersteer rack budget that opens extra lock only in the direction the player steers (never crosses neutral, no artificial yaw torque or auto-countersteer).
  - Three built-in live feel presets (`Balanced`, `Agile`, `Smooth`) accessible via `SimcadeBody.apply_feel_preset(...)` or `VehicleProfile.with_feel_preset(...)`.
- **Optional Modular Subsystems (under `addons/simcade_drive/`):**
  - `camera/simcade_chase_camera.gd` (`SimcadeChaseCamera`) — horizon-locked filtered chase camera with Far/Near/Hood/Low-Orbit views, dynamic speed FOV, accel pull / brake push, obstacle sweep, mouse orbit with auto-recenter, speed vibration, comfort mode, and impact kick.
  - `presentation/simcade_body_motion.gd` (`SimcadeBodyMotion`) — presentation-only secondary sprung body motion (roll, brake dive, accel squat, bump heave, wheel-arch clearance clamping).
  - `input/simcade_input_collector.gd` (`SimcadeInputCollector`) — automatic keyboard and gamepad input adapter with analog stick deadzone/curve, analog triggers, shoulder manual shifting, and brake-to-reverse hold.
  - `surface/simcade_surface.gd` & `simcade_surface_sampler.gd` (`SimcadeSurface`, `SimcadeSurfaceSampler`) — built-in Dry Asphalt, Wet Asphalt, Gravel/Dirt, Deep Mud, and Low-Grip Ice presets with world-space zone sampling.
- **Expanded `VehicleProfile` Inspector Controls:**
  - Dimensions & chassis (`wheelbase_m`, `front_track_m`, `rear_track_m`, `front_wheel_radius_m`, `rear_wheel_radius_m`, `front_weight_distribution`, `cg_height_m`, `hull_size_m`, `custom_inertia`).
  - Drivetrain & brakes (`redline_rpm`, `gear_ratios`, `final_drive`, `max_steer_lock_deg`, `brake_strength`, `brake_bias_front`, `drag_coefficient`, `limit_top_gear_speed`).
  - Optional modular tuning sub-resources (`suspension`, `handling`, `drift`, `powertrain`, `advanced`).
- **Proving Ground Demo, Examples & Automated Tests:**
  - Standalone procedural 3D Proving Ground featuring a Handling Circuit, Multi-Surface Strip (Dry/Wet/Gravel/Mud/Ice), Suspension Course, Drift Arena, and CollisionGuard Park.
  - Three distinct procedural demo vehicles (`Compact FWD Hatch 135 HP`, `Sport RWD Coupe 340 HP`, `Apex AWD GT 620 HP`) with tire skid/loose-surface tracks and live English telemetry HUD.
  - Minimal integration examples in `examples/` and four headless Godot test suites in `tests/`.
  - Enhanced `Check SimcadeDrive Setup` editor tool validating Jolt enhanced internal edge removal settings.

### Changed
- `SimcadeBody.switch_profile(next, spawn)` now also rebuilds the collision hull, center of mass, inertia, and wheel probe positions when switching between vehicles with different physical dimensions.
- `CollisionGuard` now recognizes anchored dynamic breakables tagged with metadata `"simcade_breakable"` alongside unfrozen `RigidBody3D` bodies.
- Documentation, architecture notes, and demo HUD are now written in English.

### Backwards Compatibility & Migration from 1.0.0
- Existing `v1.0.0` script paths (`addons/simcade_drive/*.gd`), `class_name` declarations, signals (`impact_occurred`, `gear_changed`, `drift_state_changed`), `VehicleInputState`, `VehicleTelemetry`, and `v1.0.0` `.tres` `VehicleProfile` resources remain compatible without code changes.
- Because `v2.0.0` enables the upgraded 5-ray digressive suspension, coupled powertrain, and Balanced handling model by default, vehicle feel is sharper and more progressive than `v1.0.0`. Projects requiring exact `v1.0.0` curves can disable `handling.enabled`, `powertrain.enabled`, and `suspension.digressive_damping` and switch `suspension.contact_mode` to `SPHERE`.

## [1.0.0] - 2026-12-12

### Added
- Initial public MIT release of SimcadeDrive for Godot 4.7+ and Jolt Physics 3D.
- Core `SimcadeBody`, `VehicleProfile`, `AdvancedOverrides`, `ProfileCompiler`, `SimcadeSuspension` (sphere cast), `SimcadeTire`, `SimcadePowertrain`, `DrivingControl`, `CollisionGuard`, and `VisualChassisSolver`.
- Initial test pad demo with FWD, RWD, and AWD profiles, suspension strip, drift pad, and CollisionGuard barrier/rollover lanes.
- Read-only `Check SimcadeDrive Setup` editor plugin.
