extends RefCounted

const STOP_SPEED_MPS := 0.16
const REVERSE_GROUND_SPEED_MPS := 0.28
const REVERSE_DWELL_S := 0.22

var holding := true
var pedal := 0.0
var brake := 1.0
var _braking_forward := false
var _reverse_wait_s := 0.0

func reset() -> void:
    holding = true
    pedal = 0.0
    brake = 1.0
    _braking_forward = false
    _reverse_wait_s = 0.0

func update(request: float, forward_speed: float, ground_speed: float, supported: bool, locked: bool,
        delta: float) -> void:
    pedal = 0.0
    brake = 1.0
    if locked:
        _reverse_wait_s = 0.0
        return
    if request >= -0.01:
        _braking_forward = false
        _reverse_wait_s = 0.0
    elif forward_speed > STOP_SPEED_MPS:
        _braking_forward = true
    if _braking_forward:
        var stopped := supported and forward_speed <= STOP_SPEED_MPS and ground_speed <= REVERSE_GROUND_SPEED_MPS
        _reverse_wait_s = _reverse_wait_s + delta if stopped else 0.0
        if _reverse_wait_s < REVERSE_DWELL_S:
            holding = stopped
            brake = 1.0 if stopped else absf(request)
            return
        _braking_forward = false
        _reverse_wait_s = 0.0
    pedal = request
    if absf(pedal) > 0.01:
        holding = false
    elif supported and ground_speed < STOP_SPEED_MPS:
        holding = true
    brake = 1.0 if holding else 0.0
