extends RefCounted

var _direction := 0.0
var _elapsed := 0.0

func update(request: float, start_fraction: float, rise_seconds: float, delta: float) -> float:
    var direction := signf(request)
    if direction != _direction:
        _direction = direction
        _elapsed = 0.0
    elif direction != 0.0:
        _elapsed += delta
    var progress := clampf(_elapsed / maxf(0.01, rise_seconds), 0.0, 1.0)
    return request * lerpf(start_fraction, 1.0, smoothstep(0.0, 1.0, progress))

func reset() -> void:
    _direction = 0.0
    _elapsed = 0.0
