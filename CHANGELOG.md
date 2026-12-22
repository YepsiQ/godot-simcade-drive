# Changelog

All notable changes to **SimcadeDrive** are documented in this file.

## [2.0.0] — Complete Vehicle Framework Release

Major upgrade transforming `godot-simcade-drive` from a single-script vehicle physics prototype into a modular, 6-addon **Complete Vehicle Framework** for **Godot 4.8+ (Forward+ & Jolt Physics 3D)** while preserving standalone backwards compatibility for `addons/simcade_drive/`.

### Added — Modular Framework Addons

- **`addons/simcade_drive/` (Core 120 Hz Jolt Physics — Standalone):**
  - 5-ray curved tread `PATCH` suspension solver with 4-rate digressive dampers (`bump_low`, `bump_high`, `rebound_low`, `rebound_high`), clamped anti-roll bars, progressive bumpstops, landing damping, and legacy `SPHERE` fallback.
  - Coupled rim-inertia powertrain supporting Automatic and Manual shifting, slip-angle gear hold, coasting downshift hysteresis, and equilibrium aero drag/downforce.
  - Progressive drift & manual countersteer rack budget (`SimcadeDriftTuning`) with 3 verified feel presets (`Balanced`, `Agile`, `Smooth`).
  - Optional decoupled core submodules: `SimcadeChaseCamera` (4 views, speed FOV, mouse orbit, collision trauma kick), `SimcadeBodyMotion` (secondary sprung body roll/dive/squat/heave), `SimcadeInputCollector` (Keyboard + Gamepad), and `SimcadeSurface` / `SimcadeSurfaceSampler`.
  - Full `VehicleProfile` Inspector resource with v1.0 `.tres` backwards compatibility.
- **`addons/simcade_destruction/` (DestructionLab 08B — Godot 4.8 `volume48`):**
  - GPU `32×24×64 RGBA16F` 3D dent field compute shader with Godot 4.8 `Texture3DRD` live + lazy per-part frozen snapshots.
  - XPBD crush cage + regional sheet-metal/plastic/carbon buckling shaders (`panel_shape/vertex/wear.gdshaderinc`).
  - Articulated hinge/latch detachment (`Attached -> Loose -> Detached`) for bumpers, hood, trunk lid, doors, side skirts, and spoilers, plus pooled debris bodies.
  - Laminated/tempered glass and headlight lens fracture shaders with flying glass chips and live headlight power/aim degradation.
  - GPU paint scratch & peel wear atlas (`wear.comp`).
  - 7-key mechanical damage model (`EngineHealth`, `CoolingHealth`, `TransmissionHealth`, `EngineTemperature`, `MisfireIntensity`, `EngineStalled`, `DrivetrainEfficiency`), per-corner brake fade, tire punctures, alignment skew, and wheel detachment.
  - Binary damage snapshot save/restore (`DamageState.export_damage()` / `restore_damage()`).
  - Breakable street furniture props (crates, pallets, fences, benches, bins, signs, guardrails, street lamps, concrete blocks) and 36 CC0 spatial collision WAV clips across 10 families.
- **`addons/simcade_dirt/` (DirtLab 08A + MudFX + ParticleFX):**
  - Real-time GPU heightfield terrain deformation (`RG32F` macro ruts + `R8` tire tread compute shaders) with tiled world streaming and CPU compaction sync.
  - Live soft-soil physics wired into `SimcadeBody.terrain_contact`: real wheel sink depth, soil compaction, rolling resistance, exit-lip drag, lateral rut slope, and grip reduction (`Dry Dirt`, `Damp Soil`, `Deep Mud`).
  - Dynamic `2048×1024 RGBA16F` vehicle contamination compute pass (`regional.comp`) with triplanar CC0 `dry_mud_field_001` PBR mud relief (`coat.gdshader`) and deformable panel blending (`deposit_layer.gdshaderinc`).
  - Six-way lit OpenVDB wheel spray, dust, tire smoke, and engine/coolant smoke plumes + ballistic mud clods.
  - Bundled 1024×1024 mipmapped CC0 Poly Haven PBR sets (`asphalt_02`, `dirt_floor`, `dry_mud_field_001`).
- **`addons/simcade_audio/` (MotorAudio VNS):**
  - Pure GDScript dual-layer ATG Vehicle Noise Synthesizer (`VnsEngine`, `VnsExhaust`, `VnsEvents`, `RawAudition` bus layout).
  - 120 Hz `VnsDrivetrainBridge` with smooth shift interpolation, soft/hard rev limiter, and overrun pops.
  - Live Stock ↔ Sport exhaust DSP and 7-key DestructionLab mechanical damage telemetry integration.
  - Three verified 100% MIT engine audio profiles & WAV banks: `Kurogane 2.0T I4`, `Ironclad 6.2L V8`, and `Valkyrie 4.8L V10`.
- **`addons/simcade_mods/` (ModificationLab):**
  - `FrontBumperSlotController` and `ModularSlotController` guaranteeing exclusive slot ownership, physical off-tree unmounting of replaced stock parts, `< 0.5 mm` pivot accuracy, and zero stock resurrection on crash detachment.
- **`addons/simcade_materials/` (Automotive Materials):**
  - Clearcoat metallic/flake/flop/pearl/matte automotive shaders (`enamel.gdshader`, `laminate.gdshader`, `loom.gdshader`, plus standalone `paint/glass/carbon/machined/sidewall/projector.gdshader`), animated rain water beading film, and `AutomotiveMaterialController` with 8 live finishes.

### Added — Unified Showcase Demo, Representative Fleet & Quality Suite

- Unified drivable showcase demo (`demo/showcase_demo.tscn`) featuring 7 Proving Ground zones (Handling & Suspension, Deformable Dirt & Mud, Drift & Skidpad, 2.4 km Straight, Parked Car Crash, Head-On Crash, Breakable Props Gauntlet) and an interactive Studio HUD.
- 4 original representative CarFab vehicles (`CF-05` FWD, `CF-08` RWD, `CF-J01 V3` RWD, `CF-14` AWD) + 18 ModFactory aftermarket body-kit GLBs + sanitized JSON contracts.
- 4 headless 120 Hz core physics test suites (`tests/`) + automated 6-module Vulkan Forward+ verification mode (`--verify`).
- Complete documentation (`README.md`, `ARCHITECTURE.md`, `docs/*`, `THIRD_PARTY_LICENSES.md`, `CONTRIBUTING.md`, GitHub CI & issue templates).

## [1.0.0] — Initial Public Release

- Initial open-source release of `SimcadeBody` with single-sphere suspension probes, basic FWD/RWD/AWD drivetrain, and prototype scene.
