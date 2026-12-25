class_name BeamDelay
extends MachineBase
## Задержка (docs/logic.md, пакет 3) — «часики» на проводе. Луч входит с любой грани и
## выходит дальше в ту же сторону, только позже: на 0,1–2 с (Balance.DELAY_TICKS, ПКМ
## или E — по кругу). Импульс проходит целиком, той же длины. Выходит тонким сигнальным
## лучом полной длины огонька — задержка заодно «подзаряжает» длинный провод.
## Цепочка «пианино → задержка → пианино → задержка → …» играет мелодию.
##
## Считает каждый у себя (и хост, и клиент) по тактам логики Beams.clock: в такт —
## вход прошлого перестроения луча в кольцо, на выход — то, что вошло N тактов назад.
## Номер такта у всех один (часы забега), поэтому нота по сети звучит у всех в лад.

## Кольцо входов по тактам: 0 — луча нет, иначе IN_ON | направление << 3 | цвет.
const BUF: int = 32
const IN_ON: int = 64

var _buf: PackedByteArray = PackedByteArray()
var _head: int = 0
## Вход прошлого перестроения и текущего прохода (тот же код, что в кольце).
var _in: int = 0
var _in_now: int = 0
## Что сейчас выходит (код кольца). 0 — выход тёмный.
var out_code: int = 0


func _init() -> void:
	kind = "Delay"
	z_index = 3
	beam_passer = true
	beam_logic = true
	can_turn = true
	turn_steps = Balance.DELAY_TICKS.size()
	_buf.resize(BUF)


## Задержка в тактах и секундах (настройка — dir).
func ticks() -> int:
	return Balance.DELAY_TICKS[posmod(dir, Balance.DELAY_TICKS.size())]


func seconds() -> float:
	return float(ticks()) / float(Balance.LOGIC_HZ)


## «0,5 с» — для подсказки и уведомления.
func seconds_text() -> String:
	return Tr.decimal(tr("%.1f с") % seconds())


func beam_reset_inputs() -> void:
	_in = _in_now
	_in_now = 0


## Вход гаснет в корпусе: дальше идёт только задержанный выход (beam_emit).
func beam_pass(in_dir: int, color: int) -> Array:
	var c: int = color & 7
	if c != 0:
		_in_now = IN_ON | ((in_dir & 7) << 3) | c | (_in_now & 7)
	return []


func logic_step(_tick: int) -> void:
	_buf[_head] = _in
	# Только что вошедшее — это уже «через такт»: задержка N тактов, и в цепочке
	# задержек каждая добавляет ровно N (вход читается перестроением после такта).
	var o: int = _buf[posmod(_head - ticks() + 1, BUF)]
	_head = (_head + 1) % BUF
	if o != out_code:
		out_code = o
		if World.beams != null:
			World.beams.mark_dirty()
		queue_redraw()


func beam_emit() -> Array:
	if (out_code & 7) == 0:
		return []
	return [[(out_code >> 3) & 7, out_code & 7, Balance.BEAM_LEN_EMBER, true]]


## E — то же, что ПКМ: следующая задержка по кругу.
func interact(p) -> void:
	turn()
	sound_here("power", -12.0, 1.2)
	answer(p, Tr.pack("Задержка: %s", [Tr.pack("%.1f с", [seconds()])]), Color(0.95, 0.85, 0.6))


func _on_turned() -> void:
	super()
	queue_redraw()


func logic_hint() -> String:
	return tr("Задержка луча %s · [E] или ПКМ — другая") % seconds_text()


func _draw() -> void:
	# Деревянные часики: циферблат, стрелка показывает задержку, лампа — выход горит.
	draw_rect(Rect2(-7.0, -7.0, 14.0, 14.0), C_FRAME)
	draw_rect(Rect2(-6.0, -6.0, 12.0, 12.0), Color("#8B5A2B"))
	draw_rect(Rect2(-6.0, -6.0, 12.0, 1.0), Color("#B07A44"))
	draw_rect(Rect2(-4.0, -4.0, 8.0, 8.0), C_FRAME)
	draw_rect(Rect2(-3.0, -3.0, 6.0, 6.0), Color("#F2F6FB"))
	# Метки по кругу — сколько положений; своё подсвечено.
	var n: int = Balance.DELAY_TICKS.size()
	var k: int = posmod(dir, n)
	var a: float = -PI * 0.5 + TAU * float(k + 1) / float(n + 1)
	var tip: Vector2 = Vector2(cos(a), sin(a)) * 2.6
	draw_line(Vector2.ZERO, tip, Color("#1B2330"), 1.0)
	draw_rect(Rect2(-0.5, -0.5, 1.0, 1.0), Color("#C0392B"))
	for i in k + 1:
		draw_rect(Rect2(-5.0 + float(i) * 2.0, 5.0, 1.0, 1.0), Color("#FFD86E"))
	var lit: bool = (out_code & 7) != 0
	_draw_lamp(Vector2(5.0, -5.0), Beams.COLOR[out_code & 7] if lit else C_SCREEN)


## Что идёт по часикам: кольцо от старого такта к новому, вход и выход (MachineBase.light_memory).
func light_memory() -> Dictionary:
	if _in == 0 and out_code == 0 and _buf.count(0) == BUF:
		return {}
	return {"buf": _buf.slice(_head) + _buf.slice(0, _head), "in": _in, "out": out_code}


func recall_light(d: Dictionary) -> void:
	var buf: Variant = d.get("buf")
	if not (buf is PackedByteArray) or (buf as PackedByteArray).size() != BUF:
		return
	_buf = (buf as PackedByteArray).duplicate()
	_head = 0
	_in = int(d.get("in", 0)) & 0x7F
	_in_now = _in
	out_code = int(d.get("out", 0)) & 0x7F


## Задержка (0..5) — свой байт: в общем байте флагов помещается только 0..3.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(dir & 7)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	var d: int = posmod(int(b[o]) & 7, Balance.DELAY_TICKS.size())
	if d != dir:
		dir = d
		queue_redraw()
	return o + 1
