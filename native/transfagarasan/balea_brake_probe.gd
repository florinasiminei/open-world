extends SceneTree

const Car := preload("res://native/transfagarasan/balea_car.gd")
const Cad := preload("res://native/vehicles/vehicle4em/cad_drive_vehicle.gd")
const ENTRY_SPEED := 100.0 / 3.6

var car: Car
var tick := 0
var start := Vector3.ZERO
var last_distance := 0.0
var last_speed := ENTRY_SPEED
var saw_abs := false

func _initialize() -> void:
    call_deferred("_setup")

func _setup() -> void:
    var floor_body := StaticBody3D.new()
    floor_body.collision_layer = Car.ROAD_LAYER
    floor_body.collision_mask = 0
    var surface := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(30, 0.4, 360)
    surface.shape = box
    surface.position.y = -0.2
    floor_body.add_child(surface)
    root.add_child(floor_body)
    car = Cad.make_car(1, Transform3D.IDENTITY)
    if car == null:
        push_error("Could not load the BMW X6 brake probe vehicle.")
        quit(1)
        return
    car.wetness = 0.86 if "--wet" in OS.get_cmdline_user_args() else 0.0
    car.brake = 1.0
    root.add_child(car)
    physics_frame.connect(_sample)

func _sample() -> void:
    tick += 1
    if tick == 120:
        if car.grounded_wheels != 4:
            push_error("The car did not settle on four wheels.")
            quit(1)
            return
        start = car.global_position
        car.linear_velocity = Vector3.FORWARD * ENTRY_SPEED
        for wheel in car.wheels:
            wheel.tire.angular_speed = ENTRY_SPEED / car.profile.wheel_radius_m
    elif tick > 120:
        var velocity := car.linear_velocity.dot(Vector3.FORWARD)
        var distance := (car.global_position - start).dot(Vector3.FORWARD)
        saw_abs = saw_abs or car.abs_active
        if velocity <= 0.10:
            var alpha := clampf(inverse_lerp(last_speed,velocity,0.10),0.0,1.0)
            var meters := lerpf(last_distance,distance,alpha)
            var mean_deceleration := ENTRY_SPEED*ENTRY_SPEED/(2.0*meters)
            var center_error := absf(car.global_position.x-start.x)
            print("%s brake 100–0 %s: %.3f m, %.3f m/s², side drift %.3f m, ABS %s." %
                [car.name,"wet" if car.wetness>0.0 else "dry",meters,mean_deceleration,center_error,saw_abs])
            quit(0 if meters>20.0 and meters<85.0 and center_error<0.25 else 1)
            return
        last_distance = distance
        last_speed = velocity
    if tick > 900:
        push_error("The car failed to stop.")
        quit(1)
