class_name VehicleProfile
extends Resource

const Overrides = preload("advanced_overrides.gd")
enum DriveType { FWD, RWD, AWD }

@export_range(650, 2600, 5) var mass_kg: float = 1120.0
@export var drive_type: DriveType = DriveType.FWD
@export_range(0.0, 1.0, 0.01) var front_split: float = 0.33 # AWD
@export_range(80, 1000, 5) var power_hp: float = 115.0
@export_range(100, 400, 1) var top_speed_kmh: float = 185.0
@export_range(0.65, 1.6, 0.01) var grip: float = 1.02
@export_range(0, 1, 0.01) var balance: float = 0.40 # Artınca ön aks daha istekli.
@export_range(0, 1, 0.01) var stability: float = 0.75
@export_range(0, 1, 0.01) var responsiveness: float = 0.60
@export_range(0, 1, 0.01) var drift_ability: float = 0.46
@export_range(0, 350, 1) var downforce_kg_at_200: float = 12.0
@export var advanced: Overrides

@export_group("Rollover")
## Yanal hız değişimi (m/s). Sadece sert darbeler için.
@export_range(12.0, 70.0, 1.0) var rollover_side_delta_mps: float = 30.0
## Tek taraftaki engelin gerektirdiği yaklaşma hızı ve asgari eğim.
@export_range(50.0, 300.0, 5.0) var rollover_trip_kmh: float = 115.0
@export_range(10.0, 42.0, 1.0) var rollover_trip_deg: float = 18.0
## Eğik inişte gerekli düşey hız ve şasi eğimi.
@export_range(2.0, 25.0, 0.5) var rollover_landing_mps: float = 5.5
@export_range(20.0, 90.0, 1.0) var rollover_landing_deg: float = 42.0
