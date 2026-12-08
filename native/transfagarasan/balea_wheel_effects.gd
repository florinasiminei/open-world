extends Node3D

const Car := preload("res://native/transfagarasan/balea_car.gd")
const Surface := preload("res://native/transfagarasan/balea_surface_grip.gd").Surface
const MarkShader := preload("res://native/transfagarasan/balea_tire_mark.gdshader")
const ParticleShader := preload("res://native/transfagarasan/balea_tire_debris.gdshader")
const MARK_CAP := 768
const PARTICLE_CAP := 120
const PARTICLE_STEP := 1.0 / 30.0
const RUBBER := Color("#272626")
const WET_RUBBER := Color("#35393b")
const DUST := Color("#a8967a")
const GRAVEL := Color("#968c79")
const MUD := Color("#544334")
const SNOW := Color("#d0dee3")
const WATER := Color("#c2d0d5")

class Particle:
    var position: Vector3
    var velocity: Vector3
    var tint: Color
    var size: float
    var life: float
    var age: float
    var drift: float
    var seed: float

var _marks: MultiMeshInstance3D
var _debris: MultiMeshInstance3D
var _mark_material: ShaderMaterial
var _particles: Array[Particle] = []
var _rng := RandomNumberGenerator.new()
var _last := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
var _last_surface := PackedInt32Array([-1, -1, -1, -1])
var _carry := Vector4.ZERO
var _mark_cursor := 0
var _mark_count := 0
var _last_mark_until := 0.0
var _time := 0.0
var _particle_dt := 0.0
var _particle_budget := 92
var _density := 0.84

func _ready() -> void:
    _mark_material = ShaderMaterial.new()
    _mark_material.shader = MarkShader
    _marks = _make_batch(MARK_CAP, _mark_material)
    var particle_material := ShaderMaterial.new()
    particle_material.shader = ParticleShader
    _debris = _make_batch(PARTICLE_CAP, particle_material)
    for i in range(PARTICLE_CAP):
        var particle := Particle.new()
        _particles.append(particle)

func set_budget(density: float, particles: int) -> void:
    _density = density
    _particle_budget = clampi(particles, 1, PARTICLE_CAP)

func reset_contacts() -> void:
    _last_surface.fill(-1)
    _carry = Vector4.ZERO
    _particle_dt = 0.0

func update(car: Car, wind: Vector3, daylight: float, dt: float) -> void:
    _time += dt
    if _mark_count > 0:
        _marks.visible = _time < _last_mark_until
        if _marks.visible:
            _mark_material.set_shader_parameter("mark_clock", _time)
    if car != null:
        for i in range(car.wheels.size()):
            _contact_effect(car, i, minf(dt, 0.075))
    _particle_dt += dt
    if _particle_dt >= PARTICLE_STEP:
        _update_particles(minf(0.10, _particle_dt), wind, daylight)
        _particle_dt = 0.0

func _contact_effect(car: Car, i: int, dt: float) -> void:
    var wheel := car.wheels[i]
    var speed := wheel.contact_velocity.length()
    if not wheel.grounded or wheel.load < 120.0 or speed < 1.4:
        _last_surface[i] = -1
        _carry[i] = 0.0
        return
    var surface := wheel.contact.surface_id
    var wet := car.wetness * car.weather_exposure
    if wheel.snow_cover > 0.55:
        surface = Surface.SNOW
    elif surface == Surface.SOIL and wet > 0.62:
        surface = Surface.MUD
    var paved := surface == Surface.ASPHALT or surface == Surface.CONCRETE
    var load_factor := clampf(wheel.load / maxf(1.0, car.mass * 9.81 * 0.25), 0.0, 1.35)
    var slip := maxf(absf(wheel.tire.longitudinal_slip), absf(sin(wheel.tire.lateral_slip_angle)))
    var scrub := clampf(smoothstep(0.095, 0.52, slip) * load_factor, 0.0, 1.0)
    var puddle := smoothstep(0.002, 0.047, wheel.water_depth)
    var rolling := smoothstep(1.4, 17.0, speed)
    var tint := DUST
    var cloud := 0.0
    var track := 0.0
    var drift := 0.0
    var spray := 0.0
    match surface:
        Surface.SNOW:
            tint = SNOW
            cloud = rolling * 0.40 + scrub * 0.31
            track = 0.23 + scrub * 0.12
        Surface.MUD:
            tint = MUD
            drift = 0.85
            cloud = rolling * 0.36 + scrub * 0.40
            track = 0.34 + scrub * 0.22
        Surface.SOIL, Surface.GRAVEL:
            tint = GRAVEL if surface == Surface.GRAVEL else DUST
            cloud = (rolling * 0.26 + scrub * 0.48) * (1.0 - wet * 0.70)
            track = rolling * 0.09 + scrub * 0.27
        _:
            spray = rolling * (puddle * 0.74 + smoothstep(0.38, 0.92, wet) * 0.22)
            cloud = spray + scrub * 0.25 * (1.0 - wet)
            tint = WATER if spray > 0.07 else WET_RUBBER.lerp(Color("#aba9a4"), 0.70)
            drift = 0.75 if spray > 0.07 else 0.0
            track = maxf(scrub * (0.32 - wet * 0.11), spray * 0.18)
    var point := wheel.ground_point
    if _last_surface[i] != surface or _last[i].distance_squared_to(point) > 3.4 * 3.4:
        _last[i] = point
    if track > 0.040:
        var movement := point - _last[i]
        if movement.length_squared() >= 0.46 * 0.46:
            var ink := RUBBER.lerp(WET_RUBBER, wet) if paved else tint.darkened(0.43)
            var lifetime := (7.5 if spray > 0.10 and scrub < 0.34 else 32.0) if paved else 16.0
            _stamp(_last[i], point, wheel.contact.normal, car.wheel_set.width_m,
                ink, track, lifetime, 0.0 if paved else 1.0)
            _last[i] = point
    else:
        _last[i] = point
    _last_surface[i] = surface
    _carry[i] += clampf(cloud, 0.0, 1.0) * (13.0 + speed * 0.52) * _density * dt
    if _carry[i] >= 1.0:
        _carry[i] -= 1.0
        _emit(wheel, speed, tint, clampf(cloud, 0.0, 1.0), drift)

func _stamp(a: Vector3, b: Vector3, normal: Vector3, width: float, tint: Color, strength: float,
        lifetime: float, tread: float) -> void:
    var travel := (b - a).normalized()
    var right := travel.cross(normal).normalized()
    if right.is_zero_approx():
        return
    var up := right.cross(travel).normalized()
    var axes := Basis(right * width * 0.91, travel * (a.distance_to(b) + 0.04), up)
    var mesh := _marks.multimesh
    mesh.set_instance_transform(_mark_cursor, Transform3D(axes, to_local((a + b) * 0.5 + up * 0.021)))
    mesh.set_instance_color(_mark_cursor, Color(tint, strength))
    mesh.set_instance_custom_data(_mark_cursor, Color(_time, lifetime, tread, _rng.randf()))
    _mark_cursor = (_mark_cursor + 1) % MARK_CAP
    _mark_count = mini(_mark_count + 1, MARK_CAP)
    mesh.visible_instance_count = _mark_count
    _last_mark_until = maxf(_last_mark_until, _time + lifetime)
    _marks.show()

func _emit(wheel: Car.Wheel, speed: float, tint: Color, strength: float, drift: float) -> void:
    for i in range(_particle_budget):
        var particle := _particles[i]
        if particle.age < particle.life:
            continue
        particle.age = 0.0
        particle.life = lerpf(0.68, 0.36, drift) * _rng.randf_range(0.74, 1.30)
        particle.seed = _rng.randf()
        particle.drift = drift
        particle.size = lerpf(0.19, 0.09, drift) + strength * 0.10
        particle.tint = Color(tint, lerpf(0.22, 0.56, strength))
        var along := wheel.contact_forward * (1.0 if wheel.contact_velocity.x >= 0.0 else -1.0)
        var side := wheel.contact_side * _rng.randf_range(-1.0, 1.0)
        particle.position = wheel.ground_point + wheel.contact.normal * 0.075 + side * 0.08
        particle.velocity = along * clampf(speed * lerpf(0.14, 0.27, drift), 0.25, 10.0) + side * (0.9 + drift * speed * 0.19)
        particle.velocity += wheel.contact.normal * (0.55 + drift * clampf(speed * 0.16, 0.0, 4.9))
        return

func _update_particles(dt: float, wind: Vector3, daylight: float) -> void:
    var mesh := _debris.multimesh
    var count := 0
    for particle in _particles:
        if particle.age >= particle.life:
            continue
        particle.age += dt
        if particle.age >= particle.life:
            continue
        var age := particle.age / particle.life
        particle.velocity = particle.velocity.lerp(wind * (1.0 - particle.drift) * 0.19, dt * 1.4)
        particle.velocity.y -= (0.50 + particle.drift * 8.7) * dt
        particle.position += particle.velocity * dt
        var size := particle.size * (1.0 + age * lerpf(4.0, 1.4, particle.drift))
        mesh.set_instance_transform(count, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), to_local(particle.position)))
        mesh.set_instance_color(count, particle.tint)
        mesh.set_instance_custom_data(count, Color(age, particle.drift, particle.seed, daylight))
        count += 1
    mesh.visible_instance_count = count
    _debris.visible = count > 0

func _make_batch(count: int, material: ShaderMaterial) -> MultiMeshInstance3D:
    var mesh := MultiMesh.new()
    mesh.transform_format = MultiMesh.TRANSFORM_3D
    mesh.use_colors = true
    mesh.use_custom_data = true
    mesh.mesh = QuadMesh.new()
    mesh.instance_count = count
    mesh.visible_instance_count = 0
    var batch := MultiMeshInstance3D.new()
    batch.material_override = material
    batch.multimesh = mesh
    batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    batch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
    batch.hide()
    add_child(batch)
    # These transforms and lifetimes are advanced by the render clock.
    RenderingServer.multimesh_set_physics_interpolated(mesh.get_rid(), false)
    return batch

