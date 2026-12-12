# Vehicle integration for Godot 4.7+

Copy this folder under `addons/`. Enable **SimcadeDrive** in **Project → Project Settings → Plugins**. Select Jolt Physics, 120 physics ticks per second, and physics interpolation. Use **Project → Tools → Check SimcadeDrive Setup** to check your settings.

The editor plugin provides the setup check. Runtime scripts use relative dependencies and work independently of the editor plugin.

Create a static floor on layer 1. Add a `SimcadeBody` above it with its origin 0.34 m above the surface. The local forward axis is −Z. The body creates its own hull and four wheel probes. Vehicles use layer 2 and collide with layers 1 and 2.

```gdscript
extends Node3D

var car := SimcadeBody.new()

func _ready() -> void:
    car.profile = VehicleProfile.new()
    car.position = Vector3(0, 0.34, 0)
    add_child(car)
    car.impact_occurred.connect(_on_hit)

func _physics_process(_delta: float) -> void:
    car.controls.throttle = 0.5
    car.controls.steer = 0.0

func _on_hit(hit: CollisionGuard.Impact) -> void:
    print(hit.zone, hit.angle_deg, hit.speed_before, hit.speed_after)
```

Supply steering in [−1, 1] and throttle, brake and handbrake in [0, 1]. Read wheel state, motion, gear, recovery time and local body pose from `car.telemetry`. Call `reset_to(transform)` to respawn or `switch_profile(profile, transform)` to change a vehicle at runtime.

Adjust the **Rollover** group on `VehicleProfile` for side impacts, one-sided obstacles, and tilted landings. Use `VehicleProfile.advanced` for optional tire, steering, collision and recovery overrides. The impact event carries planar speeds in m/s, a world-space surface normal, the velocity change in m/s and a hard-impact flag. Wall angles are measured from the surface tangent. Moving rigid bodies retain their solver velocities.

Designed and led by YepsiQ, with development assistance from OpenAI Codex. Released under the [MIT License](LICENSE).
