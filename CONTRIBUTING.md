# Contributing to SimcadeDrive

Thank you for your interest in contributing to **SimcadeDrive**! Contributions of bug fixes, physics improvements, documentation updates, and clean integration examples are welcome.

## Design Principles

Before opening a pull request, please keep the project's core architecture rules in mind:

1. **Zero Core Dependencies:** Scripts in `addons/simcade_drive/` (core physics files) must never depend on Godot's global `Input`, `Camera3D`, `AudioStreamPlayer3D`, `MeshInstance3D`, or project-specific autoloads. Optional helpers belong in their own decoupled subfolders (`camera/`, `input/`, `presentation/`, `surface/`).
2. **Typed GDScript:** All scripts must use static typing and pass headless Godot 4.7+ and 4.8+ loading without errors or warnings.
3. **Relative Preloads:** Runtime addon scripts should use relative `preload(...)` references so they load cleanly in unimported headless environments and standalone projects.
4. **No Proprietary Assets:** Demo and example assets must be 100% original procedural code or clearly MIT/CC0-compatible with documented attribution. Do not submit third-party models, textures, or audio with unclear redistribution rights.
5. **Physical Integrity:** Avoid artificial yaw-torque hacks, speed-boosting cheats, or magic grip triggers. Tune behavior through physically grounded tire, suspension, rack, and drivetrain parameters.

## Running the Automated Test Suite

SimcadeDrive ships with four headless 120 Hz physics verification scripts in `tests/`:

```bash
godot --headless --fixed-fps 120 --path . --script res://tests/test_core_physics.gd
godot --headless --fixed-fps 120 --path . --script res://tests/test_drivetrain_and_drift.gd
godot --headless --fixed-fps 120 --path . --script res://tests/test_collision_and_rollover.gd
godot --headless --fixed-fps 120 --path . --script res://tests/test_surfaces_input_compat.gd
```

Every test script must exit with code `0` and `Failures: 0` before submitting a PR.

## Pull Request Workflow

1. Fork the repository and create a topic branch from `main` (e.g., `fix/reverse-hysteresis` or `feat/wheel-camber-telemetry`).
2. Keep changes focused and well-scoped.
3. Update `docs/` and `CHANGELOG.md` if you add or modify public APIs or Inspector parameters.
4. Run all four headless physics test scripts and confirm the interactive demo runs cleanly.
5. Open a pull request describing what changed, why, and how it was tested.

## Licensing

By contributing to SimcadeDrive, you agree that your contributions will be licensed under the repository's [MIT License](LICENSE).
