extends RefCounted

const RADIUS := 12800.0
const SURFACE_GRAVITY_MPS2 := 9.80665
const SEA := 0.0
const REGION_LIMIT := 3100.0

var continents := FastNoiseLite.new()
var relief := FastNoiseLite.new()
var roads: Array[RefCounted] = []
var surface_wetness := 0.0

func _init() -> void:
    continents.seed = 3972
    continents.frequency = 1.0
    continents.fractal_octaves = 4
    relief.seed = 719
    relief.frequency = 1.0
    relief.fractal_octaves = 3

func direction(p: Vector2) -> Vector3:
    var xy := p / RADIUS
    return Vector3(xy.x, sqrt(maxf(0.0, 1.0 - xy.length_squared())), -xy.y)

func plane(d: Vector3) -> Vector2:
    return Vector2(d.x, -d.z) * RADIUS

func gravity_strength(height_m: float) -> float:
    var radius_ratio := RADIUS / maxf(1.0, RADIUS + height_m)
    return SURFACE_GRAVITY_MPS2 * radius_ratio * radius_ratio

func natural(d: Vector3) -> float:
    var plate := continents.get_noise_3dv(d * 3.8) * 1060.0
    var ridged := 1.0 - absf(relief.get_noise_3dv(d * 12.0 + Vector3(3.1, 1.8, 4.3)))
    var shelves := relief.get_noise_3dv(d * 42.0) * 63.0
    var world_height := plate + smoothstep(-30.0, 380.0, plate) * pow(ridged, 3) * 490.0 + shelves + 28.0 - 57.0 * d.y * d.y
    if d.y < 0.96:
        return world_height
    var p := plane(d)
    if p.length_squared() > REGION_LIMIT * REGION_LIMIT:
        return world_height
    return lerpf(world_height, _coast(p), 1.0 - smoothstep(2310.0, REGION_LIMIT, p.length()))

func _coast(p: Vector2) -> float:
    var edge := -300.0 + 74.0 * sin(p.y / 239.0) + 52.0 * sin(p.y / 561.0)
    var inland := p.x - edge
    var shore := lerpf(-70.0, 26.0, smoothstep(-285.0, 220.0, inland))
    var hill := 20.0 + 22.0 * sin(p.x / 356.0 + 0.4) + 16.0 * sin(p.y / 273.0 + 0.7)
    var a := Vector2((p.x - 725.0) / 388.0, (p.y - 750.0) / 470.0)
    var b := Vector2((p.x - 1550.0) / 550.0, (p.y - 660.0) / 850.0)
    var c := Vector2((p.x - 184.0) / 333.0, (p.y - 1330.0) / 490.0)
    var mass := 360.0 * exp(-a.length_squared()) + 420.0 * exp(-b.length_squared()) + 365.0 * exp(-c.length_squared())
    var gullies := relief.get_noise_2dv(p * 0.0040) * (18.0 + 0.27 * mass)
    var grit := relief.get_noise_2dv(p * 0.0145) * 9.0
    return shore + smoothstep(-40.0, 230.0, inland) * (hill + mass + gullies + grit)

func height(d: Vector3) -> float:
    var h := natural(d)
    if d.y < 0.99:
        return h
    var p := plane(d)
    for route in roads:
        var road: Vector3 = route.probe(p)
        if road.x >= route.shoulder:
            continue
        var blend := 1.0 - smoothstep(route.width * 0.5 + 2.0, route.shoulder, road.x)
        h = lerpf(h, road.y - 0.38, blend)
    return h

func road_at(d: Vector3) -> Vector3:
    if d.y < 0.99:
        return Vector3(INF, 0, -1)
    var p := plane(d)
    for i in range(roads.size()):
        var road: Vector4 = roads[i].contact(p, 0.0)
        if road.x < INF:
            return Vector3(road.x, road.y, i)
    return Vector3(INF, 0, -1)

func tire_water(d: Vector3) -> float:
    if surface_wetness <= 0.0:
        return 0.0
    if d.y > 0.99:
        var p := plane(d)
        for route in roads:
            var road: Vector4 = route.contact(p, surface_wetness)
            if road.x < INF:
                return road.w
    return surface_wetness * 0.58

func height_color(d: Vector3, h: float, normal: Vector3) -> Color:
    var wet := relief.get_noise_3dv(d * 29.0)
    var slope := 1.0 - clampf(d.dot(normal), 0.0, 1.0)
    var rock := maxf(smoothstep(0.037, 0.19, slope), smoothstep(230 + wet * 100, 550.0, h))
    var sand := (1.0 - smoothstep(0.0, 13.0 + wet * 8.0, h)) * (1.0 - rock)
    var snow := smoothstep(600.0 + wet * 80.0, 745.0, h) * (1.0 - smoothstep(0.20, 0.44, slope))
    return Color(rock, sand, snow, clampf(0.50 + wet * 0.86 + relief.get_noise_3dv(d * 165.0) * 0.35, 0.0, 1.0))

func map_color(d: Vector3) -> Color:
    var h := natural(d)
    if h < SEA:
        return Color("#348795").lerp(Color("#122f54"), smoothstep(0.0, 440.0, -h))
    var east := d.cross(Vector3.UP).normalized()
    var shade := clampf((natural((d + east * 0.006).normalized()) - h) / 80.0, -0.5, 0.5)
    var green := Color("#506743").lerp(Color("#8c846b"), smoothstep(95.0, 620.0, h))
    var bare := green.lerp(Color("#e1e4dc"), smoothstep(610.0, 870.0, h))
    return bare.lightened(maxf(0.0, shade) * 0.37).darkened(maxf(0.0, -shade) * 0.54)
