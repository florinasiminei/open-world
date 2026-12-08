extends Resource

@export var model_name := "Audi Q3 F3 35 TDI S tronic"
@export var wheel_radius_m := 0.356
@export var wheel_width_m := 0.215
@export var wheelbase_m := 2.678
@export var front_track_m := 1.584
@export var rear_track_m := 1.576
@export var asphalt_max_mps := 56.39
@export var gravel_max_mps := 44.0
@export var offroad_max_mps := 31.0
@export var reverse_max_mps := 9.0
@export var steering_limit_degrees := 31.0
@export var steering_response := 1.0
@export var front_cornering_response := 1.0
@export var front_roll_stiffness_scale := 1.0

@export_group("Powertrain")
@export var mass_kg := 1655.0
@export var peak_torque_nm := 360.0
@export var peak_power_w := 110000.0
@export var peak_power_rpm := 0.0
@export_range(0.0, 200.0, 1.0, "suffix:N·m") var overrun_drag_nm_at_2500 := 38.0
@export var torque_plateau_from_rpm := 1600.0
@export var torque_plateau_to_rpm := 2750.0
@export var idle_rpm := 810.0
@export var redline_rpm := 4500.0
# Effective ratios combine published gear ratios and inferred final-drive assignments.
@export var overall_ratios := PackedFloat32Array([17.224, 10.084, 6.150, 4.279, 3.258, 2.648, 2.057])
@export var reverse_ratio := 13.958
@export var transmission_efficiency := 0.88
@export var shift_duration_s := 0.16
@export var boost_time_s := 0.36
@export_range(0.0, 1.0, 0.01) var base_boost_fraction := 0.57
@export_range(0.0, 1.0, 0.01) var launch_coupling := 0.28
@export var launch_rpm_at_full_throttle := 0.0
@export var full_load_upshift_rpm := 3950.0
@export_range(1.0, 4.0, 0.05) var axle_torque_bias_ratio := 1.0
@export var front_static_weight_fraction := 0.59
@export var center_of_mass_height_m := 0.59
@export var drag_area_m2 := 0.8052
@export var rolling_resistance := 0.0125

@export_group("Tires and brakes")
@export var brake_acceleration_mps2 := 11.0
@export var handbrake_acceleration_mps2 := 6.4
@export var asphalt_lateral_grip_mps2 := 10.5
@export_range(0.55, 1.15, 0.01) var lateral_peak_scale := 0.95
@export var loose_lateral_grip_mps2 := 7.4
@export var handbrake_lateral_grip_mps2 := 4.7
@export_range(0.1, 1.0, 0.01) var wet_asphalt_grip_ratio := 0.64
@export_range(0.1, 1.0, 0.01) var wet_loose_grip_ratio := 0.72
@export_range(0.0, 0.8, 0.01) var standing_water_max_loss := 0.36
@export var standing_water_onset_mps := 19.0

@export_group("Suspension")
@export var suspension_frequency_hz := 2.8
@export var suspension_compression_m := 0.14
@export var suspension_droop_m := 0.16
@export var rim_impact_threshold_m := 0.016
@export var rim_impact_max_loss_mps := 0.64
