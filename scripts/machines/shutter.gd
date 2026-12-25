class_name Shutter
extends MachineBase
## Заслонка (docs/logic.md) — «транзистор» логики на лучах. Луч идёт сквозь неё
## насквозь по оси (стрелки на корпусе: поперёк или вдоль, ПКМ — повернуть). Луч,
## попавший в бок, — управление:
##   режим «НЕ» (красная лампа, по умолчанию): в бок светят — проход закрыт;
##   режим «ДА» (зелёная лампа, E переключает): в бок светят — проход открыт.
## Из одной заслонки — НЕ; две «ДА» подряд — И; два луча в смеситель — ИЛИ.
## Решает по прошлому проходу луча (как смеситель): Beams повторяет проходы, пока
## схема не успокоится. Наискосок в заслонку луч гаснет.

const MODE_NOT: int = 0
const MODE_YES: int = 1

var mode: int = MODE_NOT
## Управление (маска) за текущий проход и за прошлый — по нему и решаем.
var _ctrl: int = 0
var _held: int = 0
## Прошёл ли луч насквозь на прошлом проходе (лампа «горит» выхода).
var _through: bool = false
var _through_now: bool = false


func _init() -> void:
	kind = "Shutter"
	z_index = 3
	can_turn = true
	# Ось: 0 — луч идёт влево-вправо, 1 — вверх-вниз.
	turn_steps = 2
	beam_passer = true
	beam_logic = true


func beam_reset_inputs() -> void:
	var changed: bool = _held != _ctrl or _through != _through_now
	_held = _ctrl
	_ctrl = 0
	_through = _through_now
	_through_now = false
	if changed:
		queue_redraw()


## Открыт ли проход насквозь (по управлению прошлого прохода).
func is_open() -> bool:
	if mode == MODE_YES:
		return _held != 0
	return _held == 0


## Есть ли луч в боку (управление).
func controlled() -> bool:
	return _held != 0


func beam_pass(in_dir: int, color: int) -> Array:
	var d: int = in_dir & 7
	var c: int = color & 7
	if d >= 4 or c == 0:
		return []
	if (d & 1) == (dir & 1):
		if not is_open():
			return []
		_through_now = true
		return [[d, c]]
	_ctrl |= c
	return []


func interact(p) -> void:
	set_mode(MODE_YES if mode == MODE_NOT else MODE_NOT)
	sound_here("power", -12.0, 1.0 if mode == MODE_YES else 0.75)
	answer(p, Tr.pack("Заслонка: %s", [Tr.word("луч в бок ОТКРЫВАЕТ проход (ДА)") if mode == MODE_YES
			else Tr.word("луч в бок ЗАКРЫВАЕТ проход (НЕ)")]), Color(0.6, 1.0, 0.6) if mode == MODE_YES else Color(1.0, 0.7, 0.5))


func set_mode(m: int) -> void:
	var nm: int = MODE_YES if m == MODE_YES else MODE_NOT
	if nm == mode:
		return
	mode = nm
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


func logic_hint() -> String:
	# Коротко: с « · [X] — забрать» в плашку ПК входит около 45 знаков. Что значит режим,
	# заслонка говорит в ленте, когда его меняют (interact), и в описании предмета.
	return tr("Заслонка %s · [E] — режим · ПКМ — повернуть") % (tr("«ДА»") if mode == MODE_YES else tr("«НЕ»"))


func _on_turned() -> void:
	_held = 0
	_ctrl = 0
	super()
	queue_redraw()


func _draw() -> void:
	_draw_body(BODY, true, false)
	var vertical: bool = (dir & 1) == 1
	var open: bool = is_open()
	# Канал насквозь по оси: светлый, если открыт; поперёк — шторка, если закрыт.
	var lane: Color = Color(0.85, 0.95, 1.0) if open else C_SCREEN
	if vertical:
		draw_rect(Rect2(-2.0, -8.0, 4.0, 16.0), C_FRAME)
		draw_rect(Rect2(-1.0, -8.0, 2.0, 16.0), lane)
		if not open:
			draw_rect(Rect2(-4.0, -1.0, 8.0, 2.0), C_HAZARD)
	else:
		draw_rect(Rect2(-8.0, -2.0, 16.0, 4.0), C_FRAME)
		draw_rect(Rect2(-8.0, -1.0, 16.0, 2.0), lane)
		if not open:
			draw_rect(Rect2(-1.0, -4.0, 2.0, 8.0), C_HAZARD)
	# Лампа режима: красная «НЕ», зелёная «ДА»; ярче, когда в бок светят.
	var base: Color = C_LAMP_OFF if mode == MODE_NOT else C_BIO
	_draw_lamp(Vector2(-5.0, -5.0) if not vertical else Vector2(5.0, -5.0), base if controlled() else base.darkened(0.55))
	# Выход горит, если луч прошёл насквозь.
	_draw_lamp(Vector2(5.0, 5.0) if not vertical else Vector2(-5.0, 5.0), C_LAVA_HI if _through else C_SCREEN)


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["mode"] = mode
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	mode = MODE_YES if int(d.get("mode", mode)) == MODE_YES else MODE_NOT
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


## Луч в боку: заслонка, которая держит сама себя, — память, и загрузка её не стирает.
func light_memory() -> Dictionary:
	return {"held": _held} if _held != 0 else {}


func recall_light(d: Dictionary) -> void:
	_held = int(d.get("held", 0)) & 7
	_ctrl = _held


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(mode & 1)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	var m: int = int(b[o]) & 1
	if m != mode:
		mode = m
		if World.beams != null:
			World.beams.mark_dirty()
		queue_redraw()
	return o + 1
