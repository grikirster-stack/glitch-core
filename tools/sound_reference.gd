extends SceneTree
## Эталон звука для ядра на Rust (ADR-037): готовые звуки Sfx отсчёт в отсчёт, потом то, что
## слышит игрок: двадцать секунд случайных звуков и гула, пойманных на шине Master. Сверяет
## engine/examples/verify_sound.rs.
##
##   python3 -B tools/engine_check.py sound

const OUTPUT := "res://engine/target/sound.bin"
const EVENTS := 280
const SEED := 2207
## Секунд в развёрнутой петле гула: больше, чем длится эталон.
const UNROLLED := 120
## Что делает эталон. PLAY и PLAY_AT помнят, сыграл ли звук: он мог не выждать GAP_MS.
enum { PLAY, PLAY_AT, LOOK, HUM, HUSH, END }

var _out := StreamPeerBuffer.new()
var _rng := RandomNumberGenerator.new()
var _sfx: Node
var _capture := AudioEffectCapture.new()
var _camera := Camera2D.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_sfx = root.get_node("Sfx")
	_sfx.warm_all()
	_out.put_u16(0)   # картинок нет
	_put_sounds()
	await _listen()
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		push_error("Не открылся %s" % OUTPUT)
		quit(1)
		return
	file.store_buffer(_out.data_array)
	file.close()
	print("Звук — %d звуков, %d событий" % [_sfx.sounds.size(), EVENTS])
	quit(0)


func _put_sounds() -> void:
	_out.put_u16(_sfx.sounds.size())
	for id: String in _sfx.sounds:
		var wav: AudioStreamWAV = _sfx.sounds[id]
		_out.put_utf8_string(id)
		_out.put_u16(wav.mix_rate)
		_out.put_u8(int(wav.loop_mode != AudioStreamWAV.LOOP_DISABLED))
		_out.put_u8(int(_sfx.TUNED.has(id)))
		_out.put_u16(int(_sfx.GAP_MS.get(id, 0)))
		_out.put_u32(wav.data.size())
		_out.put_data(wav.data)
		if wav.loop_mode != AudioStreamWAV.LOOP_DISABLED:
			# На стыке петли Godot читает отсчёт за концом буфера, и гул раз в секунду щёлкает.
			# Развернём петлю на всё время эталона, чтобы до стыка не дошло.
			var turn: PackedByteArray = wav.data
			var data := PackedByteArray()
			for i in UNROLLED:
				data.append_array(turn)
			wav.data = data
			wav.loop_end = data.size() / 2


## Случайные события и всё, что из них смешал звуковой сервер. Событие записано вместе с тем,
## сколько пар отсчётов до него уже смешано: на это время сервер заперт.
func _listen() -> void:
	root.add_child(_camera)
	_camera.zoom = Vector2(2.0, 2.0)
	_camera.make_current()
	await process_frame
	_capture.buffer_length = 60.0
	AudioServer.add_bus_effect(0, _capture)
	_out.put_u32(int(AudioServer.get_mix_rate()))
	_out.put_float(root.get_visible_rect().size.x / _camera.zoom.x)
	_rng.seed = SEED
	var names: Array = _sfx.sounds.keys()
	var hums: Array[int] = []
	AudioServer.lock()
	_capture.clear_buffer()
	AudioServer.unlock()
	var frames := 0
	for i in EVENTS:
		OS.delay_msec(_rng.randi_range(5, 110))
		AudioServer.lock()
		# Дважды за шаг смеси Godot громкость не пересчитывает, поэтому и событие на шаг одно.
		while _capture.get_frames_available() == frames:
			AudioServer.unlock()
			OS.delay_msec(5)
			AudioServer.lock()
		frames = _capture.get_frames_available()
		var event := _rng.randi_range(PLAY, HUSH)
		if event == HUSH and hums.is_empty():
			event = HUM
		var id: String = names[_rng.randi_range(0, names.size() - 1)]
		var at := _camera.global_position + Vector2(_rng.randf_range(-800.0, 800.0), _rng.randf_range(-300.0, 300.0))
		var volume := _rng.randf_range(-24.0, 0.0)
		var pitch := _rng.randf_range(0.5, 2.0)
		_out.put_u8(event)
		_out.put_u32(frames)
		_out.put_float(at.x)
		_out.put_float(at.y)
		match event:
			PLAY, PLAY_AT:
				# Промежуток между повторами считают миллисекунды: ждём начала новой, чтобы вызов
				# уложился в неё целиком.
				var now := Time.get_ticks_msec()
				while Time.get_ticks_msec() == now:
					pass
				now = Time.get_ticks_msec()
				var played: bool = _sfx.play(id, volume, pitch) if event == PLAY else _sfx.play_at(id, at, volume, pitch)
				_out.put_u8(names.find(id))
				_out.put_u32(now)
				_out.put_float(volume)
				_out.put_float(pitch)
				_out.put_u8(int(played))
			LOOK:
				_camera.global_position = at
				_camera.force_update_scroll()
				_sfx._refresh_loops()
			HUM:
				hums.append(_sfx.loop_start("vent_hum", at, volume))
				_out.put_float(volume)
			HUSH:
				var gone := _rng.randi_range(0, hums.size() - 1)
				_out.put_u8(gone)
				_sfx.loop_stop(hums.pop_at(gone))
		# Проигрыватели с местом начинают и меняют громкость на шаге физики, а он сейчас стоит.
		for player: Node in _sfx._pos_pool + _sfx._loop_players:
			player.notification(Node.NOTIFICATION_INTERNAL_PHYSICS_PROCESS)
		AudioServer.unlock()
	OS.delay_msec(300)
	AudioServer.lock()
	frames = _capture.get_frames_available()
	_out.put_u8(END)
	_out.put_u32(frames)
	for pair in _capture.get_buffer(frames):
		_out.put_float(pair.x)
		_out.put_float(pair.y)
	AudioServer.unlock()
