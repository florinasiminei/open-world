extends SceneTree

const Walk := preload("res://native/transfagarasan/balea_on_foot.gd")
const Car := preload("res://native/transfagarasan/balea_car.gd")
const DT := 1.0 / 120.0
var actor: Walk
var camera: Camera3D
var output := ""

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    for arg in OS.get_cmdline_user_args():
        if arg.begins_with("--out="):
            output = arg.trim_prefix("--out=")
    if output.is_empty() or DisplayServer.get_name() == "headless":
        push_error("Use a graphical display and provide --out=<absolute directory>")
        quit(1)
        return
    DirAccess.make_dir_recursive_absolute(output)
    var world := WorldEnvironment.new()
    world.environment = Environment.new()
    world.environment.background_mode = Environment.BG_COLOR
    world.environment.background_color = Color("#71808b")
    world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    world.environment.ambient_light_color = Color.WHITE
    world.environment.ambient_light_energy = 0.75
    root.add_child(world)
    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-45, -35, 0)
    root.add_child(light)
    var floor := StaticBody3D.new()
    floor.collision_layer = Car.TERRAIN_LAYER
    floor.position.y = -0.5
    var shape := BoxShape3D.new()
    shape.size = Vector3(80, 1, 80)
    var collision := CollisionShape3D.new()
    collision.shape = shape
    floor.add_child(collision)
    var surface := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = shape.size
    surface.mesh = mesh
    floor.add_child(surface)
    root.add_child(floor)
    actor = Walk.new()
    root.add_child(actor)
    actor.show()
    camera = Camera3D.new()
    camera.fov = 35
    root.add_child(camera)
    camera.make_current()
    await physics_frame
    actor._standing_at = Vector3(0, 0.025, 0)
    actor.recover()
    for i in range(24):
        await physics_frame
        actor.step(Vector2.ZERO, false, false, DT)
    await _sequence("walk", 240, false, false)
    await _sequence("run", 200, true, false)
    await _sequence("reverse", 160, true, true)
    quit()

func _sequence(label: String, frames: int, running: bool, reverse: bool) -> void:
    for i in range(frames):
        await physics_frame
        actor.step(Vector2.UP if reverse else Vector2.DOWN, running, false, DT)
        if i % 12 == 0:
            var center := actor.global_position + Vector3.UP * 0.95
            camera.global_position = center + Vector3(5.5, 0.65, 0.0)
            camera.look_at(center)
            await RenderingServer.frame_post_draw
            var path := output.path_join("%s-%03d.png" % [label, i])
            if root.get_texture().get_image().save_png(path) != OK:
                push_error("Could not save " + path)
