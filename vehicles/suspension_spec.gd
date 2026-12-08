extends Resource

@export var id: StringName
@export var label: String
@export var front_spring_scale := 1.0
@export var rear_spring_scale := 1.0
@export var bump_scale := 1.0
@export var rebound_scale := 1.0

func install(chassis: Resource) -> void:
    chassis.spring_front_n_m *= front_spring_scale
    chassis.spring_rear_n_m *= rear_spring_scale
    chassis.damper_bump_n_s_m *= bump_scale
    chassis.damper_rebound_n_s_m *= rebound_scale
