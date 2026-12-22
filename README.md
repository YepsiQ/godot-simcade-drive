# SimcadeDrive — Complete Vehicle Framework for Godot 4.8+

[![Godot 4.8+](https://img.shields.io/badge/Godot-4.8%2B%20(Jolt%203D%20%7C%20Forward%2B)-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT%20%2B%20CC0%20Assets-22c55e)](LICENSE)
[![Physics: 120 Hz](https://img.shields.io/badge/Physics-120%20Hz%20Jolt-f59e0b)](ARCHITECTURE.md)
[![Modules: 6](https://img.shields.io/badge/Modular%20Addons-6%20Integrated%20Systems-38bdf8)](#the-six-modular-systems)

A production-tested, modular **complete vehicle framework** for **Godot 4.8+ (Forward+ & Jolt Physics 3D)** combining **120 Hz simcade driving physics**, **GPU 3D mesh destruction & mechanical damage**, **real GPU deformable mud/dirt terrain & dynamic vehicle mud coating**, **MIT multi-layer engine/exhaust audio synthesis**, **exclusive body-kit slot controllers**, and **clearcoat automotive paint shaders** — all working together out of the box in one playable showcase demo, or installable individually as standalone addons.

> **Start lean or go full-stack:** Need *only* the vehicle physics? Drop in `addons/simcade_drive/` alone — zero dependencies, ~120 KiB of pure GDScript, backwards-compatible with SimcadeDrive v1.0 `.tres` profiles. Want real mud ruts, real denting/detaching panels, MIT VNS engine audio, live body-kit swapping, and automotive clearcoat paint? Enable any combination of the 6 modular addons.

---

## Highlights & Real Media

> *All screenshots, GIFs, and promo footage are captured directly from the bundled Godot 4.8 Forward+ showcase demo running on Vulkan.*

- **6 Real Integrated Systems (Zero Stubs):** Every module runs live together at 120 Hz physics with verified GPU compute passes and real physics feedback.
- **4 Verified Representative Vehicles Included:** Ready-to-drive original CarFab vehicles covering **FWD** (`CF-05`), **RWD Drift** (`CF-08`), **RWD Reference** (`CF-J01 V3`), and **AWD V10 GT** (`CF-14`) — plus **18 ModFactory aftermarket body-kit GLBs** across 6 slots.
- **100% Redistribution-Safe Licensing:** Original MIT code, shaders, vehicles, and OpenVDB atlases + verified MIT engine audio banks (Turbo I4, 6.2L V8, 4.8L V10) + verified CC0 Poly Haven PBR textures & Freesound collision audio. See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).

---

## The Six Modular Systems

| Addon | Module | What It Actually Does | Dependencies |
|---|---|---|---|
| [`addons/simcade_drive/`](addons/simcade_drive/) | **SimcadeDrive** | 120 Hz Jolt vehicle rigid body, 5-ray curved tread `PATCH` suspension + 4-rate digressive dampers + `SPHERE` fallback, coupled rim-inertia powertrain (Auto & Manual), progressive drift & manual countersteer rack budget, 3 feel presets (`Balanced`, `Agile`, `Smooth`), collision guard, horizon-locked chase camera, secondary body motion, Keyboard + Gamepad input. | **None (Standalone)** |
| [`addons/simcade_destruction/`](addons/simcade_destruction/) | **DestructionLab** | GPU 3D RGBA16F dent field (`volume48` Godot 4.8 fix) + XPBD crush cage + regional panel buckling, hinge/latch detachment (`Attached -> Loose -> Detached`) with frozen debris dent snapshots, laminated/tempered glass fracture + shards, paint scratch/peel wear compute field, 7-key mechanical damage (engine, cooling, gearbox, diff, rack, per-corner brakes, flats/wheel separation), save/restore binary damage snapshots, breakable street furniture props, and 36 CC0 spatial collision audio clips. | `simcade_drive`, `simcade_mods`, `simcade_materials`, `simcade_dirt` |
| [`addons/simcade_dirt/`](addons/simcade_dirt/) | **DirtLab + MudFX + ParticleFX** | Real-time GPU heightfield terrain deformation (`RG32F` macro ruts + `R8` tire treads via Vulkan compute), persistent tiled world streaming, real wheel sink depth (`up to 15 cm`), soil compaction & soft-soil drag/grip physics feedback into SimcadeDrive suspension, six-way OpenVDB wheel spray/smoke plumes & ballistic mud clods, plus `2048×1024 RGBA16F` dynamic mud/dust/water coating on vehicle panels & wheels with triplanar PBR relief. | `simcade_drive` |
| [`addons/simcade_audio/`](addons/simcade_audio/) | **MotorAudio (VNS)** | Dual-layer (`Engine` + `Exhaust` + isolated `VnsEvents`) ATG Vehicle Noise Synthesizer in pure GDScript, smooth 120 Hz drivetrain bridge with soft/hard rev limiter & overrun pops, Stock ↔ Sport exhaust DSP, 7-key DestructionLab mechanical damage hook (misfire, torque loss, shift delay, stall), and **3 verified 100% MIT engine banks** (`Kurogane 2.0T I4`, `Ironclad 6.2L V8`, `Valkyrie 4.8L V10`). | **None (Standalone)** |
| [`addons/simcade_mods/`](addons/simcade_mods/) | **ModificationLab** | Exclusive slot controllers (`FrontBumperSlotController`, `ModularSlotController`) enforcing DestructionLab structural invariants: single active assembly per slot, physical off-tree unmounting of replaced stock parts (`PROCESS_MODE_DISABLED`), `< 0.5 mm` canonical pivot parity, and strict guarantee that detaching a modded part **never** resurrects the stock part. | **None (Standalone)** |
| [`addons/simcade_materials/`](addons/simcade_materials/) | **Automotive Materials** | Physically-inspired clearcoat metallic/flake/flop/pearl/matte automotive paint shaders (Beer-Lambert pigment optical depth, orange peel micro-relief, triplanar sparkle), laminated tinted glass, woven carbon fiber, live rain water beading film, and `AutomotiveMaterialController` with 8 curated finishes — compatible with both standalone vehicles (`standalone/`) and deformable DestructionLab panels (`enamel.gdshader`). | Standalone shaders: **None**; Deformable enamel integrates with `simcade_destruction` |

---

## Quick Start

### 1. Run the Complete Showcase Demo (Zero Extra Downloads Required)

1. Clone or download this repository.
2. Open `project.godot` in **Godot 4.8+** (Forward+ Vulkan with Jolt Physics 3D enabled by default).
3. Press **F5** (or run `demo/showcase_demo.tscn`).

#### Showcase Demo Controls (Keyboard & Gamepad)

| Input | Action |
|---|---|
| `W/S` or `Up/Down` / `RT/LT` | Throttle / Brake & Reverse |
| `A/D` or `Left/Right` / `Left Stick` | Steer |
| `Space` / `B` / `Circle` | Handbrake |
| `1` – `7` | Jump to Proving Ground Zone *(1: Handling & Suspension, 2: Deformable Dirt & Mud, 3: Drift Pad, 4: 2.4 km Straight, 5: Parked Crash Target, 6: Head-On Crash, 7: Breakable Props Gauntlet)* |
| `Z` / `X` | Previous / Next Representative Vehicle (`CF-05` FWD, `CF-08` RWD, `CF-J01 V3` RWD, `CF-14` AWD) |
| `K` | Toggle **Stock Body ↔ 6-Slot Street Aero Mod Kit** (`ModificationLab`) |
| `P` / `U` | Cycle 8 **Automotive Materials** Paint Finishes / Toggle Rain Water Film |
| `N` / `O` | Cycle MIT **MotorAudio** Engine Bank (`I4` / `V8` / `V10`) / Toggle **Stock ↔ Sport** Exhaust |
| `M` / `E` / `Q` | Toggle Automatic ↔ Manual Transmission / Shift Up / Shift Down |
| `J` / `V` | Cycle **DirtLab** Soil (`Dry` / `Damp` / `Deep Mud`) / Wash Dynamic Mud Coat |
| `Y` / `F6` / `F7` / `Backspace` | Repair Vehicle / Save 3D Damage Snapshot / Load Snapshot / Reset Crash Yard & Props |
| `Tab` | Cycle `SimcadeDrive` Feel Preset (`Balanced` / `Agile` / `Smooth`) |
| `C` / `RMB Drag` / `F5` | Cycle Camera (`Chase Far` / `Chase Near` / `Hood` / `Orbit Low`) / Orbit / Recenter |
| `G` / `L` | Cycle Sky Lighting (`Clear Day`, `Golden Hour`, `Overcast`, `Night`) / Toggle Headlights |
| `R` / `F1` / `F2` / `H` | Reset Position / Hide Studio Panel / Cinema Mode / Toggle Full HUD |

### 2. Install Standalone Physics Only (`addons/simcade_drive/`)

Copy `addons/simcade_drive/` into your Godot 4.7+/4.8+ project, enable **Jolt Physics 3D** and `120 Hz` physics tick rate in Project Settings, and run:

```gdscript
var car := SimcadeBody.new()
car.profile = VehicleProfile.new()
car.profile.drive_type = VehicleProfile.DriveType.RWD
car.profile.power_hp = 280.0
car.position = Vector3(0.0, car.profile.front_wheel_radius_m, 0.0)
add_child(car)
```

See [examples/minimal_vehicle.gd](examples/minimal_vehicle.gd) for a complete single-file standalone setup, or [docs/INSTALLATION.md](docs/INSTALLATION.md) for modular installation of any companion addon.

---

## Representative Fleet Included (`demo/assets/`)

| Vehicle | Layout | Power / Weight | Default MIT Audio Bank | ModFactory Kit Slots |
|---|---|---|---|---|
| **CF-05 Street Sedan** | FWD | 103 HP · 1,015 kg | Kurogane 2.0L Turbo I4 | FrontBumper, RearBumper, SideSkirt L/R, Spoiler, Hood (6 slots) |
| **CF-08 Turbo Fastback** | RWD | 212 HP · 1,255 kg | Kurogane 2.0L Turbo I4 | FrontBumper, RearBumper, SideSkirt L/R, Spoiler, Hood (6 slots) |
| **CF-J01 V3 Sport Coupe** | RWD | 312 HP · 1,090 kg | Ironclad 6.2L V8 | OEM Reference + Automotive Materials Flagship |
| **CF-14 Grand Tourer** | AWD (34/66) | 698 HP · 1,740 kg | Valkyrie 4.8L V10 | FrontBumper, RearBumper, SideSkirt L/R, Spoiler, Hood (6 slots) |

---

## Documentation

- [Installation & Modular Setup](docs/INSTALLATION.md) — Standalone core vs full 6-module framework setup and Project Settings checklist.
- [Vehicle Setup & Tuning Guide](docs/VEHICLE_SETUP.md) — Dimensions, suspension frequencies, feel presets, damage profiles, mod contracts, and audio profiles.
- [API Reference](docs/API_REFERENCE.md) — Public classes, methods, signals, and telemetry contracts across all 6 addons.
- [Architecture Overview](ARCHITECTURE.md) — 120 Hz physics loop, GPU compute pipelines, module dependency graph, and decoupling invariants.
- [Third-Party Licenses & Attribution](THIRD_PARTY_LICENSES.md) — Complete MIT & CC0 provenance manifest.
- [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md)

---

## Verified Godot Versions & Requirements

| Target | Verified Version | Renderer / Physics | Status |
|---|---|---|---|
| **Complete 6-Module Framework & Showcase Demo** | **Godot 4.8-stable** (`6b1d9928d`) | **Forward+ (Vulkan)** · **Jolt Physics 3D** (`120 Hz`) | **Verified** (`--verify` PASS, 0 errors, 0 leaked RIDs) |
| **Standalone `addons/simcade_drive/` Core** | **Godot 4.8-stable** & **Godot 4.7.2-stable** | Headless / Forward+ / Compatibility · **Jolt Physics 3D** (`120 Hz`) | **Verified** (4/4 headless test suites, 0 failures) |

### Known Limitations

- **Forward+ Vulkan required for GPU modules:** `simcade_destruction` (3D dent compute `Texture3DRD`) and `simcade_dirt` (GPU heightfield + vehicle contamination compute) require Godot's Vulkan/Forward+ `RenderingDevice`. Standalone `simcade_drive`, `simcade_audio`, `simcade_mods`, and `simcade_materials/standalone/` do not require compute shaders.
- **120 Hz Jolt Physics recommended:** All suspension dampers, tire slip relaxations, impact energy thresholds, and soft-soil wheel sink filters are calibrated for `physics/common/physics_ticks_per_second = 120` with Jolt Physics 3D.
- **Mesh contract for DestructionLab & ModificationLab:** Custom vehicles using `simcade_destruction` and `simcade_mods` must follow the articulated panel hierarchy (`<CODE>_Root`, `Pivot_Knuckle_*`, `Pivot_Wheel_*`, separate bumper/hood/door/glass meshes) and provide a JSON rig profile matching `demo/assets/profiles/*.json`.
- **Single-player showcase focus:** Multiplayer state replication is not included; `simcade_destruction` does provide compact binary damage state serialization (`DamageState.export_damage()` / `restore_damage()`) as a foundation for custom persistence or sync.

---

## Automated Verification

```bash
# 1. Core SimcadeDrive headless 120 Hz physics suites (4 suites, runs in CI)
godot --headless --path . --script res://tests/test_core_physics.gd
godot --headless --path . --script res://tests/test_drivetrain_and_drift.gd
godot --headless --path . --script res://tests/test_collision_and_rollover.gd
godot --headless --path . --script res://tests/test_surfaces_input_compat.gd

# 2. Full 6-module Vulkan Forward+ integration smoke test (requires GPU)
godot --path . --resolution 1280x720 -- --verify
```

---

## License

MIT License — see [LICENSE](LICENSE) and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
