extends SceneTree

const Preview := preload("res://native/transfagarasan/preview.gd")
const Daylight := preload("res://native/transfagarasan/sector_daylight.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const Walk := preload("res://native/transfagarasan/balea_on_foot.gd")
var _failures := 0

func _initialize() -> void:
    _run.call_deferred()

func _check(value: bool, label: String) -> void:
    _failures += int(not value)
    print(("PASS " if value else "FAIL ") + label)

func _frames(count: int) -> void:
    for i in range(count):
        await physics_frame

func _press_f(game: Preview) -> void:
    var event := InputEventKey.new()
    event.physical_keycode = KEY_F
    event.pressed = true
    game._input(event)

func _run() -> void:
    var clock := Daylight.new()
    clock.set_hour(0.0)
    clock.advance(1_350.0)
    var midday := is_equal_approx(clock.hour, 12.0)
    clock.advance(1_349.0)
    var before_midnight := clock.hour > 23.98
    clock.advance(1.0)
    _check(midday and before_midnight and is_zero_approx(fposmod(clock.hour + 0.00001, 24.0) - 0.00001),
        "45 active minutes complete a 24-hour cycle")

    var game := Preview.new()
    root.add_child(game)
    await _frames(130)
    if game.car == null or game.hud_layer == null:
        quit(2)
        return
    var car := game.car
    car.linear_velocity = -car.global_basis.z * (117.0 / 3.6)
    _press_f(game)
    await _frames(2)
    _check(not game._walking() and not car.freeze and game.walk_exit_wait_s > 0.0
        and car.linear_velocity.length() > 25.0, "F queues exit at speed with doors closed")
    _press_f(game)
    await _frames(2)
    _check(is_zero_approx(game.walk_exit_wait_s), "F cancels an outstanding exit request")

    game.jump_to_station(game.start_station)
    await _frames(120)
    car.linear_velocity = -car.global_basis.z * 1.65
    for wheel in car.wheels:
        wheel.tire.angular_speed = 1.65 / car.profile.wheel_radius_m
    _press_f(game)
    await _frames(220)
    _check(game._walking() and car.freeze and game.walker.access_mode == Walk.Access.FREE
        and game.walker.is_on_floor(), "F during a slow roll stops the car then exits")
    _press_f(game)
    await _frames(260)
    _check(not game._walking() and not car.freeze, "F boards the parked car from its exit position")

    game.jump_to_station(31_902.0)
    await _frames(100)
    var original := car.global_transform
    var space := car.get_world_3d().direct_space_state
    var offroad := Vector3.INF
    var road_normal := Vector3.UP
    for lateral: float in [9.0, -9.0, 15.0, -15.0]:
        var target := original.origin + original.basis.x * lateral
        var probe := PhysicsRayQueryParameters3D.create(target + Vector3.UP * 8.0,
            target - Vector3.UP * 9.0, Car.TERRAIN_LAYER)
        var ground := space.intersect_ray(probe)
        if not ground.is_empty() and ground.normal.y > 0.83:
            offroad = ground.position
            road_normal = ground.normal
            break
    if not offroad.is_finite():
        _check(false, "Off-road test terrain located")
        quit(1)
        return
    var tangent := (-original.basis.z).slide(road_normal).normalized()
    car.spawn = Transform3D(Basis.looking_at(tangent, road_normal),
        offroad + road_normal * (car.profile.center_of_mass_height_m + 0.045))
    game._reset_vehicle_pose()
    await _frames(170)
    var walker := game.walker
    var left: Walk.FrontDoor = car.front_doors[-1]
    var occupied := left.standing_hint()
    var blocker := StaticBody3D.new()
    blocker.collision_layer = Car.BARRIER_LAYER
    var shape := BoxShape3D.new()
    shape.size = Vector3(0.18, 1.90, 0.18)
    var collider := CollisionShape3D.new()
    collider.shape = shape
    blocker.add_child(collider)
    game.car_world.add_child(blocker)
    blocker.global_position = occupied + Vector3.UP * 0.82
    await _frames(3)
    _press_f(game)
    await _frames(230)
    _check(game._walking() and walker.is_on_floor()
        and walker.global_position.distance_squared_to(occupied) > 0.12,
        "Off-road exit finds another point when the usual position is occupied")
    blocker.queue_free()
    game.queue_free()
    await process_frame
    quit.call_deferred(1 if _failures > 0 else 0)
