# Installation & Modular Setup

You can use **SimcadeDrive Complete Vehicle Framework** in two ways:
1. **Standalone Core Physics** (`addons/simcade_drive/` only — ~120 KiB, zero dependencies)
2. **Modular Full Framework** (any combination of the 6 addons under `addons/`)

---

## Requirements

- **Godot Engine:**
  - **Godot 4.8+** recommended for the complete 6-module framework (includes the `volume48` `Texture3DRD` fix for `simcade_destruction`).
  - **Godot 4.7.2+** supported for standalone `addons/simcade_drive/`, `addons/simcade_audio/`, `addons/simcade_mods/`, and `addons/simcade_materials/standalone/`.
- **Physics Engine:** **Jolt Physics 3D** (`physics/3d/physics_engine = "Jolt Physics"`).
- **Physics Tick Rate:** `120 Hz` (`physics/common/physics_ticks_per_second = 120`) + Physics Interpolation enabled (`physics/common/physics_interpolation = true`).
- **Renderer:** **Forward+ (Vulkan)** required when using `addons/simcade_destruction/` or `addons/simcade_dirt/` (Vulkan compute shaders & `RenderingDevice` textures).

---

## Option A: Install Standalone Physics Only (`addons/simcade_drive/`)

1. Copy `addons/simcade_drive/` into your project's `res://addons/simcade_drive/` folder.
2. In **Project → Project Settings → General**:
   - **Physics → 3D → Physics Engine:** `Jolt Physics`
   - **Physics → Common → Physics Ticks per Second:** `120`
   - **Physics → Common → Physics Interpolation:** `On`
3. In **Project → Project Settings → Plugins**, enable **SimcadeDrive** *(optional — all scripts load directly via `class_name` or `preload`)*.
4. Spawn a `SimcadeBody` at `y = profile.front_wheel_radius_m` above a `StaticBody3D` road on **collision layer 1**. See [`examples/minimal_vehicle.gd`](../examples/minimal_vehicle.gd).

---

## Option B: Install the Complete 6-Module Framework

1. Copy the addons you need into `res://addons/`:
   - `addons/simcade_drive/` — Core 120 Hz Jolt physics *(required base)*
   - `addons/simcade_audio/` — MIT VNS engine & exhaust audio *(optional, standalone)*
   - `addons/simcade_mods/` — Exclusive body-kit slot controllers *(optional, standalone)*
   - `addons/simcade_materials/` — Automotive clearcoat paint, glass, carbon, rain film *(optional)*
   - `addons/simcade_dirt/` — Real GPU deformable mud/dirt terrain, ruts, spray & dynamic mud coat *(requires `simcade_drive`)*
   - `addons/simcade_destruction/` — GPU 3D dent field, panel detachment, glass fracture, mechanical damage & CC0 crash audio *(requires `simcade_drive`, `simcade_mods`, `simcade_materials`, `simcade_dirt`)*
2. Configure **Project Settings**:
   - **Physics → 3D → Physics Engine:** `Jolt Physics`
   - **Physics → Common → Physics Ticks per Second:** `120`
   - **Physics → Common → Physics Interpolation:** `On`
   - **Audio → Buses → Default Bus Layout:** `res://addons/simcade_audio/default_bus_layout.tres` *(required if using `simcade_audio`)*
   - **Renderer:** `Forward+`
3. Check the complete reference wiring in [`demo/framework_vehicle.gd`](../demo/framework_vehicle.gd) and [`demo/proving_ground_world.gd`](../demo/proving_ground_world.gd).

---

## Collision Layers Convention

| Layer | Bit | Used By |
|---|---|---|
| Layer 1 | `1` | Static drivable roads, ground catch floors, static walls |
| Layer 2 | `2` | Vehicle `SimcadeBody` / `ImpactBody` hulls |
| Layer 3 | `4` | Detached non-blocking lightweight debris (ignored by car hulls) |
| Layer 4 | `8` | Breakable environment props (`BreakableObject` street furniture) |
| Layer 5 | `16` | Camera obstacle sweep & physical debris/road ground contacts |

---

## Running the Built-In Automated Tests

```bash
# Headless 120 Hz core physics validation (4 test suites)
godot --headless --path . --script res://tests/test_core_physics.gd
godot --headless --path . --script res://tests/test_drivetrain_and_drift.gd
godot --headless --path . --script res://tests/test_collision_and_rollover.gd
godot --headless --path . --script res://tests/test_surfaces_input_compat.gd

# Full 6-module Vulkan Forward+ integration check
godot --path . --resolution 1280x720 -- --verify
```
