extends AudioStreamPlayer

var _spectrum: AudioEffectSpectrumAnalyzerInstance
var _analysis_bus := &""
var _last_sample_ms := 0
var _weights := Vector3.ZERO
var _previous := Vector3.ZERO

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    set_process(false)

func start_analysis(source: AudioStream) -> void:
    if _spectrum != null:
        return
    var idx := AudioServer.bus_count
    AudioServer.add_bus(idx)
    _analysis_bus = StringName("AvatarVoice_%d" % get_instance_id())
    AudioServer.set_bus_name(idx, _analysis_bus)
    AudioServer.set_bus_mute(idx, true)
    var analyzer := AudioEffectSpectrumAnalyzer.new()
    analyzer.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
    AudioServer.add_bus_effect(idx, analyzer)
    _spectrum = AudioServer.get_bus_effect_instance(idx, 0)
    bus = _analysis_bus
    stream = source
    play()
    _last_sample_ms = Time.get_ticks_msec()
    set_process(true)

func stop_analysis() -> void:
    stop()
    stream = null
    bus = &"Master"
    var idx := AudioServer.get_bus_index(_analysis_bus)
    if idx > 0:
        AudioServer.remove_bus(idx)
    _analysis_bus = &""
    _spectrum = null
    _previous = Vector3.ZERO
    set_process(false)

func _exit_tree() -> void:
    if _analysis_bus != &"":
        stop_analysis()

func _process(_dt: float) -> void:
    if not Input.is_physical_key_pressed(KEY_F7) or not DisplayServer.window_is_focused() or Time.get_ticks_msec() - _last_sample_ms > 200:
        stop_analysis()

func sample(dt: float, requested: bool) -> Vector3:
    var target := Vector3.ZERO
    if requested:
        if _spectrum == null:
            start_analysis(AudioStreamMicrophone.new())
        _last_sample_ms = Time.get_ticks_msec()
        if _spectrum != null:
            var low := _band(140.0, 550.0)
            var mid := _band(550.0, 1900.0)
            var high := _band(1900.0, 5200.0)
            var raw := articulation(low, mid, high)
            target = raw * 0.78 + _previous * 0.22
            _previous = raw
    elif _spectrum != null:
        stop_analysis()
    if not requested:
        _previous = Vector3.ZERO
    _weights = _weights.lerp(target, 1.0 - exp(-dt * (28.0 if target.length_squared() > _weights.length_squared() else 15.0)))
    return _weights

func _band(low: float, high: float) -> float:
    var stereo := _spectrum.get_magnitude_for_frequency_range(low, high, AudioEffectSpectrumAnalyzerInstance.MAGNITUDE_MAX)
    return maxf(stereo.x, stereo.y)

static func articulation(low: float, mid: float, high: float) -> Vector3:
    # Source energy opens the jaw. Spectral balance estimates rounding and spread.
    var energy := maxf(low, maxf(mid, high))
    var envelope := smoothstep(-55.0, -19.0, linear_to_db(maxf(energy, 0.000001)))
    var total := maxf(low + mid + high, 0.00001)
    return Vector3(envelope * (0.18 + 0.59 * (low + mid) / total),
        envelope * smoothstep(0.43, 0.82, low / total) * 0.63,
        envelope * smoothstep(0.18, 0.72, high / total) * 0.53)
