extends SceneTree
## Всплески над миром. Снимаем с настоящего GlitchFx параметры шейдера
## или цвет спокойной вспышки после каждого действия, без снимков экрана.
## python3 -B tools/engine_check.py glitch

const OUTPUT := "res://engine/target/glitch.bin"
const SEEDS := [31337, 4242, 12345]
const HERE := Vector2(220.5, 177.25)
enum Op { END, FIRE, STEP, STOP, RESET }

var _recorder: GDScript
var _script: GDScript
var _calm: GDScript
var _view := SubViewport.new()
var _fx
var _out: StreamPeerBuffer


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_recorder = load("res://engine/tools/draw_recorder.gd")
	var canvas = _recorder.new()
	_out = canvas.out
	# Часы пауз идут и без кадров. Само преобразование в секунды оставляем игре.
	_script = _recorder.open_node("res://scripts/ui/glitch_fx.gd", {"Time.get_ticks_msec()": "Pen.clock"})
	_calm = load("res://scripts/ui/glitch_calm.gd")
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(_view)
	_out.put_u8(SEEDS.size())
	for number: int in SEEDS:
		_out.put_u16(number)
		_camera(Vector2i(1280, 720), 1.0, Vector2.ZERO)
		_recorder.clock = 0
		_calm.set_calm(false)
		_fx = _script.new()
		_view.add_child(_fx)
		_fx._rng.seed = number
		_priorities()
		_timers()
		_edges()
		_out.put_u8(Op.END)
		_out.put_u16(_fx.stat_fired)
		_out.put_u16(_fx.stat_calm)
		_out.put_u16(_fx.stat_skipped)
		_fx.free()
	_view.free()
	quit(0 if canvas.save(OUTPUT) else 1)


func _priorities() -> void:
	for first in _script.NAMES.size():
		for second in _script.NAMES.size():
			_end(true)
			_fire(first)
			_recorder.clock += 4000   # пауза прошла, но первый эффект ещё виден
			_fire(second, HERE + Vector2(16, 8))
			_step(0.04)


func _timers() -> void:
	for kind in _script.NAMES.size():
		_end(true)
		_recorder.clock += 1000 - _recorder.clock % 1000
		var due: int = _recorder.clock + roundi(_script.COOLDOWN[kind] * 1000.0)
		_fire(kind)
		for dt: float in [0.0, 0.079, 0.001, 0.001, 0.16, 0.05, 0.065, 0.06, 0.5]:
			_step(dt)
		_recorder.clock = due - 1
		_fire(kind)
		_recorder.clock = due
		_fire(kind)
		_end(false)
		_fire(kind)   # stop гасит эффект, но не сбрасывает паузу
		_end(true)
		# У дробной секунды момент разрешения хранится в PackedFloat32Array.
		_recorder.clock += 567
		_fire(kind)
		_step(0.7)
		_recorder.clock = due + 567 + roundi(_script.COOLDOWN[kind] * 1000.0)
		_fire(kind)
		_recorder.clock += 1
		_fire(kind)
		_step(_script.DURATION[kind])
		_end(true)
		_fire(kind, HERE, true)
		_step(0.125)
		_fire(kind)   # переключение настройки посреди спокойной вспышки
		_step(0.125)
		_step(0.5)


func _edges() -> void:
	for point: Vector2 in [Vector2(-48.125, 50), Vector2(-48, 50), Vector2(1327.875, 50), Vector2(1328, 50),
			Vector2(50, -48.125), Vector2(50, -48), Vector2(50, 767.875), Vector2(50, 768)]:
		_end(true)
		_fire(_script.Kind.VENT, point)
		_fire(_script.Kind.VENT)   # отказ вне экрана не запускает паузу
	for kind in _script.NAMES.size():
		_end(true)
		_camera(Vector2i(640, 360), 0.25, Vector2(18, -16))
		_fire(kind, Vector2(-2000, -2000))
		_fire(kind)
		_step(0.0625)
		_camera(Vector2i(864, 1920), 2.5, Vector2(-140, 50))
		_step(0.03125)
		_step(0.079)
		_camera(Vector2i(1280, 720), 2.0, Vector2(-1500, -900))
		_step(0.025)   # камера уехала за время эффекта
		_end(true)
		_fire(kind)
		_fire(kind, Vector2(800, 480))


func _camera(size: Vector2i, zoom: float, origin: Vector2) -> void:
	_view.size = size
	_view.canvas_transform = Transform2D(0.0, Vector2.ONE * zoom, 0.0, origin)


func _point(p: Vector2) -> void:
	_out.put_float(p.x)
	_out.put_float(p.y)


func _begin(op: int) -> void:
	_out.put_u8(op)
	_point(_view.get_visible_rect().size)
	_point(_view.canvas_transform.origin)
	_out.put_float(_view.canvas_transform.get_scale().x)


func _fire(kind: int, point := HERE, calm := false) -> void:
	_begin(Op.FIRE)
	_calm.set_calm(calm)
	_out.put_u8(kind)
	_point(point)
	_out.put_double(_script._now())
	_out.put_u8(int(calm))
	_out.put_u8(int(_fx.fire(kind, point)))
	_frame()


func _step(dt: float) -> void:
	_begin(Op.STEP)
	_out.put_double(dt)
	_recorder.clock += roundi(dt * 1000.0)
	_fx._process(dt)
	_frame()


func _end(clear: bool) -> void:
	_begin(Op.RESET if clear else Op.STOP)
	if clear:
		_fx.reset()
	else:
		_fx.stop()
	_frame()


func _frame() -> void:
	_out.put_utf8_string(_fx.active_name())
	if not _fx.active():
		return
	_out.put_u8(int(not _fx.glitch_active()))
	if not _fx.glitch_active():
		var c: Color = _fx._rect.color
		for channel: float in [c.r, c.g, c.b, c.a]:
			_out.put_float(channel)
		return
	var mat: ShaderMaterial = _fx._rect.material
	assert(mat.get_shader_parameter("rect_size") == _view.get_visible_rect().size)
	_out.put_u16(int(mat.get_shader_parameter("seed")))
	_point(mat.get_shader_parameter("center"))
	for key: String in ["strength", "blocks", "tear", "px", "radius"]:
		_out.put_float(mat.get_shader_parameter(key))
