# Vehicle Setup & Tuning Guide

This guide covers configuring a vehicle across **SimcadeDrive** physics, **MotorAudio**, **Automotive Materials**, **ModificationLab**, **DestructionLab**, and **DirtLab**.

---

## 1. Core Vehicle Profile (`SimcadeDrive`)

Every vehicle is defined by a `VehicleProfile` resource assigned to `SimcadeBody.profile`:

```gdscript
var profile := VehicleProfile.new()
profile.display_name = "Custom RWD Coupe"
profile.drive_type = VehicleProfile.DriveType.RWD
profile.mass_kg = 1280.0
profile.power_hp = 260.0
profile.top_speed_kmh = 240.0
profile.grip = 1.24
profile.wheelbase_m = 2.58
profile.front_track_m = 1.54
profile.rear_track_m = 1.56
profile.front_wheel_radius_m = 0.32
profile.rear_wheel_radius_m = 0.32
profile.front_weight_distribution = 0.52
profile.cg_height_m = 0.40
profile.redline_rpm = 7400.0
profile.gear_ratios = PackedFloat32Array([3.50, 2.20, 1.52, 1.19, 0.985, 0.815])
profile.final_drive = 4.10
```

### Feel Presets (`Balanced`, `Agile`, `Smooth`)
Use `profile.with_feel_preset(SimcadeHandlingTuning.FeelPreset.BALANCED)` before spawning, or call `body.apply_feel_preset(preset)` live at runtime with zero reset.

### Suspension Tuning (`SimcadeSuspensionTuning`)
- `front_frequency_hz` / `rear_frequency_hz`: `1.6–1.8 Hz` (street comfort), `1.9–2.2 Hz` (sport/GT).
- `bump_low_ratio` / `bump_high_ratio`: Low-speed body control (`0.42–0.50`) vs high-speed curb/bump compliance (`0.15–0.19`).
- `rebound_low_ratio` / `rebound_high_ratio`: Controls settling after crests and curb hits (`0.71–0.84` / `0.29–0.38`).
- `contact_mode`: `PATCH` (accepted 5-ray curved tread footprint) or `SPHERE` (legacy single-sphere probe).

---

## 2. Wiring MotorAudio (`addons/simcade_audio/`)

Ensure `audio/buses/default_bus_layout = "res://addons/simcade_audio/default_bus_layout.tres"` is set, then attach `VnsEngineSynthesizer`:

```gdscript
const Synth = preload("res://addons/simcade_audio/vns_engine_synthesizer.gd")
const AudioBank = preload("res://addons/simcade_audio/engine_audio_profile.gd")
const AudioMod = preload("res://addons/simcade_audio/audio_mod_state.gd")

var synth := Synth.new()
add_child(synth)
var bank := AudioBank.load_from_json("res://addons/simcade_audio/profiles/kurogane_20t_i4_mit.json")
synth.load_profile(bank)

# Optional Stock vs Sport exhaust DSP
synth.mod_state.exhaust_type = AudioMod.ExhaustType.SPORT
synth.mod_state.muffler_level = 0.0

# Inside _physics_process(dt):
var t := car_body.telemetry
synth.step_audio(dt, t.rpm, car_body.controls.throttle, t.engine_load, t.gear, false, t.sync_rpm)
```

Bundled MIT profiles:
- `res://addons/simcade_audio/profiles/kurogane_20t_i4_mit.json` (2.0L Turbo I4, 900–7800 RPM)
- `res://addons/simcade_audio/profiles/ironclad_62_v8_mit.json` (6.2L Cross-Plane V8, 720–6650 RPM)
- `res://addons/simcade_audio/profiles/valkyrie_48_v10_mit.json` (4.8L NA V10, 1000–9150 RPM)

---

## 3. Wiring Automotive Materials (`addons/simcade_materials/`)

### On Deformable Framework Vehicles (`enamel.gdshader`)
```gdscript
const Materials = preload("res://addons/simcade_materials/automotive_material_controller.gd")

var mat_ctrl := Materials.new()
mat_ctrl.attach_vehicle(vehicle_model_root, 1) # 1 = Crimson Pearl
mat_ctrl.set_rain(0.75)                        # Live rain beading & airflow streaks

# Each render frame (_process):
mat_ctrl.step(dt, car_body.telemetry.speed_kmh)
```

### On Any Standalone Custom Mesh
Assign `res://addons/simcade_materials/standalone/paint.gdshader`, `glass.gdshader`, `carbon.gdshader`, `machined.gdshader`, or `sidewall.gdshader` directly to a `ShaderMaterial` — zero DestructionLab or DirtLab dependency required.

---

## 4. Wiring Real Deformable Soil (`addons/simcade_dirt/`)

1. Instantiate `Ground` + a `Region` subclass (such as `StripRegion`) and call `dirt.start(region, DirtRuntime.Settings.new())`.
2. Bind your vehicle's physics contact hook:
   ```gdscript
   dirt.bind_simcade(car_body)
   ```
3. Attach the dynamic vehicle mud coat (`2048×1024 RGBA16F` GPU atlas):
   ```gdscript
   dirt.attach_coat(model_root, wheel_pivots, wheel_radii_vec4, fx_sources.atlas)
   ```
4. Each physics tick (`120 Hz`), copy `WheelFrame.from_simcade(car_body, car_body.telemetry)` and call `dirt.step(dt, soil_frame)` + `fx.sample(...)` + `dirt.render(...)`.

---

## 5. Custom Vehicle Mesh Contract for `DestructionLab` & `ModificationLab`

To use `addons/simcade_destruction/` and `addons/simcade_mods/` on your own GLB vehicle:
- Export in **Godot coordinates** (`-Z` forward, `+Y` up, `+X` right, wheel contact at `Y = 0`).
- Root node named `<CODE>_Root` with separate mesh nodes:
  - `<CODE>_BodyShell`, `<CODE>_FrontBumper`, `<CODE>_RearBumper`, `<CODE>_Hood`, `<CODE>_TrunkLid`, `<CODE>_SideSkirt_L/R`
  - `<CODE>_Door_FL/FR/RL/RR` (or `Door_L/R`) with child `<CODE>_Glass_Door_*` and `<CODE>_Mirror_L/R`
  - `<CODE>_Glass_Windshield`, `<CODE>_Glass_Rear`, `<CODE>_Headlight_L/R`, `<CODE>_Taillight_L/R`
  - `Pivot_Knuckle_{FL,FR,RL,RR}` → `Pivot_Wheel_{FL,FR,RL,RR}` → `<CODE>_Tire_*` & `<CODE>_Wheel_*`
- Provide a vehicle rig JSON matching [`demo/assets/profiles/CF_08.json`](../demo/assets/profiles/CF_08.json) (dimensions, wheel hubs, XPBD cage planes, GPU 3D volume bounds, mount pivots, and optional `mods` slot entries).
- For aftermarket body-kit parts, export each part with its local origin at the **exact canonical stock pivot** (`< 0.5 mm` delta) and register it through `FrontBumperSlotController` or `ModularSlotController`.
