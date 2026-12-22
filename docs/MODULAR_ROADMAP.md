# Modular Ecosystem Roadmap (Planned Future Companion Modules)

SimcadeDrive **v2.0.0** focuses exclusively on the standalone, zero-dependency vehicle physics core (`addons/simcade_drive/`) and its lightweight camera, presentation, input, and surface helpers.

The architecture already exposes clean extension hooks (`terrain_contact`, `surface_response`, `CollisionGuard.impact_occurred`, `simcade_breakable` metadata, and rich `VehicleTelemetry`) so that four planned companion modules can later join this repository—or install alongside it—as **independent, opt-in Godot addons** without bloating the core physics package.

> **Status Notice:** None of the four companion modules below are included in `v2.0.0`. They are documented here as an architectural roadmap so contributors and downstream integrations can align with stable interface boundaries.

---

## Target Multi-Addon Repository Structure

```text
addons/
├── simcade_drive/          # [v2.0.0 - RELEASED] Core physics, suspension, tire, powertrain, camera, input, surface zones
├── simcade_audio/          # [PLANNED] Procedural / multi-layer engine & exhaust synthesizer (MotorAudio architecture)
├── simcade_dirt/           # [PLANNED] Deformable off-road terrain, persistent ruts, tire spray & mud coat (DirtLab architecture)
├── simcade_destruction/    # [PLANNED] Regional mesh deformation, detachable body slots & mechanical damage (DestructionLab architecture)
└── simcade_mods/           # [PLANNED] Exclusive modular body-part slot controller & visual tuning hooks (ModificationLab architecture)
```

Each companion addon will remain **100% optional**, keep its own `plugin.cfg`, and communicate with `SimcadeBody` exclusively through typed contracts—never requiring circular references or edits inside `addons/simcade_drive/`.

---

## 1. `simcade_audio` (Engine & Exhaust Audio Module — MotorAudio Architecture)

- **Scope:** Multi-layer RPM/load engine and exhaust synthesizer with physical-to-audio RPM smoothing (`VnsDrivetrainBridge` pattern), transmission shift curves (Manual / Automatic / Sport DCT), rev limiter shaping, and exhaust/muffler modifier hooks.
- **Integration Boundary with `SimcadeBody`:**
  - Read-only consumer of `SimcadeBody.telemetry` (`rpm`, `sync_rpm`, `engine_load`, `gear`, `wheelspin_active`, `drift_factor`) and `SimcadeBody.controls.throttle`.
  - Optional read-only 7-key mechanical health contract (`EngineHealth`, `CoolingHealth`, `TransmissionHealth`, `EngineTemperature`, `MisfireIntensity`, `EngineStalled`, `DrivetrainEfficiency`) when paired with `simcade_destruction`.
- **Licensing & Packaging Gate:**
  - The DSP/bridge scripts will ship under MIT.
  - Only explicitly MIT/CC0-redistributable sample banks (never third-party commercial-EULA-only or local evaluation reference banks) may be bundled in the open-source repository; users will be able to load their own WAV sample banks via a documented JSON schema.

---

## 2. `simcade_dirt` (Deformable Soft Terrain & Persistence — DirtLab Architecture)

- **Scope:** Real-time GPU/heightfield soft-ground deformation (ruts, sink depth, persistent cell archives), terrain-driven tire traction/resistance/softness, and vehicle mud-coating masks.
- **Integration Boundary with `SimcadeBody`:**
  - Binds a single per-wheel provider to `SimcadeBody.terrain_contact` (replacing stock ground queries only over registered soft-terrain cells, falling back seamlessly to built-in 5-ray patch probes on paved roads).
  - Feeds wheel contact points, normals, loads, and slip values each 120 Hz tick from `VehicleTelemetry` using a reusable wheel-frame buffer.
  - Strictly enforces single-source resistance so tire drag is never double-applied.
- **Renderer Requirement:** Forward+ Vulkan `RenderingDevice` compute shaders (explicitly opt-in; core `SimcadeBody` remains renderer-agnostic).

---

## 3. `simcade_destruction` (Regional Damage & Mechanical Degradation — DestructionLab Architecture)

- **Scope:** GPU/CPU regional panel denting, glass fracture, hinge/latch detachment (`ATTACHED -> LOOSE -> DETACHED`), breakable world props, LOD tiers, and mechanical health degradation (torque scaling, drivetrain efficiency, cooling/stalling, punctured/detached wheel contact override).
- **Integration Boundary with `SimcadeBody`:**
  - Shares the single Jolt `RigidBody3D` chassis; receives impact events via `SimcadeBody.impact_occurred` and contact sampling without injecting duplicate physics impulses.
  - Anchored breakable props tag themselves with `set_meta("simcade_breakable", true)`, which `CollisionGuard` in v2.0.0 already recognizes so static wall-rebound logic is skipped.
  - Wheel damage wraps any prior `SimcadeBody.terrain_contact` provider (chaining cleanly with `simcade_dirt` when both are active) and restores it cleanly on repair.
  - Mechanical degradation exposes the 7-key telemetry dictionary for `simcade_audio` and scales drivetrain torque/braking through an adapter hook.

---

## 4. `simcade_mods` (Modular Body Slots & Visual Customization — ModificationLab Architecture)

- **Scope:** Exclusive per-slot part manager (`FrontBumper`, `RearBumper`, `SideSkirt_L`, `SideSkirt_R`, `Spoiler`, `Hood`, `Widebody`) where at most one part assembly is mounted per slot and stock parts move cleanly to off-tree inventory.
- **Integration Boundary:**
  - Strictly visual/scene-hierarchy layer attached under the vehicle's sprung visual root; zero coupling to `SimcadeBody` physics.
  - Exposes canonical local pivot & slot metadata (`slot_id`, `part_id`, `pivot_local`) so `simcade_destruction` can hinge or detach whichever modified part is currently equipped without ever resurrecting hidden stock geometry.

---

## Planned Delivery Order

1. **Phase A — `simcade_audio` (Engine Synthesizer Core + MIT Sample Bank Schema):** Lowest coupling, high immediate impact for every driving project.
2. **Phase B — `simcade_mods` (Modular Slot Controller & Metadata Contract):** Pure GDScript scene-graph utility, renderer-agnostic.
3. **Phase C — `simcade_dirt` (Forward+ Soft Terrain & Tire Tracks):** Builds directly on `SimcadeBody.terrain_contact`.
4. **Phase D — `simcade_destruction` (Forward+ Regional & Mechanical Damage):** Integrates with `CollisionGuard`, `simcade_mods`, and `simcade_audio`.
