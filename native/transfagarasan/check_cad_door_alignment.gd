extends SceneTree

const Cad := preload("res://native/vehicles/vehicle4em/cad_drive_vehicle.gd")
const Door := preload("res://native/vehicles/vehicle4em/cad_front_door.gd")
const TOLERANCE_M := 0.0001

func _initialize() -> void:
    call_deferred("_verify")

func _verify() -> void:
    var failed := 0
    for i in range(Cad.CARS.size()):
        var config: Dictionary = Cad.CARS[i]
        var path := Cad.DATA + String(config.file) + ("-doors.glb" if i == 0 else "-review.glb")
        var original := Cad._load_vehicle_scene(path)
        var car := Cad.make_car(i, Transform3D.IDENTITY)
        if original == null or car == null or car.front_doors.size() != 2:
            push_error("Could not compare both doors for " + String(config.name))
            failed += 1
            if original != null:
                original.free()
            if car != null:
                car.free()
            continue
        # Compare closed points against a separate, unmodified import placed
        # under the same body frame. Set a nontrivial vehicle pose as well.
        root.add_child(car)
        car.freeze = true
        car.transform = Transform3D(Basis.from_euler(Vector3(0.13, -0.65, 0.22)),
            Vector3(15.0, 7.0, -21.0))
        var imported := car.visual_body.get_child(0) as Node3D
        original.transform = imported.transform
        car.visual_body.add_child(original)
        var max_error := 0.0
        var max_y_error := 0.0
        var min_travel := INF
        var checked := 0
        for side in [-1, 1]:
            var door := car.front_doors[side] as Door
            var slots: Array = config.doors[0 if side < 0 else 1]
            for slot: String in slots:
                var source := original.find_child(slot, true, false) as Node3D
                var mounted := door.find_child(slot, true, false) as Node3D
                if source == null or mounted == null:
                    failed += 1
                    continue
                checked += 1
                var reference_basis := source.global_basis
                var reference_position := source.global_position
                var panel_probe := door.to_global(Vector3(0.0, 0.0, door.aperture.size.z))
                var point := mounted.to_local(panel_probe)
                door.set_open(1.0)
                min_travel = minf(min_travel, mounted.to_global(point).distance_to(panel_probe))
                door.set_open(0.0)
                max_error = max(max_error, mounted.global_position.distance_to(reference_position),
                    mounted.global_basis.x.distance_to(reference_basis.x),
                    mounted.global_basis.y.distance_to(reference_basis.y),
                    mounted.global_basis.z.distance_to(reference_basis.z))
                max_y_error = maxf(max_y_error, absf(car.to_local(mounted.global_position).y
                    - car.to_local(reference_position).y))
        var good := checked > 0 and max_error < TOLERANCE_M and min_travel > 0.40
        failed += int(not good)
        print(("%s %s · %d parts · closed error %.3f mm (vehicle Y %.3f mm) · open travel %.3f m")
            % ["PASS" if good else "FAIL", config.name, checked, max_error * 1000.0,
                max_y_error * 1000.0, min_travel])
        car.free()
    quit(1 if failed else 0)
