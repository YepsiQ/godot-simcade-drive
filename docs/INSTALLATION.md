# Installation & Setup Guide

## Verified Godot Versions

SimcadeDrive **v2.0.0** is verified on:

- **Godot 4.8-stable** (`4.8.stable.official`) — Forward+ and headless 120 Hz physics test suite
- **Godot 4.7.2-stable** (`4.7.2.stable.official`) — Forward+ and headless 120 Hz physics test suite

The core physics addon (`addons/simcade_drive/`) has **zero renderer dependencies** and works identically across Forward+, Mobile, and Compatibility renderers. The included Proving Ground demo uses Forward+ on desktop (with Compatibility fallback on mobile).

---

## Option A: Install from Downloadable Addon Package

1. Download `simcadedrive-2.0.0-addon.zip` from the GitHub Releases page (or install from the Godot Asset Store).
2. Extract it into your Godot project root so that `addons/simcade_drive/plugin.cfg` exists.
3. Open your project in Godot 4.7+.

## Option B: Install from Source Repository

1. Clone or download `https://github.com/YepsiQ/godot-simcade-drive`.
2. Copy the `addons/simcade_drive/` directory into your project's `addons/` folder, keeping all subfolders intact.

---

## Required Project Settings

SimcadeDrive requires **Jolt Physics 3D**, **120 Hz physics ticks**, and **Physics Interpolation** for rock-solid tire stability and stutter-free camera motion:

1. Open **Project -> Project Settings -> Plugins** and enable **SimcadeDrive**.
2. Open **Project -> Project Settings** (enable **Advanced Settings**):
   - `physics/3d/physics_engine` = `"Jolt Physics"`
   - `physics/common/physics_ticks_per_second` = `120`
   - `physics/common/physics_interpolation` = `true`
   - `physics/common/physics_jitter_fix` = `0.0`
   - `physics/jolt_physics_3d/simulation/use_enhanced_internal_edge_removal` = `true`
   - `physics/jolt_physics_3d/queries/use_enhanced_internal_edge_removal` = `true`
   - `physics/jolt_physics_3d/motion_queries/use_enhanced_internal_edge_removal` = `true`
   - `physics/jolt_physics_3d/simulation/velocity_steps` = `10`
   - `physics/jolt_physics_3d/simulation/position_steps` = `4`
3. Restart the editor if prompted after changing the physics engine.
4. Run **Project -> Tools -> Check SimcadeDrive Setup** to confirm all required and recommended settings are active.

> **Note:** The editor plugin is only needed for the read-only setup checker. All runtime addon scripts use relative preloads and operate independently even if the editor plugin is disabled.

---

## Collision Layer Convention

- **Layer 1:** Static drivable ground, tracks, ramps, and walls (queried by suspension probes and `CollisionGuard`).
- **Layer 2:** Vehicles (`SimcadeBody`) and dynamic movable props (`RigidBody3D`). Vehicles automatically set `collision_layer = 2` and `collision_mask = 3` (collides with layers 1 and 2).
- **Layer 5 (mask bit `16`, optional):** Camera obstacle geometry if you enable `SimcadeChaseCamera.obstacle_mask`.

---

## Known Limitations

- **Four-Wheel Layout:** `SimcadeBody` is built specifically for 4-wheel passenger/motorsport vehicles (FL, FR, RL, RR). Motorcycles, trailers, and 6+ wheel vehicles are out of scope for v2.0.
- **No Built-in Audio or Particle Assets:** The core package intentionally ships without bundled engine audio banks or VFX shaders to stay lightweight, zero-dependency, and strictly MIT-licensed. Live telemetry (`rpm`, `sync_rpm`, `engine_load`, `gear`, per-wheel `slip_angle`, `slip_ratio`, `load_n`, `surface_name`) is exposed so you can drive any audio or VFX system.
- **Gamepad Testing Scope:** Gamepad axis/button mapping, deadzones, analog curves, and device auto-switching are verified via automated `InputEventJoypadMotion` / `InputEventJoypadButton` tests in Godot 4.7.2 and 4.8-stable; physical controller ergonomics across every OS/driver model should still be spot-checked for your target platform.
- **Seam-Free Meshes:** Jolt's enhanced internal edge removal operates on shared vertices within the same `StaticBody3D`. Avoid abutting separate floor `StaticBody3D` boxes without welded seams at high speed.
