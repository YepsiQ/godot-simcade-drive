class_name SimcadeSuspensionTuning
extends Resource
## Frequency-based suspension and contact-probe parameters for [SimcadeSuspension].
##
## Defaults match the accepted multi-ray digressive suspension model.

enum ContactMode {
	## Five-ray curved tread footprint probe for smooth kerb and seam traversal.
	PATCH,
	## Single sphere ShapeCast3D probe (v1.0 legacy mode).
	SPHERE,
}

## Ground contact query mode.
@export var contact_mode: ContactMode = ContactMode.PATCH
## Enables 4-rate digressive dampers, progressive bumpstops, and landing damping.
## Set false to reproduce the simpler v1.0 2-rate linear damper solver.
@export var digressive_damping: bool = true

@export_group("Springs & Travel")
## Front axle natural spring frequency in Hz.
@export_range(1.2, 3.6, 0.05) var front_frequency_hz: float = 1.80
## Rear axle natural spring frequency in Hz.
@export_range(1.2, 3.6, 0.05) var rear_frequency_hz: float = 1.95
## Total suspension stroke travel in metres.
@export_range(0.12, 0.35, 0.005) var travel_m: float = 0.21

@export_group("Digressive Dampers")
## Low-speed compression damping ratio (below knee velocity 0.22 m/s).
@export_range(0.15, 1.0, 0.01) var bump_low_ratio: float = 0.44
## High-speed compression damping ratio (absorbs sharp bumps and kerbs).
@export_range(0.05, 0.60, 0.01) var bump_high_ratio: float = 0.16
## Low-speed rebound damping ratio (controls body heave and pitch settlement).
@export_range(0.25, 1.40, 0.01) var rebound_low_ratio: float = 0.76
## High-speed rebound damping ratio.
@export_range(0.10, 0.80, 0.01) var rebound_high_ratio: float = 0.32

@export_group("Bumpstop & Anti-Roll")
## Fraction of total travel where the progressive bumpstop engages.
@export_range(0.55, 0.92, 0.01) var bumpstop_start: float = 0.74
## Progressive bumpstop stiffness multiplier.
@export_range(0.5, 6.0, 0.1) var bumpstop_gain: float = 2.60
## Front anti-roll bar stiffness as a fraction of front wheel spring rate.
@export_range(0.0, 0.80, 0.01) var front_anti_roll: float = 0.32
## Rear anti-roll bar stiffness as a fraction of rear wheel spring rate.
@export_range(0.0, 0.80, 0.01) var rear_anti_roll: float = 0.25
