extends Resource

@export var id: StringName
@export var label: String
@export_range(1.0, 2000.0, 1.0) var peak_torque_nm := 360.0
@export_range(1000.0, 2000000.0, 1000.0) var peak_power_w := 110000.0
@export var peak_power_rpm := 0.0
@export_range(0.0, 200.0, 1.0, "suffix:N·m") var overrun_drag_nm_at_2500 := 38.0
@export var torque_plateau_from_rpm := 1600.0
@export var torque_plateau_to_rpm := 2750.0
@export var idle_rpm := 810.0
@export var redline_rpm := 4500.0
@export var boost_time_s := 0.36

func install(profile: Resource) -> void:
    profile.peak_torque_nm = peak_torque_nm
    profile.peak_power_w = peak_power_w
    profile.peak_power_rpm = peak_power_rpm
    profile.overrun_drag_nm_at_2500 = overrun_drag_nm_at_2500
    profile.torque_plateau_from_rpm = torque_plateau_from_rpm
    profile.torque_plateau_to_rpm = torque_plateau_to_rpm
    profile.idle_rpm = idle_rpm
    profile.redline_rpm = redline_rpm
    profile.boost_time_s = boost_time_s
