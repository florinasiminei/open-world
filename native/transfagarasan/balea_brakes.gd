extends RefCounted

var abs_active := false
var pressure_fraction := 1.0

func reset() -> void:
    abs_active = false
    pressure_fraction = 1.0

func torque(service: float, axle_limit: float, parking_torque: float, stability_torque: float,
        forward_speed: float, slip: float, peak_force: float, radius: float, supported: bool,
        driveline_drag_nm: float = 0.0, lateral_force_n: float = 0.0,
        dt: float = 1.0 / 120.0, abs_enabled: bool = true) -> float:
    abs_active = false
    var demand := maxf(clampf(service,0.0,1.0)*axle_limit,stability_torque)
    var speed := absf(forward_speed)
    if not abs_enabled or not supported or speed <= 1.4 or demand <= 0.0:
        reset()
        return demand + parking_torque
    var lateral_use := clampf(absf(lateral_force_n) / maxf(peak_force, 1.0), 0.0, 0.96)
    var available := peak_force * radius * sqrt(1.0 - lateral_use * lateral_use)
    var slip_under_braking := -slip * signf(forward_speed)
    if slip_under_braking > 0.17:
        # Dump pressure faster than the hydraulic circuit reapplies it.
        pressure_fraction = move_toward(pressure_fraction, 0.45,
            lerpf(5.5, 28.0, smoothstep(0.17, 0.42, slip_under_braking)) * dt)
    elif slip_under_braking < 0.11:
        pressure_fraction = move_toward(pressure_fraction, 1.0, 9.0 * dt)
    var allowed := maxf(0.0, available * pressure_fraction - driveline_drag_nm - parking_torque)
    var delivered := lerpf(demand, minf(demand, allowed), smoothstep(1.4, 3.0, speed))
    abs_active = delivered < demand - 1.0
    return delivered + parking_torque
