# SimcadeDrive

**Modular, zero-dependency vehicle physics for Godot 4.7+ and Jolt Physics 3D.** Drive a front-wheel-drive compact, a rear-wheel-drive sports car, or an all-wheel-drive powerhouse on the same physics core. Tune each car with a `VehicleProfile` resource.

Written in typed GDScript. No external libraries, autoloads, or predefined controls are required.
## Preview

https://github.com/user-attachments/assets/a351a7c8-1a48-4ace-b0a7-a0dd95eaa73d

https://github.com/user-attachments/assets/0248116c-11d0-442b-ae59-57124873eb62

https://github.com/user-attachments/assets/fb8f7d6a-5e9a-4f5a-8eb6-0ff8ac758ca1

## Features

- **120 Hz physics** with Jolt and physics interpolation. Four sphere casts track wheel contact. A separate visual chassis handles roll, brake dive, squat, and impact motion.
- **Keyboard-friendly steering** with progressive turn-in, faster centering, and quicker direction changes at speed.
- **Skill-based drifting** with progressive rear grip recovery. Use throttle and countersteering to control the slide. Hold the handbrake too long and you can spin.
- **Three demo profiles** on one drivetrain and tire model. Compare 115 HP FWD, 340 HP RWD, and 680 HP AWD.
- **CollisionGuard** distinguishes glancing contact, oblique hits, and head-on impacts. Tunable rollover thresholds let severe side impacts, one-sided obstacles, and awkward landings overturn the car.

## Try the demo

Import the root `project.godot` in Godot 4.7 or later and press **F5**. The demo includes a suspension strip, a 12% ramp, a drift pad, and five impact lanes.

| Control | Action |
| --- | --- |
| W / S or ↑ / ↓ | Accelerate or reverse. The opposite direction brakes first. |
| A / D or ← / → | Steer |
| Space / Shift | Service brake / handbrake |
| 1 / 2 / 3 | Select FWD / RWD / AWD |
| Tab | Switch between the straight and drift pad, or leave an impact lane |
| 4 / 5 / 6 | Approach a barrier at 15°, 45°, or 90° |
| 7 | Push three movable targets weighing 1,200–1,500 kg |
| 8 | Approach the one-sided rollover ramp |
| C | Cycle camera views |
| R | Reset the car, targets, and camera in the current area |

For a first drift, select **2**, press **Tab**, and turn at about 60 km/h. Tap **Shift** for a quarter of a second, then ease off the throttle or countersteer to bring the rear back in line.

## Install in your project

1. Copy [`addons/simcade_drive/`](addons/simcade_drive/) into your project, keeping the same directory structure.
2. Open **Project → Project Settings → Plugins** and enable **SimcadeDrive**.
3. In **Project Settings**, select **Jolt Physics** for 3D, set **Physics Ticks per Second** to **120**, and enable **Physics Interpolation**. Restart the editor if prompted.
4. Run **Project → Tools → Check SimcadeDrive Setup** to verify those settings. The check is read-only.
5. Add a `SimcadeBody` over a static floor on collision layer 1. Start its origin 0.34 m above the floor, facing local −Z. Assign a `VehicleProfile` and supply controls from your own code.

The body creates its collision hull and wheel probes. Supply your own visuals, or use the vehicle in [the demo](demo/main.tscn) as a reference. The [integration guide](addons/simcade_drive/README.md) shows how to drive the body, read telemetry, and handle impacts.

## Credits and authorship

**YepsiQ** designed SimcadeDrive and led development. The project was developed collaboratively with assistance from **OpenAI Codex**.

SimcadeDrive is open source under the [MIT License](LICENSE). Copyright © 2026 YepsiQ.
