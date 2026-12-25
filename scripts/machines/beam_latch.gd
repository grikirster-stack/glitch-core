class_name BeamLatch
extends MachineBase
## Защёлка (docs/logic.md, пакет 3) — память схемы, «Т-триггер». Каждый импульс луча
## (зажёгся, с любой грани) переключает её: выключена — включается и светит дальше
## сама, тонким лучом того цвета и в ту сторону, откуда пришёл импульс; включена —
## гаснет. «Кнопка → защёлка → дверь»: нажал — дверь открыта, нажал ещё — закрыта.
## E — переключить руками. Лампа и шторка показывают, включена ли.
##
## Импульс ловится по тактам логики (Beams.clock), вход — прошлое перестроение луча.
## По сети считает каждый у себя; хост — правда: его состояние приходит net_state, и
## если у клиента иначе дольше LATCH_SYNC_GRACE, клиент берёт хостовое. E хоста (и E
## героя клиента — его считает хост) клиент применяет сразу: счётчик нажатий в пакете.

var on: bool = false
## Цвет и направление выхода (маска Beams, 0..7 как Beams.DIR).
var color: int = Beams.R
var out_dir: int = 0
var _in: int = 0
var _in_now: int = 0
var _prev: bool = false
## Вход прочитан хотя бы одним перестроением после постановки или загрузки: до этого
## фронт не ловим — защёлка, поставленная в горящий луч или загруженная, не щёлкает сама.
var _primed: bool = false
var _rebuilt: bool = false
## Был ли вход горящим, известно из файла (recall_light): фронт, не прочитанный до сохранения, цел.
var _recalled: bool = false
## Нажатия E (хост) — клиент видит новое и применяет сразу.
var _presses: int = 0
# --- клиент: последнее состояние хоста
var _host_byte: int = -1
var _host_presses: int = -1
var _mismatch: float = 0.0
## Сколько раз переключилась (проверки).
var flips: int = 0


func _init() -> void:
	kind = "Latch"
	z_index = 3
	beam_passer = true
	beam_logic = true


func beam_reset_inputs() -> void:
	_in = _in_now
	_in_now = 0
	_rebuilt = true


## Вход гаснет в корпусе: защёлка светит дальше сама (beam_emit).
func beam_pass(in_dir: int, c: int) -> Array:
	var col: int = c & 7
	if col != 0 and _in_now == 0:
		_in_now = 64 | ((in_dir & 7) << 3) | col
	return []


func logic_step(_tick: int) -> void:
	var lit: bool = _in != 0
	if not _primed:
		if not _rebuilt:
			return
		_primed = true
		if not _recalled:
			_prev = lit
			return
	if lit and not _prev:
		if on:
			set_state(false, color, out_dir)
		else:
			set_state(true, _in & 7, (_in >> 3) & 7)
	_prev = lit
	if Net.is_authority() or _host_byte < 0:
		return
	# Клиент: разошлись с хостом дольше LATCH_SYNC_GRACE — берём хостовое.
	if ((_host_byte & 1) != 0) != on:
		_mismatch += 1.0 / float(Balance.LOGIC_HZ)
		if _mismatch >= Balance.LATCH_SYNC_GRACE:
			_apply_byte(_host_byte)
	else:
		_mismatch = 0.0


func set_state(v: bool, c: int, d: int) -> void:
	var col: int = c & 7 if (c & 7) != 0 else Beams.R
	if v == on and col == color and (d & 7) == out_dir:
		return
	if v != on:
		flips += 1
	on = v
	color = col
	out_dir = d & 7
	_mismatch = 0.0
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


func beam_emit() -> Array:
	if not on:
		return []
	return [[out_dir, color, Balance.BEAM_LEN_EMBER, true]]


func interact(_p) -> void:
	_presses = (_presses + 1) & 0xFF
	set_state(not on, color, out_dir)
	sound_here("power", -10.0, 1.15 if on else 0.8)


func logic_hint() -> String:
	return tr("Защёлка включена: светит · [E] — выключить") if on else tr("Защёлка выключена · [E] — включить")


## Знак цвета (ColorMarks, docs/adr/0030-color-marks.md) в окошке — своим узлом над полосой
## луча: луч выхода идёт от середины защёлки и закрывал бы знак. Ночью темнеет с защёлкой.
var _mark: Node2D = null


func _ready() -> void:
	_mark = Node2D.new()
	_mark.z_as_relative = false
	_mark.z_index = 21
	_mark.use_parent_material = true
	_mark.draw.connect(_draw_mark)
	add_child(_mark)


## Знак какого цвета в окошке (маска Beams, 0 — нет): защёлка включена и включена настройка
## «Знаки цвета». Значок в рюкзаке — без знака.
func mark_mask() -> int:
	if has_meta("icon") or not on or not ColorMarks.enabled():
		return 0
	return color & 7


func _draw_mark() -> void:
	var mask: int = mark_mask()
	if mask != 0:
		ColorMarks.draw(_mark, Rect2(-4.0, -4.0, 8.0, 8.0), mask, Beams.COLOR[mask].lightened(0.2))


func _draw() -> void:
	# Ячейка памяти: корпус, окошко-шторка (открыто — светится цветом выхода), стрелка.
	_draw_body(BODY, on, false)
	draw_rect(Rect2(-5.0, -5.0, 10.0, 10.0), C_FRAME)
	var glow: Color = Beams.COLOR[color & 7] if on else C_SCREEN
	draw_rect(Rect2(-4.0, -4.0, 8.0, 8.0), glow)
	if not on:
		draw_rect(Rect2(-4.0, -1.0, 8.0, 2.0), C_METAL_D)
	# Стрелка выхода на кромке.
	var dv: Vector2 = Vector2(Beams.DIR[out_dir & 7])
	var p: Vector2 = dv.normalized() * 6.0
	draw_rect(Rect2(p.x - 1.0, p.y - 1.0, 2.0, 2.0), C_HAZARD)
	_draw_lamp(Vector2(-5.0, 5.0), C_BIO if on else C_LAMP_OFF.darkened(0.4))
	if _mark != null:
		_mark.queue_redraw()


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["on"] = on
	d["color"] = color
	d["out_dir"] = out_dir
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	on = bool(d.get("on", on))
	color = int(d.get("color", color)) & 7
	if color == 0:
		color = Beams.R
	out_dir = int(d.get("out_dir", out_dir)) & 7
	_primed = false
	_rebuilt = false
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


func light_memory() -> Dictionary:
	return {"prev": _prev} if _primed else {}


func recall_light(d: Dictionary) -> void:
	_recalled = d.has("prev")
	_prev = bool(d.get("prev", false))


## Байт состояния: включена (бит 0), цвет (биты 1–3), выход (биты 4–6); байт нажатий E.
func _state_byte() -> int:
	return (1 if on else 0) | ((color & 7) << 1) | ((out_dir & 7) << 4)


func _apply_byte(v: int) -> void:
	set_state((v & 1) != 0, (v >> 1) & 7, (v >> 4) & 7)
	_mismatch = 0.0


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(_state_byte())
	b.append(_presses & 0xFF)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 2:
		return -1
	_host_byte = int(b[o])
	var pr: int = int(b[o + 1])
	# Нажали E у хоста — сразу; иначе — своё до LATCH_SYNC_GRACE (импульсы идут у обоих).
	if _host_presses >= 0 and pr != _host_presses:
		_apply_byte(_host_byte)
	elif _host_presses < 0:
		_apply_byte(_host_byte)
	_host_presses = pr
	return o + 2
