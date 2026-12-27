class_name Ember
extends MachineBase
## Огонёк (docs/logic.md) — «батарейка» логики на лучах. Тонкий сигнальный луч
## (ниточка) своего цвета: красный, зелёный или синий — E пустой рукой меняет цвет.
##
## Почти вечный: один уголь горит EMBER_COAL_SECONDS (10 минут), в топке до
## EMBER_FUEL_MAX; рядом сундук — сам берёт уголь. Днём под открытым небом горит от
## солнца и уголь не тратит. Зато слабый: луч не светит, маяк, ядро, грядку и
## накопитель не кормит — только логику (стекло, заслонку, рычаг, кнопку, дверь на
## луче, зеркала, призму и смеситель). Поэтому ночную оборону он не заменяет.

const COLORS: Array[int] = [Beams.R, Beams.G, Beams.B]
const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
const SKY_PERIOD: float = 0.5
const PULL_PERIOD: float = 1.0

## Цвет луча (маска Beams): R, G или B.
var color: int = Beams.R
## Угля в топке (не считая того, что горит).
var coal: int = 0
## Сколько ещё горит текущий уголь, с.
var burn_left: float = 0.0
## Хост: над огоньком небо и день — горит от солнца.
var sunny: bool = false

var _sky_open: bool = false
var _sky_t: float = 0.0
var _pull_t: float = 0.0
var _lit: bool = false
## Клиент: «горит» и «солнце» — биты хоста (net_state).
var _net_lit: bool = false


func _init() -> void:
	kind = "Ember"
	z_index = 3
	can_turn = true


func _ready() -> void:
	_check_sky()


func _process(delta: float) -> void:
	super(delta)
	if not Net.is_authority():   # СЕТЬ: уголь и солнце считает хост, клиент рисует по net_state
		queue_redraw()
		return
	_sky_t -= delta
	if _sky_t <= 0.0:
		_sky_t = SKY_PERIOD
		_check_sky()
	sunny = _sky_open and Game.daylight() >= Balance.COLLECTOR_MIN_DAYLIGHT
	if not sunny:
		if burn_left <= 0.0 and coal > 0:
			coal -= 1
			burn_left = Balance.EMBER_COAL_SECONDS
		if burn_left > 0.0:
			burn_left = maxf(0.0, burn_left - delta)
	_pull_t -= delta
	if _pull_t <= 0.0:
		_pull_t = PULL_PERIOD
		_pull_from_chests()
	var on: bool = lit()
	if on != _lit:
		_lit = on
		_mark_beam()
	queue_redraw()


## Горит ли: от солнца или от угля. Клиент — бит хоста.
func lit() -> bool:
	if not Net.is_authority():
		return _net_lit
	return not raid_stopped and (sunny or burn_left > 0.0 or coal > 0)


## Тонкий луч из носика (четвёртое поле — faint: логика видит, свет и маяк — нет).
func beam_emit() -> Array:
	if not lit():
		return []
	return [[dir, color, Balance.BEAM_LEN_EMBER, true]]


func beam_pass(_in_dir: int, _color: int) -> Array:
	return []


## Датчику вплотную (ADR-036): полна ли топка углём и пуста ли.
func sense_full() -> bool:
	return coal >= Balance.EMBER_FUEL_MAX


func sense_low() -> bool:
	return coal <= 0


func input_accepts(item_id: int) -> bool:
	return item_id == IDs.I.COAL


## Сколько угля принято (остальное не влезло).
func add_coal(count: int) -> int:
	var take: int = mini(count, Balance.EMBER_FUEL_MAX - coal)
	if take <= 0:
		return 0
	coal += take
	if not _lit and lit():
		_lit = true
		_mark_beam()
	queue_redraw()
	return take


func receive_item(item_id: int, count: int) -> int:
	if not input_accepts(item_id):
		return count
	return count - add_coal(count)


func _pull_from_chests() -> void:
	if coal >= 2:
		return
	for d in NEIGHBORS:
		var n = World.machines.get(cell + d)
		# Сундук ушедшего хозяина чужому огоньку угля не даёт (Chest.gives_to).
		if not (n is Chest) or not (n as Chest).gives_to(self):
			continue
		var id: int = n.take_any(IDs.I.NONE, input_accepts)
		if id != IDs.I.NONE:
			add_coal(1)
			return


## E: уголь в руке — в топку; пустая рука — следующий цвет.
func interact(p) -> void:
	var st: ItemStack = p.inv.selected_stack()
	if not st.is_empty() and input_accepts(st.id):
		var added: int = add_coal(st.count)
		if added > 0:
			p.inv.remove_at(p.inv.selected, added)
			sound_here("craft", -12.0)
			answer(p, Tr.pack("Уголь в огоньке: %d из %d. Один горит 10 минут.", [coal, Balance.EMBER_FUEL_MAX]),
					Beams.COLOR[color])
		else:
			answer(p, Tr.word("Топка огонька полна."), Color(1.0, 0.7, 0.4))
		return
	set_color(COLORS[(COLORS.find(color) + 1) % COLORS.size()])
	sound_here("power", -12.0, 1.3)
	answer(p, Tr.pack("Огонёк: %s луч", [Tr.word(Beams.NAME[color], true)]), Beams.COLOR[color])


func set_color(c: int) -> void:
	if not COLORS.has(c) or c == color:
		return
	color = c
	_mark_beam()
	queue_redraw()


## Подсказка у огонька (HUD): что сделает E. Уголь в лапе — E подкинет его, иначе сменит
## цвет. Прежняя строка называла оба дела сразу и не влезала в плашку ПК: счёт угля обрывался
## на «угл…», а про поворот (ПКМ) в ней не было ни слова. Помятый налётом не горит — это важнее.
func logic_hint() -> String:
	if raid_stopped:
		return Tr.s("Огонёк помят: почини камнем или хламом")
	var me = Game.player
	var held: int = IDs.I.NONE
	if me != null and is_instance_valid(me) and me.get("inv") != null:
		held = int(me.inv.selected_stack().id)
	return hint_for(color, coal, sunny and Net.is_authority(), held != IDs.I.NONE and input_accepts(held))


static func hint_for(beam: int, coal_n: int, sun: bool, coal_in_paw: bool) -> String:
	if coal_in_paw:
		return Tr.s("[E] — подкинуть уголь: в топке %d из %d") % [coal_n, Balance.EMBER_FUEL_MAX]
	return Tr.s("[E] — цвет: %s · ПКМ — повернуть · %s") % [Tr.lower(Tr.s(Beams.NAME[beam])), Tr.s("солнце") if sun else Tr.s("угля %d") % coal_n]


func _check_sky() -> void:
	_sky_open = sky_over(cell)


## Открыто ли небо над клеткой c: огонёк там днём горит от солнца.
static func sky_over(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y):
		return false
	for y in range(0, c.y):
		if DB.tile_solid(World.get_tile(c.x, y)):
			return false
	return true


## Столбец над огоньком изменился (World.set_tile) — небо пересчитать сразу.
func note_column(x: int) -> void:
	if x == cell.x:
		_check_sky()


func _mark_beam() -> void:
	if World.beams != null:
		World.beams.mark_dirty()


func _on_turned() -> void:
	super()
	queue_redraw()


func dismantle() -> int:
	_spill()
	return super()


func _on_destroyed() -> void:
	_spill()


func _spill() -> void:
	if coal > 0 and Net.is_authority():
		ItemEntity.drop(IDs.I.COAL, coal, global_position + Vector2(0.0, -4.0))
	coal = 0


func _draw() -> void:
	var on: bool = lit()
	var t: float = float(Time.get_ticks_msec()) * 0.001
	var flame: Color = Beams.COLOR[color]
	# Фонарик-подсвечник: тёмная рамка, стеклянный колпак, внутри — язычок пламени.
	draw_rect(Rect2(-6.0, 2.0, 12.0, 6.0), C_FRAME)
	draw_rect(Rect2(-5.0, 3.0, 10.0, 4.0), C_METAL_D)
	draw_rect(Rect2(-5.0, -7.0, 10.0, 10.0), C_FRAME)
	draw_rect(Rect2(-4.0, -6.0, 8.0, 8.0), C_SCREEN if not on else flame.darkened(0.55))
	if on:
		var h: float = 4.0 + roundf(sin(t * 7.0) * 1.0)
		draw_rect(Rect2(-1.0, 1.0 - h, 3.0, h), flame)
		draw_rect(Rect2(0.0, 1.0 - h - 1.0, 1.0, 1.0), flame.lightened(0.5))
	# Носик по направлению — оттуда тонкий луч.
	var tip: Rect2 = Rect2(5.0, -3.0, 3.0, 3.0)
	match dir & 3:
		1:
			tip = Rect2(-1.0, 7.0, 3.0, 2.0)
		2:
			tip = Rect2(-8.0, -3.0, 3.0, 3.0)
		3:
			tip = Rect2(-1.0, -9.0, 3.0, 2.0)
	draw_rect(tip, C_METAL_D)
	draw_rect(tip.grow(-1.0) if tip.size.x > 2.0 and tip.size.y > 2.0 else tip, flame if on else C_FRAME)
	# Солнце (горит даром) или запас угля точками.
	if sunny and on:
		draw_rect(Rect2(-6.0, -10.0, 2.0, 2.0), C_LAVA_HI)
	else:
		for i in mini(4, coal):
			draw_rect(Rect2(-5.0 + float(i) * 3.0, 6.0, 2.0, 1.0), C_SOOT if not on else flame)


# ------------------------------------------------------------- СОХРАНЕНИЕ
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["color"] = color
	d["coal"] = coal
	d["burn_left"] = burn_left
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var c: int = int(d.get("color", color))
	color = c if COLORS.has(c) else Beams.R
	coal = clampi(int(d.get("coal", coal)), 0, Balance.EMBER_FUEL_MAX)
	burn_left = maxf(0.0, float(d.get("burn_left", burn_left)))
	_check_sky()
	_lit = false
	_mark_beam()
	queue_redraw()


# ------------------------------------------------------------- СЕТЬ
## Байт: цвет — 3 бита, горит — бит 3, солнце — бит 4. Байт угля.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var f: int = color & 7
	if lit():
		f |= 8
	if sunny:
		f |= 16
	b.append(f)
	b.append(mini(255, coal))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 2:
		return -1
	var was_lit: bool = _net_lit
	var was_color: int = color
	var c: int = int(b[o]) & 7
	color = c if COLORS.has(c) else color
	_net_lit = (int(b[o]) & 8) != 0
	sunny = (int(b[o]) & 16) != 0
	coal = int(b[o + 1])
	if _net_lit != was_lit or color != was_color:
		_mark_beam()
	queue_redraw()
	return o + 2
