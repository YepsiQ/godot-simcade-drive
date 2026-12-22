# Architecture — SimcadeDrive Complete Vehicle Framework

## Design Principles

1. **Physics Authority Lives in `SimcadeBody`:** The vehicle is a single Jolt `RigidBody3D` running at `120 Hz` with physics interpolation enabled. Cameras, secondary sprung body motion, particle emitters, paint shaders, and audio synthesizers strictly *read* telemetry and never inject unphysical steering or yaw overrides.
2. **Modular Dependency Graph (Zero Circular Dependencies):** Each subsystem is packaged as an independent Godot addon under `addons/`. You can install `addons/simcade_drive/` alone or combine it with any companion addon.
3. **Pre-Solve & Contact Hook Decoupling:** Companion modules hook cleanly into `SimcadeBody` without modifying core driving code:
   - `SimcadeDirt` binds `body.terrain_contact` (`Callable`) for per-wheel heightfield sink, rut normal tilt, soft-soil grip, and rolling drag.
   - `SimcadeDestruction` subclasses `SimcadeBody` (`ImpactBody`) to capture pre-solve contact energies/chords and swaps `_engine` (`DamagedPowertrain`) when mechanical damage is active.
   - `SimcadeAudio` consumes `telemetry.rpm`, `telemetry.engine_load`, `telemetry.gear`, `telemetry.sync_rpm`, plus the 7-key DestructionLab mechanical telemetry dictionary.
   - `SimcadeMods` owns slot membership (`FrontBumperSlotController` / `ModularSlotController`) so DestructionLab detaches only the active assembly without ever resurrecting stock geometry.
   - `SimcadeMaterials` owns surface clearcoat/metallic/flake/glass/rain shaders layered cleanly with DestructionLab's 3D dent/wear fields and DirtLab's mud coat.

---

## Module Dependency Graph

```mermaid
flowchart TD
    Drive["addons/simcade_drive (Core 120 Hz Jolt Physics)"]
    Mods["addons/simcade_mods (Exclusive Slot Controllers)"]
    Audio["addons/simcade_audio (MIT VNS Engine/Exhaust Synth)"]
    Mat["addons/simcade_materials (Clearcoat, Glass, Carbon, Rain)"]
    Dirt["addons/simcade_dirt (GPU Heightfield, Ruts, Spray, Mud Coat)"]
    Dest["addons/simcade_destruction (GPU 3D Dents, Detach, Glass, Mech, CC0 SFX)"]
    Demo["demo/ (Unified Proving Ground + 4 CarFab Cars + 18 Kits)"]

    Dirt --> Drive
    Dest --> Drive
    Dest --> Mods
    Dest --> Mat
    Dest --> Dirt
    Demo --> Drive
    Demo --> Mods
    Demo --> Audio
    Demo --> Mat
    Demo --> Dirt
    Demo --> Dest
```

---

## 120 Hz Simulation Tick & GPU Pipeline Order

```mermaid
flowchart LR
    In["1. Input Collector (Keyboard + Gamepad)"] --> Imp["2. ImpactBody Pre-Solve Contact Capture"]
    Imp --> Susp["3. 5-Ray PATCH Suspension + DirtLab / WheelDamage Contact Hook"]
    Susp --> Pwt["4. Coupled Powertrain + Mechanical Damage Torque/Shift Gate"]
    Pwt --> Tire["5. Combined-Slip Tire Model + Progressive Drift & Countersteer Budget"]
    Tire --> Des["6. DestructionLab GPU 3D Dent & Wear Compute + Hinge/Detach + CC0 Audio"]
    Des --> Soil["7. DirtLab GPU Heightfield/Tread Compute + OpenVDB Spray + Mud Coat Compute"]
    Soil --> Aud["8. MotorAudio VNS Dual-Layer Synth + 7-Key Damage Hook"]
    Aud --> Ren["9. Frame Render: Enamel Clearcoat + Rain Advection + Chase Camera"]
```

---

## Key Technical Subsystems

### 1. `addons/simcade_drive/` — Core 120 Hz Jolt Physics
- **5-Ray Curved Tread `PATCH` Suspension:** Evaluates 5 offsets across the steered wheel footprint, smooths incident road normals, applies 4-rate digressive dampers (`bump_low`, `bump_high`, `rebound_low`, `rebound_high`), progressive bumpstops, clamped anti-roll transfer, and landing damping after genuine 4-wheel flight. Falls back to single-sphere `SPHERE` probes on demand.
- **Coupled Rim-Inertia Powertrain:** Tracks wheel spin rates, automatic and manual transmissions, slip-angle gear hold during slides, coasting downshift hysteresis, and equilibrium aerodynamic drag/downforce.
- **Collision Guard:** Separates shallow wall scrapes from hard impacts (`impact_occurred` signal), selects post-impact recovery gear, and preserves authentic rollover thresholds without artificial glue.

### 2. `addons/simcade_destruction/` — GPU 3D Dent Fields & Mechanical Damage
- **Godot 4.8 `volume48` DentField:** Allocates a `32×24×64 RGBA16F` live 3D displacement+stress texture on the Vulkan `RenderingDevice` plus lazy per-part frozen `Texture3DRD` snapshots so detached panels keep their exact crash deformation forever even after the car takes more hits or repairs.
- **XPBD Crush Cage & Regional Buckling:** Combines local 3D volumetric dents with structural front/rear rail compression and panel-specific hood/fender/door/trunk buckling shaders.
- **Mechanical Damage & MotorAudio Contract:** Tracks `EngineHealth`, `CoolingHealth`, `TransmissionHealth`, `EngineTemperature`, `MisfireIntensity`, `EngineStalled`, and `DrivetrainEfficiency` alongside per-corner brake fade, tire punctures, toe/camber misalignment, and wheel detachment.
- **Binary Damage Persistence:** `DamageState.export_damage()` / `restore_damage()` packs the GPU dent journal, wear atlas, panel states, glass fractures, and mechanical health into a compact byte buffer.

### 3. `addons/simcade_dirt/` — GPU Deformable Soil, Ruts & Vehicle Mud Coating
- **Tiled Streaming WorldField:** Streams `12 m` terrain cells backed by `RG32F` macro rut heightfields (`stamp.comp`) and `R8` tire tread detail maps (`tread.comp`), synced to CPU `SoilPage` compaction data for deterministic 120 Hz suspension contact.
- **Soft-Soil Wheel Contact (`terrain_06.gd`):** Computes real wheel sink depth, compacted vs uncompacted soil yield, exit-lip drag, lateral rut-wall normal slope, and wet-clay grip reduction directly inside `SimcadeBody.terrain_contact`.
- **Dynamic Vehicle Contamination (`MudFX`):** Runs `regional.comp` on a `2048×1024 RGBA16F` vehicle deposit atlas + `RG16F` liquid/sediment film driven by actual wheel ejection vectors, projecting triplanar PBR mud (`dry_mud_field_001`) onto non-deformable parts (`coat.gdshader`) and mixing seamlessly into deformable panels (`deposit_layer.gdshaderinc`).
- **Six-Way Lit OpenVDB Particles (`ParticleFX`):** Shares the same wheel contact sample for tire smoke, dust hang, mud mist, and ballistic mud clods using original OpenVDB atlases.

### 4. `addons/simcade_audio/` — Multi-Layer VNS Synthesizer
- **ATG VNS Dual-Layer Architecture:** Independently blends on-load (`acc`) and off-load (`dec`) RPM-bracketed WAV loops across `VnsEngine` and `VnsExhaust` buses plus an isolated `VnsEvents` one-shot pool for overrun pops and shift burbles.
- **Drivetrain Bridge & AudioModState:** Smoothly interpolates gearshift RPM/load transitions, drives Stock ↔ Sport exhaust DSP (LPF ceiling, gain, muffler damping), and modulates audio directly from DestructionLab's 7-key mechanical damage telemetry.

### 5. `addons/simcade_mods/` — Exclusive Slot Controllers
- Enforces single active assembly per slot (`FrontBumper`, `RearBumper`, `SideSkirt_L`, `SideSkirt_R`, `Spoiler`, `Hood`) by physically removing replaced stock nodes from the scene tree (`remove_child`) and disabling their physics/processing.
- Audits 7 structural invariants programmatically via `audit_destruction_contract()` / `audit_contract()` (`< 0.5 mm` pivot tolerance, intact fixed body panels, zero stock resurrection on detachment).

### 6. `addons/simcade_materials/` — Automotive Paint, Glass, Carbon & Rain Film
- **Clearcoat Metallic Enamel (`enamel.gdshader` / `standalone/paint.gdshader`):** Dual-lobe GGX specular (broad metallic flake base + crisp dielectric clearcoat), Beer-Lambert pigment optical depth flop, triplanar orange-peel micro-relief, and animated rain beading/sliding film (`water.gdshaderinc` + `release.gd`).
- **Live Non-Destructive Switching:** `AutomotiveMaterialController` swaps presets (`Emerald Metallic`, `Crimson Pearl`, `Midnight Sapphire`, `Sunset Copper`, `Liquid Silver`, `Solar Gold`, `Stealth Matte`, `Ultraviolet Pearl`) at runtime without rebuilding meshes or disturbing dent fields or mud coating.
