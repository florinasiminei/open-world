extends RefCounted

const RAD_PER_SEC_TO_RPM := 60.0 / TAU
const OVERRUN_REFERENCE_RPM := 2500.0

var profile: Resource
var gear := 1
var engine_rpm := 810.0
var shift_remaining_s := 0.0
var turbo_spool := 0.57
var engine_brake_torque_nm := 0.0

func _init(parameters: Resource) -> void:
    profile = parameters
    reset()

func reset() -> void:
    gear = 1
    engine_rpm = profile.idle_rpm
    shift_remaining_s = 0.0
    turbo_spool = profile.base_boost_fraction
    engine_brake_torque_nm = 0.0

# Returns positive propulsion torque in Nm. Overrun torque is stored separately
# with its sign in vehicle coordinates so it can also oppose reverse travel.
func step(longitudinal: float, reverse: bool, pedal: float, dt: float, wheel_speed: float = NAN,
        shift_speed: float = NAN) -> float:
    shift_remaining_s = maxf(0.0, shift_remaining_s - dt)
    if reverse and gear != -1:
        gear = -1
        shift_remaining_s = profile.shift_duration_s
    elif not reverse and gear < 1 and (longitudinal >= -0.50 or pedal > 0.01):
        gear = 1
        shift_remaining_s = profile.shift_duration_s
    var ratios: PackedFloat32Array = profile.overall_ratios
    var effective_speed := longitudinal if is_nan(wheel_speed) else wheel_speed
    var rpm_per_mps := RAD_PER_SEC_TO_RPM / maxf(0.05, profile.wheel_radius_m)
    var wheel_rpm := absf(effective_speed) * rpm_per_mps
    var selector_rpm := wheel_rpm if is_nan(shift_speed) else absf(shift_speed) * rpm_per_mps
    var ratio: float = profile.reverse_ratio if gear < 0 else ratios[gear - 1]
    var coupled_rpm := wheel_rpm * ratio
    var accelerator_lift := 1.0 - smoothstep(0.02, 0.10, pedal)
    if gear > 0 and shift_remaining_s <= 0.0:
        # Hold the gear on a descent until the engine approaches its rev limit.
        var upshift_rpm := lerpf(2350.0, profile.full_load_upshift_rpm, pedal)
        upshift_rpm = lerpf(upshift_rpm, profile.redline_rpm - 150.0, accelerator_lift)
        var downshift_rpm := lerpf(1050.0, 1550.0, pedal) + 145.0 * accelerator_lift
        var road_equivalent_rpm := selector_rpm * ratio
        if gear < ratios.size() and road_equivalent_rpm > upshift_rpm:
            gear += 1
            shift_remaining_s = profile.shift_duration_s
        elif gear > 1 and road_equivalent_rpm < downshift_rpm and selector_rpm * ratios[gear - 2] < profile.redline_rpm - 300.0:
            gear -= 1
            shift_remaining_s = profile.shift_duration_s
        ratio = ratios[gear - 1]
        coupled_rpm = wheel_rpm * ratio
    var launch_target_rpm: float = profile.launch_rpm_at_full_throttle
    if launch_target_rpm <= 0.0:
        launch_target_rpm = profile.torque_plateau_from_rpm
    var launch_rpm := lerpf(profile.idle_rpm, launch_target_rpm, pedal)
    var target_rpm := clampf(maxf(coupled_rpm, launch_rpm), profile.idle_rpm, profile.redline_rpm)
    engine_rpm = lerpf(engine_rpm, target_rpm, 1.0 - exp(-dt * (14.0 if shift_remaining_s > 0.0 else 20.0)))
    var boost_demand := lerpf(profile.base_boost_fraction, 1.0, smoothstep(0.02, 0.55, pedal))
    turbo_spool = lerpf(turbo_spool, boost_demand, 1.0 - exp(-dt / maxf(0.02, profile.boost_time_s)))
    var torque := _engine_torque(target_rpm) * pedal * turbo_spool
    var clutch := lerpf(profile.launch_coupling, 1.0, smoothstep(0.0, launch_rpm, coupled_rpm))
    var shift_delivery := 1.0 if shift_remaining_s <= 0.0 else lerpf(1.0, 0.16, clampf(shift_remaining_s / maxf(0.01, profile.shift_duration_s), 0.0, 1.0))
    engine_brake_torque_nm = 0.0
    var gear_direction := -1.0 if gear < 0 else 1.0
    if accelerator_lift > 0.0 and longitudinal * gear_direction > 0.0 and effective_speed * gear_direction > 0.0:
        var coast_coupling := smoothstep(profile.idle_rpm + 70.0, profile.idle_rpm + 490.0, coupled_rpm)
        var speed_ratio := minf(coupled_rpm, profile.redline_rpm) / OVERRUN_REFERENCE_RPM
        # Approximate closed-throttle pumping and mechanical losses at the crankshaft.
        var crank_drag: float = profile.overrun_drag_nm_at_2500 * (0.32 + speed_ratio * (0.52 + 0.16 * speed_ratio))
        engine_brake_torque_nm = -gear_direction * crank_drag * ratio * coast_coupling * accelerator_lift \
            * shift_delivery * shift_delivery * profile.transmission_efficiency
    return torque * ratio * clutch * shift_delivery * profile.transmission_efficiency

func _engine_torque(rpm: float) -> float:
    if rpm < profile.torque_plateau_from_rpm:
        return profile.peak_torque_nm * lerpf(0.36, 1.0, smoothstep(profile.idle_rpm, profile.torque_plateau_from_rpm, rpm))
    if rpm <= profile.torque_plateau_to_rpm:
        return profile.peak_torque_nm
    var power_limit: float = profile.peak_power_w * RAD_PER_SEC_TO_RPM / rpm
    var available_torque: float = profile.peak_torque_nm
    if profile.peak_power_rpm > profile.torque_plateau_to_rpm:
        var torque_at_rated_power: float = profile.peak_power_w * RAD_PER_SEC_TO_RPM / profile.peak_power_rpm
        var blend := clampf(inverse_lerp(profile.torque_plateau_to_rpm, profile.peak_power_rpm, rpm), 0.0, 1.0)
        available_torque = lerpf(available_torque, minf(available_torque, torque_at_rated_power), blend)
    return minf(available_torque, power_limit) * (1.0 - smoothstep(profile.redline_rpm - 300.0, profile.redline_rpm, rpm))
