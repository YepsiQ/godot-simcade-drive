# SimcadeDrive

**Modular, zero-dependency 120 Hz simcade vehicle physics for Godot 4.7+ and Jolt Physics 3D.**

Drive a front-wheel-drive compact, a rear-wheel-drive sports coupe, or a 620 HP all-wheel-drive GT on one physics core. Written in statically typed GDScript with no C++ build step, no external libraries, no autoloads, and zero renderer lock-in.

![SimcadeDrive Proving Ground](docs/media/01_handling_circuit.png)

---

## Highlights (v2.0.0)

- **5-Ray Tread Patch & 4-Rate Digressive Suspension:** Each wheel queries a 5-ray curved tread footprint (`ContactMode.PATCH`, with legacy `ContactMode.SPHERE` preserved) for smooth kerb, bump, and seam traversal, paired with 4-rate digressive dampers (`bump_low/high`, `rebound_low/high`), progressive bumpstops, clamped anti-roll bars, and four-wheel-flight landing damping.
- **Coupled 120 Hz Powertrain:** Implicit driven-wheel rotational inertia links rim speed, tire contact grip, and engine RPM. Supports **FWD**, **RWD**, and **AWD** layouts, **Automatic** and **Manual** transmissions, drift/slip gear-hold, coasting downshift hysteresis, standing 2WD burnouts, and TBR axle differentials.
- **Keyboard-First, Gamepad-Ready:** Progressive asymmetric steering ramps make digital keyboard driving smooth up to 300+ km/h, while analog gamepads and wheels bypass the digital ramp directly via `SimcadeInputCollector`. Swap **Balanced**, **Agile**, and **Smooth** feel presets live without resetting the car.
- **Skill-Based Drifting (Zero Fake Forces):** No artificial yaw torque and no automatic countersteering. Rear slip opens extra countersteer rack travel *strictly in the direction you steer*, while progressive rear scrub recovery prevents violent snap-spins.
- **Multi-Surface Tire Interaction:** Built-in `SimcadeSurface` presets for **Dry Asphalt**, **Wet Asphalt**, **Gravel / Dirt**, **Deep Mud**, and **Low-Grip Ice**—scaling grip, yielding-surface rolling resistance, and loose-surface wheelspin.
- **CollisionGuard:** Distinguishes glancing scrapes (`< 22°`), oblique impacts (`22°–58°`), frontal stops (`> 58°`), and moving `RigidBody3D` targets—with tunable rollover thresholds, seam filtering, and automatic post-impact downshift recovery.
- **Optional Decoupled Modules:** Ready-to-use `SimcadeChaseCamera` (horizon-locked follow arm, speed FOV, accel pull / brake push, obstacle sweep, mouse orbit, impact kick), `SimcadeBodyMotion` (presentation-only sprung body roll/dive/squat/heave), `SimcadeInputCollector`, and `SimcadeSurfaceSampler`.

---

## Preview

| Skill-Based Drifting (`RWD 340 HP`) | 5-Ray Digressive Suspension & Ramp |
| :---: | :---: |
| ![Drift Arena Preview](docs/media/gif_drift.gif) | ![Suspension Strip Preview](docs/media/gif_suspension.gif) |

| Multi-Surface Strip (`Dry -> Wet -> Gravel -> Mud -> Ice`) | CollisionGuard (`Scrape · Targets · Rollover`) |
| :---: | :---: |
| ![Multi-Surface Preview](docs/media/gif_surfaces.gif) | ![CollisionGuard Preview](docs/media/gif_collision.gif) |

---

## Try the Standalone Demo

No external models, textures, or plugins are needed. Clone this repository (or download `simcadedrive-2.0.0-demo.zip` from Releases), import `project.godot` in **Godot 4.7.2-stable or 4.8-stable**, and press **F5**.

The Proving Ground demo includes three procedural vehicles (**Compact FWD Hatch 135 HP**, **Sport RWD Coupe 340 HP**, **Apex AWD GT 620 HP**) and five zones: **Handling Circuit**, **Multi-Surface Strip**, **Suspension Course**, **Drift Arena**, and **CollisionGuard Park**.

| Keyboard | Gamepad | Action |
| --- | --- | --- |
| `W / S` or `↑ / ↓` | `RT / LT` | Throttle / brake (hold brake at rest to engage Reverse) |
| `A / D` or `← / →` | `Left Stick` | Steer |
| `Shift` / `Space` | `A` / `B` | Handbrake (locks rear axle) |
| `1` / `2` / `3` | `D-Pad Left / Right` | Switch **FWD** / **RWD** / **AWD** vehicle |
| `4` / `5` / `6` / `7` / `8` or `Tab` | `D-Pad Up / Down` | Jump to **Circuit / Surfaces / Suspension / Drift / CollisionGuard** (`8` cycles impact lanes; `F5`–`F9` jump directly) |
| `U` / `I` / `O` | — | Switch live Feel Preset (**Balanced** / **Agile** / **Smooth**) |
| `M` then `E` / `Q` | `RB` / `LB` | Toggle Manual Transmission & shift up / down |
| `V` | — | Toggle **5-Ray Patch** vs **Sphere Cast** suspension probe |
| `C` / Right-Click Drag | `Y` | Cycle Camera (`Chase Far`, `Chase Near`, `Hood`, `Low Orbit`) / mouse orbit |
| `T` / `H` | — | Toggle Extended 4-Wheel Telemetry / Controls Help |
| `R` | `Back / Select` | Reset vehicle and targets in current zone |

> **First drift tip:** Press **`2`** (Sport RWD Coupe) and **`7`** (Drift Arena), accelerate to ~75 km/h toward the orange ring, turn in, tap **`Shift`** for ~0.3 s, then modulate throttle and countersteer to hold the angle.

---

## Quick Start in Your Project

1. Copy [`addons/simcade_drive/`](addons/simcade_drive/) into your project's `addons/` folder (or install from the Godot Asset Store / Releases ZIP).
2. Enable **SimcadeDrive** under **Project -> Project Settings -> Plugins**.
3. In **Project Settings**, enable **Jolt Physics** for 3D, set **Physics Ticks per Second** to **`120`**, enable **Physics Interpolation**, and enable Jolt **Enhanced Internal Edge Removal** (`simulation`, `queries`, `motion_queries`).
4. Run **Project -> Tools -> Check SimcadeDrive Setup** (read-only verification).
5. Place a `SimcadeBody` over a layer-1 static floor at `y = profile.front_wheel_radius_m` (`0.34 m`), facing local **`-Z`**:

```gdscript
extends Node3D

var car := SimcadeBody.new()
var input_collector := SimcadeInputCollector.new()

func _ready() -> void:
	car.profile = VehicleProfile.new()
	car.position = Vector3(0.0, car.profile.front_wheel_radius_m, 0.0)
	add_child(car)
	car.impact_occurred.connect(_on_hit)

func _unhandled_input(event: InputEvent) -> void:
	input_collector.handle_input_event(event, car)

func _physics_process(delta: float) -> void:
	input_collector.poll(delta, car)

func _on_hit(hit: CollisionGuard.Impact) -> void:
	print("Zone=%d Angle=%.1f deg Speed=%.0f->%.0f km/h" % [
		hit.zone, hit.angle_deg, hit.speed_before * 3.6, hit.speed_after * 3.6
	])
```

See [`examples/minimal_vehicle.tscn`](examples/minimal_vehicle.tscn) and [`examples/custom_surface_example.gd`](examples/custom_surface_example.gd) for runnable examples.

---

## Documentation

- [Installation, Jolt Setup & Known Limitations](docs/INSTALLATION.md)
- [Vehicle Creation, Inspector Tuning & Feel Presets](docs/VEHICLE_SETUP.md)
- [API Reference](docs/API_REFERENCE.md)
- [Architecture & Physics Math Reference](ARCHITECTURE.md)
- [Planned Modular Ecosystem Roadmap](docs/MODULAR_ROADMAP.md) (future opt-in modules: engine audio, deformable terrain, regional damage, modular body slots)
- [Changelog & Migration from v1.0.0](CHANGELOG.md)
- [Contributing Guide](CONTRIBUTING.md)

---

## Verified Godot Versions & Automated Tests

Verified on **Godot 4.7.2-stable** and **Godot 4.8-stable** (Jolt Physics 3D, 120 Hz) via four headless physics verification suites in [`tests/`](tests/):

```bash
godot --headless --fixed-fps 120 --path . --script res://tests/test_core_physics.gd
godot --headless --fixed-fps 120 --path . --script res://tests/test_drivetrain_and_drift.gd
godot --headless --fixed-fps 120 --path . --script res://tests/test_collision_and_rollover.gd
godot --headless --fixed-fps 120 --path . --script res://tests/test_surfaces_input_compat.gd
```

The physics core (`addons/simcade_drive/`) has zero renderer dependencies and runs on Forward+, Mobile, and Compatibility renderers.

---

## Known Limitations

- Designed for 4-wheel vehicles (FL, FR, RL, RR); motorcycles, trailers, and 6+ wheel vehicles are not supported.
- Ships without bundled engine audio banks or VFX particle textures to remain lightweight and strictly MIT-licensed; full telemetry is exposed for external audio/FX systems.
- Gamepad axis curves, deadzones, trigger mapping, and auto-switching are verified via automated Godot `InputEventJoypadMotion` / `InputEventJoypadButton` tests; physical controller feel should be spot-checked on your target hardware.
- Welded `StaticBody3D` road geometry is recommended so Jolt's internal edge removal prevents high-speed floor seam kicks.

---

## Credits & License

Designed and led by **YepsiQ**, developed collaboratively with AI coding assistance and verified through automated physics tests and live gameplay checks.

Released under the [MIT License](LICENSE). Copyright © 2026 YepsiQ.
