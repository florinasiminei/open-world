extends RefCounted

const LOW_SPEED_REFERENCE_MPS := 1.8
const LATERAL_RELAXATION_M := 0.38
const LONGITUDINAL_RELAXATION_M := 0.18
const LONGITUDINAL_STIFFNESS_PER_LOAD := 10.2

var angular_speed := 0.0
var longitudinal_slip := 0.0
var lateral_slip_angle := 0.0
var forces := Vector2.ZERO
var slip_power_w := 0.0

func reset() -> void:
    angular_speed = 0.0
    longitudinal_slip = 0.0
    lateral_slip_angle = 0.0
    forces = Vector2.ZERO
    slip_power_w = 0.0

func step(velocity: Vector2, drive_torque: float, brake_torque: float, peak_force: float,
        load: float, radius: float, inertia: float, dt: float, cornering_response: float = 1.0,
        lateral_scale: float = 1.0, steer_drive_priority := 0.0) -> void:
    if load <= 0.0:
        forces = Vector2.ZERO
        slip_power_w = 0.0
        angular_speed = move_toward(angular_speed+drive_torque*dt/inertia,0.0,brake_torque*dt/inertia)
        longitudinal_slip = 0.0
        lateral_slip_angle = 0.0
        return
    var free_omega := angular_speed+drive_torque*dt/inertia
    var brake_step := brake_torque*dt/inertia
    var braked_omega := move_toward(free_omega,0.0,brake_step)
    var holding_torque := maxf(0.0,brake_torque-absf(free_omega)*inertia/dt)
    # Linearize the force/slip-ratio slope for the implicit wheel-speed step.
    # A fixed force per m/s of slip peaks at a different ratio at every speed.
    var reference_speed := _slip_reference(braked_omega * radius, velocity.x)
    var stiffness := clampf(load * LONGITUDINAL_STIFFNESS_PER_LOAD, 1200.0, 130000.0) / reference_speed
    var road_speed := absf(velocity.x)
    var response := lerpf(1.0, 1.0 - exp(-reference_speed * dt / LONGITUDINAL_RELAXATION_M),
        smoothstep(2.5, 6.0, road_speed))
    var compliance := stiffness * response * dt * radius * radius / inertia
    var relative_speed := braked_omega*radius-velocity.x
    var longitudinal := lerpf(forces.x, relative_speed * stiffness, response)
    if absf(longitudinal)*radius > holding_torque:
        var held_force := signf(longitudinal)*holding_torque/radius
        longitudinal = held_force+(longitudinal-held_force)/(1.0+compliance)

    var planar_speed := velocity.length()
    var raw_angle := atan2(velocity.y, maxf(LOW_SPEED_REFERENCE_MPS, absf(velocity.x)))
    var crawl := 1.0 - smoothstep(0.55, 3.2, planar_speed)
    var response_rate := maxf(lerpf(8.0, 3.2, crawl), planar_speed / LATERAL_RELAXATION_M)
    if crawl > 0.0 and (raw_angle * lateral_slip_angle < 0.0 or absf(raw_angle) < absf(lateral_slip_angle)):
        response_rate = maxf(response_rate, 8.0 + crawl * 4.0)
    lateral_slip_angle = lerpf(lateral_slip_angle, raw_angle, 1.0 - exp(-response_rate * dt))
    var lateral := -cornering_stiffness(load, cornering_response) * lateral_slip_angle
    # Normalize to a friction ellipse so the lateral limit can differ from straight-line braking.
    var axis := Vector2(1.0, lateral_scale)
    var demand := Vector2(longitudinal, lateral) / axis
    var trial := _combined_force(demand, peak_force, steer_drive_priority)
    var pending_reaction := move_toward(-trial.x * radius * dt / inertia, 0.0, holding_torque * dt / inertia)
    var predicted_omega := braked_omega + pending_reaction
    var predicted_slip := _slip_ratio(predicted_omega, radius, velocity.x)
    var combined_slip := Vector2(predicted_slip, tan(lateral_slip_angle)).length()
    var budget := maxf(0.0, peak_force) * (1.0 - 0.17 * smoothstep(0.18, 0.74, combined_slip))
    forces = _combined_force(demand, budget, steer_drive_priority) * axis
    # A locked tire slides against the contact patch velocity instead of
    # maintaining a separate cornering force based on the rolling slip angle.
    var braking_slip := -predicted_slip * signf(velocity.x)
    var locked_blend := smoothstep(0.68, 0.98, braking_slip) * smoothstep(0.75, 2.0, absf(velocity.x))
    var power_slip := predicted_slip * signf(velocity.x)
    var spinning_blend := smoothstep(0.19, 0.63, power_slip) * smoothstep(2.0, 8.0, absf(velocity.x))
    var sliding_blend := maxf(locked_blend, spinning_blend)
    if sliding_blend > 0.0:
        var slip_velocity := Vector2(predicted_omega * radius - velocity.x, -velocity.y)
        var sliding := (slip_velocity * axis).normalized() * budget * axis
        forces = forces.lerp(sliding, sliding_blend)
    angular_speed = braked_omega+move_toward(-forces.x*radius*dt/inertia,0.0,holding_torque*dt/inertia)
    longitudinal_slip = _slip_ratio(angular_speed, radius, velocity.x)
    var slip_speed := angular_speed * radius - velocity.x
    slip_power_w = maxf(0.0, forces.x * slip_speed - forces.y * velocity.y)

static func cornering_stiffness(load: float, response: float) -> float:
    return clampf(load * 12.0, 0.0, 72000.0) * response

func _slip_ratio(omega: float, radius: float, forward_speed: float) -> float:
    var rolling_speed := omega * radius
    return clampf((rolling_speed - forward_speed) / _slip_reference(rolling_speed, forward_speed), -1.0, 1.0)

func _slip_reference(rolling_speed: float, forward_speed: float) -> float:
    return maxf(LOW_SPEED_REFERENCE_MPS, maxf(absf(forward_speed), absf(rolling_speed)))

func _combined_force(demand: Vector2, budget: float, steer_drive_priority := 0.0) -> Vector2:
    if budget <= 0.0:
        return Vector2.ZERO
    var utilization := demand.length() / budget
    if utilization <= 0.8:
        return demand
    var use := 1.0 if utilization >= 1.2 else utilization - pow(utilization - 0.8, 2.0) / 0.8
    var force := demand * (use / utilization)
    if steer_drive_priority > 0.0:
        # Preserve some lateral response at combined slip. Longitudinal
        # traction can use only the remaining area inside the same ellipse.
        var lateral := minf(absf(demand.y), budget * 0.96)
        var longitudinal := minf(absf(demand.x), sqrt(maxf(0.0, budget * budget - lateral * lateral)))
        var steered := Vector2(signf(demand.x) * longitudinal, signf(demand.y) * lateral)
        force = force.lerp(steered, steer_drive_priority)
    return force
