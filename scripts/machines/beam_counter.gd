class_name BeamCounter
extends MachineBase
## Счётчик (docs/logic.md, набор 5) — один разряд числа. Каждый импульс луча (зажёгся, с
## любой грани) прибавляет единицу. Цифры кончились — снова ноль, а дальше, в ту сторону,
## куда шёл импульс, уходит короткий тонкий луч: перенос. Соседний счётчик ловит его как
## свой импульс, поэтому три счётчика в ряд — трёхзначное число: «плитка → единицы →
## десятки → сотни».
##
## Основание — сколько у разряда цифр: 10, 2, 8 или 16 (Balance.COUNTER_BASES, ПКМ по
## кругу; счёт при этом начинается с нуля). На экране — цифра и основание мелко справа
## внизу, как в записи 7₁₀. E — обнулить.
##
## Импульс ловится по тактам логики (Beams.clock), вход — прошлое перестроение луча: как у
## защёлки. По сети считает каждый у себя; хост — правда: его цифра приходит net_state, и
## если у клиента иначе дольше LATCH_SYNC_GRACE, клиент берёт хостовую. E и ПКМ хоста (и
## героя клиента — их считает хост) клиент применяет сразу: счётчик нажатий в пакете.

## Цифры 3×5: строка — три бита слева направо. После девятки идут буквы A–F.
const GLYPHS: Array = [
	[7, 5, 5, 5, 7], [2, 6, 2, 2, 7], [7, 1, 7, 4, 7], [7, 1, 7, 1, 7], [5, 5, 7, 1, 1],
	[7, 4, 7, 1, 7], [7, 4, 7, 5, 7], [7, 1, 2, 2, 2], [7, 5, 7, 5, 7], [7, 5, 7, 1, 7],
	[2, 5, 7, 5, 5], [6, 5, 6, 5, 6], [7, 4, 4, 4, 7], [6, 5, 5, 5, 6], [7, 4, 7, 4, 7],
	[7, 4, 7, 4, 4],
]
## Узкая единица для основания: «10» и «16» мелким знаком шириной в шесть пикселей, а не в семь.
const SLIM_ONE: Array = [1, 3, 1, 1, 1]
const DIGITS: String = "0123456789ABCDEF"
const C_DIGIT: Color = Color("#FFE7A0")
const C_BASE: Color = Color("#8FB6D9")

## Цифра разряда: 0 … основание − 1.
var value: int = 0
## Перенос горит: тонкий луч цвета color в сторону out_dir (как Beams.DIR) до такта _carry_until.
var carry: bool = false
var color: int = Beams.R
var out_dir: int = 0
var _carry_until: int = 0
var _in: int = 0
var _in_now: int = 0
var _prev: bool = false
## Вход прочитан хотя бы одним перестроением после постановки или загрузки: до этого фронт
## не ловим — счётчик, поставленный в горящий луч или загруженный, сам не считает.
var _primed: bool = false
var _rebuilt: bool = false
## Был ли вход горящим, известно из файла (recall_light): фронт, не прочитанный до сохранения, цел.
var _recalled: bool = false
## Обнуления и смены основания руками (хост) — клиент видит новое и применяет сразу.
var _presses: int = 0
# --- клиент: последнее состояние хоста
var _host_value: int = -1
var _host_presses: int = -1
var _mismatch: float = 0.0
## Сколько импульсов сосчитано и сколько раз ушёл перенос (проверки, съёмка).
var counted: int = 0
var carries: int = 0


func _init() -> void:
	kind = "Counter"
	z_index = 3
	beam_passer = true
	beam_logic = true
	can_turn = true
	turn_steps = Balance.COUNTER_BASES.size()


## Основание: сколько цифр у разряда (настройка — dir).
func base() -> int:
	return Balance.COUNTER_BASES[posmod(dir, Balance.COUNTER_BASES.size())]


## Цифра знаком: после девятки — буквы.
func digit_text() -> String:
	return DIGITS[clampi(value, 0, DIGITS.length() - 1)]


func beam_reset_inputs() -> void:
	_in = _in_now
	_in_now = 0
	_rebuilt = true


## Вход гаснет в корпусе: дальше идёт только перенос (beam_emit).
func beam_pass(in_dir: int, c: int) -> Array:
	var col: int = c & 7
	if col != 0 and _in_now == 0:
		_in_now = 64 | ((in_dir & 7) << 3) | col
	return []


func logic_step(tick: int) -> void:
	if carry and tick >= _carry_until:
		carry = false
		if World.beams != null:
			World.beams.mark_dirty()
		queue_redraw()
	var lit: bool = _in != 0
	if not _primed:
		if not _rebuilt:
			return
		_primed = true
		if not _recalled:
			_prev = lit
			return
	if lit and not _prev:
		count_one(_in & 7, (_in >> 3) & 7, tick)
	_prev = lit
	if Net.is_authority() or _host_value < 0:
		return
	# Клиент: разошлись с хостом дольше LATCH_SYNC_GRACE — берём хостовое.
	if _host_value != value:
		_mismatch += 1.0 / float(Balance.LOGIC_HZ)
		if _mismatch >= Balance.LATCH_SYNC_GRACE:
			set_value(_host_value)
	else:
		_mismatch = 0.0


## Импульс: плюс один. Цифры кончились — ноль и перенос цветом c в сторону d до такта
## tick + COUNTER_CARRY_TICKS.
func count_one(c: int, d: int, tick: int) -> void:
	counted += 1
	value += 1
	if value >= base():
		value = 0
		carries += 1
		carry = true
		color = c & 7 if (c & 7) != 0 else Beams.R
		out_dir = d & 7
		_carry_until = tick + Balance.COUNTER_CARRY_TICKS
		if World.beams != null:
			World.beams.mark_dirty()
	_mismatch = 0.0
	queue_redraw()


## Поставить цифру (обнуление, загрузка, состояние хоста, съёмка). Перенос при этом гаснет.
func set_value(v: int) -> void:
	var nv: int = clampi(v, 0, base() - 1)
	_mismatch = 0.0
	if nv == value and not carry:
		return
	value = nv
	if carry:
		carry = false
		if World.beams != null:
			World.beams.mark_dirty()
	queue_redraw()


func beam_emit() -> Array:
	if not carry:
		return []
	return [[out_dir, color, Balance.BEAM_LEN_EMBER, true]]


## E — обнулить.
func interact(_p) -> void:
	_presses = (_presses + 1) & 0xFF
	set_value(0)
	sound_here("power", -10.0, 0.8)


## ПКМ — следующее основание; счёт начинается с нуля.
func _on_turned() -> void:
	super()
	_presses = (_presses + 1) & 0xFF
	set_value(0)
	queue_redraw()


func logic_hint() -> String:
	return tr("Счётчик: %s · [E] — ноль · основание %d (ПКМ)") % [digit_text(), base()]


func _draw() -> void:
	# Табло в кремовой раме: цифра крупно, основание мелко справа внизу — запись «7₁₀».
	_draw_body(BODY, true, false)
	draw_rect(Rect2(-7.0, -6.0, 14.0, 12.0), C_SCREEN)
	_draw_glyph(GLYPHS[clampi(value, 0, GLYPHS.size() - 1)], Vector2(-6.0, -5.0), 2.0, C_DIGIT)
	var sub: String = str(base())
	var x: float = 7.0
	for i in range(sub.length() - 1, -1, -1):
		var d: int = sub.unicode_at(i) - 48
		var w: int = 2 if d == 1 else 3
		x -= float(w)
		_draw_glyph(SLIM_ONE if d == 1 else GLYPHS[d], Vector2(x, 1.0), 1.0, C_BASE, w)
		x -= 1.0
	# Перенос: огонёк на кромке — в ту сторону, куда ушёл луч.
	if carry:
		var p: Vector2 = Vector2(Beams.DIR[out_dir & 7]).normalized() * 7.0
		draw_rect(Rect2(p.x - 1.0, p.y - 1.0, 2.0, 2.0), Beams.COLOR[color & 7])


## Знак в пять строк от левого верхнего угла at: строка — w бит слева направо, пиксель знака —
## квадрат со стороной px.
func _draw_glyph(rows: Array, at: Vector2, px: float, col: Color, w: int = 3) -> void:
	for y in 5:
		for x in w:
			if (int(rows[y]) >> (w - 1 - x)) & 1:
				draw_rect(Rect2(at.x + float(x) * px, at.y + float(y) * px, px, px), col)


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["value"] = value
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	carry = false
	value = clampi(int(d.get("value", value)), 0, base() - 1)
	_primed = false
	_rebuilt = false
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


## Перенос, который ещё горит: следующий разряд мог его не прочитать. Такт — от часов забега,
## они в том же файле.
func light_memory() -> Dictionary:
	var d: Dictionary = {"prev": _prev} if _primed else {}
	if carry:
		d["color"] = color
		d["out_dir"] = out_dir
		d["until"] = _carry_until
	return d


func recall_light(d: Dictionary) -> void:
	_recalled = d.has("prev")
	_prev = bool(d.get("prev", false))
	carry = d.has("until")
	color = int(d.get("color", color)) & 7
	out_dir = int(d.get("out_dir", out_dir)) & 7
	_carry_until = int(d.get("until", 0))


## Хвост: цифра (младшие четыре бита) и байт нажатий. Основание — dir в байте флагов базы.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(value & 0x0F)
	b.append(_presses & 0xFF)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 2:
		return -1
	_host_value = int(b[o]) & 0x0F
	var pr: int = int(b[o + 1])
	# Обнулили или сменили основание у хоста — сразу; иначе — своё до LATCH_SYNC_GRACE
	# (импульсы идут у обоих).
	if _host_presses < 0 or pr != _host_presses:
		set_value(_host_value)
	_host_presses = pr
	return o + 2
