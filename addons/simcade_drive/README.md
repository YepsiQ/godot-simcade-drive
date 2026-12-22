# SimcadeDrive Addon (v2.0.0)

Modular, zero-dependency 120 Hz simcade vehicle physics for Godot 4.7+ and Jolt Physics 3D.

## Installation

1. Copy `addons/simcade_drive/` into your Godot project's `addons/` folder.
2. Enable **SimcadeDrive** under **Project -> Project Settings -> Plugins**.
3. Configure **Project Settings**:
   - `physics/3d/physics_engine` = `"Jolt Physics"`
   - `physics/common/physics_ticks_per_second` = `120`
   - `physics/common/physics_interpolation` = `true`
   - Enable `use_enhanced_internal_edge_removal` under Jolt Physics 3D (`simulation`, `queries`, and `motion_queries`).
4. Run **Project -> Tools -> Check SimcadeDrive Setup** to verify your settings.

The editor plugin provides the read-only setup checker. All runtime scripts work independently of the editor plugin.

## Minimal Integration

Create a static floor on collision layer `1`. Add a `SimcadeBody` with its origin `0.34 m` above the surface (`profile.front_wheel_radius_m`), facing local `-Z`. The body creates its own bevelled convex collision hull and wheel contact probes. Vehicles use layer `2` and collide with layers `1` and `2`.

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
	print(hit.zone, hit.angle_deg, hit.speed_before, hit.speed_after)
```

## Optional Modules Included

- `camera/simcade_chase_camera.gd` (`SimcadeChaseCamera`) — horizon-locked filtered chase camera with dynamic speed FOV, accel/brake reach, obstacle sweep, mouse orbit, and impact kick.
- `presentation/simcade_body_motion.gd` (`SimcadeBodyMotion`) — secondary visual body roll, dive, squat, heave, and arch-clearance clamping.
- `input/simcade_input_collector.gd` (`SimcadeInputCollector`) — keyboard + gamepad auto-switching input collector with analog trigger and stick curves.
- `surface/simcade_surface.gd` & `simcade_surface_sampler.gd` (`SimcadeSurface`, `SimcadeSurfaceSampler`) — dry asphalt, wet asphalt, gravel/dirt, deep mud, and ice surface interaction zones.

For complete guides, tuning documentation, and API reference, see the root `README.md` and `docs/`.

Released under the [MIT License](LICENSE). Copyright (c) 2026 YepsiQ.
