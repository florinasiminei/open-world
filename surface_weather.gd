extends RefCounted

const LABELS := ["Clear", "Coastal Rain", "Downpour"]
const RAIN := [0.0, 0.60, 1.0]
const WATER := [0.0, 0.74, 1.0]

var mode := 1
var rain := 0.0
var wetness := 0.0

func select(value: int, immediate: bool = false) -> void:
    mode = clampi(value, 0, LABELS.size() - 1)
    if immediate:
        rain = RAIN[mode]
        wetness = WATER[mode]

func advance(seconds: float) -> void:
    rain = move_toward(rain, RAIN[mode], seconds * 0.54)
    var target: float = WATER[mode]
    wetness = move_toward(wetness, target, seconds * (0.16 if target > wetness else 0.049))
