class_name Burner
extends MachineBase
## Горелка (ADR-005 § 4–6, #164): жжёт топливо и бьёт лучом своего цвета.
##
## Уголь — красный, медная руда — зелёный, кристалл — синий. Топка до 12 единиц.
## E с топливом в руке загружает всю стопку; с другим топливом — меняет его: прежний
## запас возвращается в рюкзак, новое загорается сразу (плейтест, декабрь 2026: «загрузил
## уголь, хочу положить другое — ничего не происходит»: руда вставала в очередь за
## двенадцатью углями, а это четыре минуты красного луча). E с чем-то ещё — горелка
## говорит, чем её кормят. Пустой рукой — рубильник, чтобы не жечь днём зря (текущая
## единица не сгорает). Рядом с сундуком сама берёт топливо, если в топке меньше двух
## единиц; сундук и тележка кладут топливо в очередь, как раньше.
##
## Тонкий красный луч огонька — приказ «стой», как у рабочих мест (ADR-036): пламя гаснет, начатая
## единица ждёт. С датчиком «ДЕНЬ» горелка жжёт уголь только ночью (схема «Горелка на ночь»). Сильный
## луч другой горелки или коллектора — не приказ: в старых мирах горелки стоят под чужими лучами.

const FUEL_MAX: int = 12
## Как часто смотреть соседние сундуки, с.
const PULL_PERIOD: float = 1.0
## Соседи по стороне — откуда брать топливо.
const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
## E с вещью, которая не горит: чем кормят горелку и какой луч это даёт.
const FUEL_HELP: String = "Горелка жжёт топливо: уголь — красный луч, медная руда — зелёный, кристалл — синий. Пустой лапой E — рубильник."   # i18n: таблица

## Топка: [[item, count], ...] в порядке загрузки. Горит первая единица.
var fuel: Array = []
## Сколько ещё горит текущая единица, с. Выключенный рубильник её не тратит.
var burn_left: float = 0.0
## Цвет текущего пламени (маска Beams). 0 — не горит.
var color: int = 0
## Рубильник. Выключенная горелка топливо не жжёт и луча не даёт.
var enabled: bool = true
## Стоит по приказу: на горелку светит красный луч огонька. Хост и клиент считают луч сами.
var light_stop: bool = false
## Дошёл ли приказ в последнем проходе лучей. В силу он вступает на такте логики: иначе горелка,
## чей луч сам гасит этот огонёк, мигала бы каждый кадр.
var _stop_now: bool = false

var _pull_t: float = 0.0
var _lit: bool = false
var _lit_color: int = 0
var _interact_frame: int = -10

## Прицел после поворота: столько секунд от носика виден пунктир «сюда пойдёт луч», на столько
## клеток. Положений восемь, а куда смотрит погасшая горелка, было видно только по носику в
## три пикселя (плейтест башни, декабрь 2026: «поворачивал наугад»).
const AIM_SEC: float = 1.6
const AIM_CELLS: int = 5
var _aim_t: float = 0.0


func _init() -> void:
	kind = "Burner"
	z_index = 3
	can_turn = true
	# Восемь положений: четыре стороны и четыре диагонали. Не мышь «куда угодно».
	turn_steps = 8
	beam_passer = true   # луч доходит до beam_pass; насквозь не идёт
	beam_logic = true    # и тонкий луч огонька
	beam_end = true


func _process(delta: float) -> void:
	super(delta)
	_aim_t = maxf(0.0, _aim_t - delta)
	if not Net.is_authority():   # СЕТЬ (ADR-002): топливо считает хост, клиент рисует по net_state
		queue_redraw()
		return
	# С прошлым кадром (_lit, _lit_color), не с началом этого: add_fuel, рубильник и сеть
	# меняют пламя между кадрами. Цвет — тоже: догорел уголь, следом медь — луч зелёный.
	var was: bool = _lit
	var was_color: int = _lit_color
	if enabled and not light_stop:
		if burn_left <= 0.0:
			_ignite()
		if burn_left > 0.0:
			burn_left = maxf(0.0, burn_left - delta)
			if burn_left <= 0.0:
				_ignite()
	_pull_t -= delta
	if _pull_t <= 0.0:
		_pull_t = PULL_PERIOD
		_pull_from_chests()
	if burning() != was or (burning() and color != was_color):
		_mark_beam()
	_lit = burning()
	_lit_color = color if _lit else 0
	queue_redraw()


## Горит ли сейчас: рубильник включён, луч не велит стоять и в топке есть пламя.
func burning() -> bool:
	return enabled and not light_stop and burn_left > 0.0 and color != 0


## Луч из носика. Пусто — горелка молчит (нет топлива или выключена).
func beam_emit() -> Array:
	if not burning():
		return []
	var length: int = Balance.BEAM_LEN_WHITE if color == Beams.W else Balance.BEAM_LEN
	return [[dir, color, length]]


## Первая постройка на прямом пути луча — в кого смотрит носик, даже если горелка погасла (null — раньше стена
## или луч туда не достаёт). Углы и стены — как у самого луча (Beams._trace).
func aimed_at() -> MachineBase:
	var step: Vector2i = Beams.DIR[dir & 7]
	var at: Vector2i = cell
	for _k in Balance.BEAM_LEN:
		if step.x != 0 and step.y != 0 and World.is_solid_cell(at + Vector2i(step.x, 0)) \
				and World.is_solid_cell(at + Vector2i(0, step.y)):
			return null
		at += step
		var m = World.machines.get(at)
		if m != null and is_instance_valid(m):
			return m
		if World.is_solid_cell(at):
			return null
	return null


func beam_reset_inputs() -> void:
	_stop_now = false


## Горелка луч не пропускает: носик — источник, не труба. Красный от огонька — «стой»; цвет точный,
## как у рабочих мест: смесь, что идёт мимо по другому делу, горелкой не командует.
func beam_pass(_in_dir: int, c: int) -> Array:
	if (c & 7) == Beams.R and World.beams != null and World.beams.thin_now():
		_stop_now = true
	return []


func logic_step(_tick: int) -> void:
	if light_stop == _stop_now:
		return
	light_stop = _stop_now
	_mark_beam()
	queue_redraw()


## Сколько единиц топлива лежит в топке, не считая той, что уже горит.
func fuel_units() -> int:
	var n: int = 0
	for e in fuel:
		n += int(e[1])
	return n


## Датчику вплотную (ADR-036): полна ли топка и догорает ли последнее (запаса нет).
func sense_full() -> bool:
	return fuel_units() >= FUEL_MAX


func sense_low() -> bool:
	return fuel_units() <= 0


## Принимает только топливо горелки (ключи Balance.FUEL).
func input_accepts(item_id: int) -> bool:
	return Balance.FUEL.has(item_id)


## С конвейера или манипулятора. Возвращает, сколько НЕ принято.
func receive_item(item_id: int, count: int) -> int:
	if not input_accepts(item_id) or count <= 0:
		return count
	var left: int = count - add_fuel(item_id, count)
	return left


## Положить топливо в топку. Возвращает, сколько единиц принято.
func add_fuel(item_id: int, count: int) -> int:
	if not input_accepts(item_id) or count <= 0:
		return 0
	var room: int = FUEL_MAX - fuel_units()
	var take: int = mini(room, count)
	if take <= 0:
		return 0
	var merged: bool = false
	for e in fuel:
		if int(e[0]) == item_id:
			e[1] = int(e[1]) + take
			merged = true
			break
	if not merged:
		fuel.append([item_id, take])
	if burn_left <= 0.0 and enabled:
		_ignite()
		# Зажглась прямо здесь (E с углём, сундук рядом) — луч должен появиться сразу.
		# Раньше _process видел «уже горит» и карту лучей не помечал: луч ждал, пока
		# в мире что-нибудь не копнут (плейтест ботом, ноябрь 2026).
		if burning():
			_mark_beam()
	queue_redraw()
	return take


## Взять единицу из топки и зажечь её. Текущее пламя не трогает.
func _ignite() -> void:
	if burn_left > 0.0 or fuel.is_empty():
		if fuel.is_empty() and burn_left <= 0.0 and color != 0:
			color = 0
		return
	var e: Array = fuel[0]
	e[1] = int(e[1]) - 1
	var item: int = int(e[0])
	if int(e[1]) <= 0:
		fuel.pop_front()
	burn_left = float(Balance.FUEL[item])
	color = _color_of(item)


func _color_of(item: int) -> int:
	return color_of(item)


## Цвет луча от топлива (маска Beams; 0 — не топливо). Его же спрашивает подсказка HUD.
static func color_of(item: int) -> int:
	if item == IDs.I.COAL:
		return Beams.R
	if item == IDs.I.COPPER_ORE:
		return Beams.G
	if item == IDs.I.CRYSTAL:
		return Beams.B
	return 0


## «красный», «зелёный», «синий» — имя луча от топлива ("" — не топливо).
static func beam_word(item: int) -> String:
	var c: int = color_of(item)
	return Tr.word(Beams.NAME[c], true) if c > 0 and c < Beams.NAME.size() else ""


## Лежит или горит ли в горелке другое топливо, не item: E с item его заменит.
func holds_other(item: int) -> bool:
	if burn_left > 0.0 and color != 0 and color != color_of(item):
		return true
	for e in fuel:
		if int(e[0]) != item and int(e[1]) > 0:
			return true
	return false


## Отдых мира (AwayLight, docs/light-flower.md): догоревшая горелка берёт следующую единицу —
## как при игроке, из топки, а топку пополняет из сундука вплотную. Время здесь не идёт: сколько
## единица горит, решает тот, кто считает отдых. true — горит.
func paper_ignite() -> bool:
	if not enabled or raid_stopped or light_stop:
		return false
	if burn_left <= 0.0:
		for _k in 2:
			if fuel_units() >= 2:
				break
			var before: int = fuel_units()
			_pull_from_chests()
			if fuel_units() == before:
				break
		_ignite()
	return burning()


## Раз в секунду: если в топке меньше двух единиц — взять одну из соседнего сундука.
func _pull_from_chests() -> void:
	if fuel_units() >= 2:
		return
	for d in NEIGHBORS:
		var n = World.machines.get(cell + d)
		# Сундук ушедшего хозяина чужой горелке топлива не даёт (Chest.gives_to).
		if not (n is Chest) or not (n as Chest).gives_to(self):
			continue
		var id: int = n.take_any(IDs.I.NONE, input_accepts)
		if id == IDs.I.NONE:
			continue
		add_fuel(id, 1)
		return


func _mark_beam() -> void:
	if World.beams != null:
		World.beams.mark_dirty()


## E: топливо в руке — загрузить всю стопку, пустая рука — рубильник.
## Вызов идёт каждый кадр, пока E зажата; срабатывает один раз на нажатие.
func interact(p) -> void:
	var f: int = Engine.get_physics_frames()
	var fresh: bool = f - _interact_frame > 1
	_interact_frame = f
	if fresh:
		_on_interact(p)


func _on_interact(p) -> void:
	var st: ItemStack = p.inv.selected_stack()
	if not st.is_empty() and input_accepts(st.id):
		if holds_other(st.id):
			_swap_fuel(p, st)
			return
		# Имя и цвет — до того, как стопка уйдёт из лапы: опустевшая ячейка своего id не помнит.
		var item: int = st.id
		var added: int = add_fuel(item, st.count)
		if added > 0:
			p.inv.remove_at(p.inv.selected, added)
			sound_here("craft", -12.0)
			answer(p, Tr.pack("Топливо загружено: %s луч, в топке %d из %d.%s", [beam_word(item), fuel_units(), FUEL_MAX,
					"" if enabled else Tr.word(" Горелка выключена: E пустой лапой — включить.")]), Beams.COLOR[color_of(item)])
		else:
			answer(p, Tr.pack("Топка горелки полна: %d из %d.", [fuel_units(), FUEL_MAX]), Color(1.0, 0.7, 0.4))
		return
	if not st.is_empty():
		# Не топливо: раньше E молчала — и было не понять, почему «ничего не происходит».
		answer(p, FUEL_HELP, Color(1.0, 0.85, 0.6))
		return
	set_enabled(not enabled, p)


## Сменить топливо (E с другим топливом в лапе): прежний запас возвращается в рюкзак — что не
## влезло, падает у горелки, — новая стопка идёт в топку и загорается сразу. Единица, что уже
## горела, пропадает: она начата. Запас возвращаем до того, как стопка уйдёт из лапы: так он
## не ляжет в ту же ячейку, и повторное E не поменяет топливо обратно.
func _swap_fuel(p, st: ItemStack) -> void:
	var item: int = st.id
	var keep: Array = []
	var back: Array = []
	for e in fuel:
		var id: int = int(e[0])
		var n: int = int(e[1])
		if id == item:
			keep.append(e)
		elif n > 0:
			var left: int = int(p.inv.add(id, n))
			if left > 0:
				ItemEntity.drop(id, left, global_position + Vector2(0.0, -4.0))
			back.append(Tr.pack("%s × %d", [Tr.word(DB.item_name(id), true), n]))
	fuel = keep
	burn_left = 0.0
	color = 0
	var added: int = add_fuel(item, st.count)
	if added > 0:
		p.inv.remove_at(p.inv.selected, added)
	p.inv.changed.emit()
	_mark_beam()
	sound_here("craft", -12.0, 1.15)
	var said: Array = [Tr.pack("Горелка: теперь %s — %s луч.", [Tr.word(DB.item_name(item), true), beam_word(item)])]
	if not back.is_empty():
		said.append(Tr.pack(" В рюкзак вернулось: %s.", [Tr.join(back)]))
	if not enabled:
		said.append(Tr.word(" Горелка выключена: E пустой лапой — включить."))
	answer(p, Tr.join(said, ""), Beams.COLOR[color_of(item)])


## Рубильник. Выключение не сжигает текущую единицу — burn_left стоит на паузе.
func set_enabled(on: bool, p = null) -> void:
	if on == enabled:
		return
	enabled = on
	_mark_beam()
	queue_redraw()
	sound_here("power", -10.0, 1.0 if on else 0.7)
	answer(p, Tr.pack("Горелка: %s", [Tr.word("ВКЛ") if on else Tr.word("ВЫКЛ")]),
			Color(0.6, 1.0, 0.6) if on else Color(1.0, 0.7, 0.4))


## Высоты трёх языков топки в момент t (с). То же, что рисует _draw:
## anim_test читает картинку, не свою копию формулы.
func flame_marks(t: float) -> Array:
	var out: Array = []
	if not burning():
		return out
	for m in _flame_rects(t):
		out.append(int(m["rect"].size.y))
	return out


func _flame_rects(t: float) -> Array:
	var out: Array = []
	if not burning() or color <= 0 or color >= Beams.COLOR.size():
		return out
	var hi: Color = Beams.COLOR[color].lightened(0.3)
	for i in 3:
		var h: int = maxi(1, 2 + int(sin(t * 9.0 + float(i)) * 2.0))
		out.append({"rect": Rect2(-3.0 + float(i) * 2.0, 3.0 - float(h), 2.0, float(h)), "color": hi})
	return out


func _draw() -> void:
	var hot: bool = burning()
	var t: float = Time.get_ticks_msec() * 0.001
	_draw_body(BODY, true)
	# Окно топки: точный цвет луча (он в Emission.glow_colors — ночью не тускнеет).
	var flame: Color = C_SOOT
	if hot and color > 0 and color < Beams.COLOR.size():
		flame = Beams.COLOR[color]
	draw_rect(Rect2(-5.0, -3.0, 8.0, 7.0), C_FRAME)
	draw_rect(Rect2(-4.0, -2.0, 6.0, 5.0), flame)
	if hot:
		# Три языка из низа окна: высота дышит, иначе топка — статичный прямоугольник.
		for m in _flame_rects(t):
			draw_rect(m["rect"], m["color"])
	# Носик по направлению: из него бьёт луч. После поворота — пунктир, куда он пойдёт.
	_draw_nozzle()
	_draw_aim()
	# Шкала топлива справа, как у ТЭЦ: доля текущей единицы снизу вверх
	# и короткие деления запаса над ней.
	var gauge: Color = flame if hot else C_LAVA_HI
	if burn_left > 0.0 and color != 0:
		var burn: float = float(Balance.FUEL.get(_burning_item(), Balance.COAL_BURN))
		var f: float = roundf(5.0 * clampf(burn_left / burn, 0.0, 1.0))
		draw_rect(Rect2(5.0, -1.0, 2.0, 5.0), C_SOOT)
		draw_rect(Rect2(5.0, 4.0 - f, 2.0, f), gauge)
	var stock: int = mini(4, fuel_units())
	for i in stock:
		draw_rect(Rect2(5.0, -4.0 - float(i) * 2.0, 2.0, 1.0), gauge)
	# Лампа рубильника: красная — выключена или стоит по лучу, цвет пламени — горит, тёмная — ждёт топлива.
	var lamp: Color = C_SCREEN
	if not enabled or light_stop:
		lamp = C_LAMP_OFF
	elif hot:
		lamp = flame
	_draw_lamp(Vector2(-5.0, -5.0), lamp)


func _on_turned() -> void:
	super()
	_aim_t = AIM_SEC


## Пунктир прицела после поворота: точки по клеткам, куда пойдёт луч, — в координатах
## горелки. До первой стены и не дальше AIM_CELLS. Пусто — не показываем: время вышло или
## горелка горит, и луч виден сам.
func aim_marks() -> Array:
	if _aim_t <= 0.0 or burning():
		return []
	var step: Vector2i = Beams.DIR[dir & 7]
	var out: Array = []
	for k in range(1, AIM_CELLS + 1):
		if World.is_solid_cell(cell + step * k):
			break
		out.append(Vector2(step * k) * float(World.TILE))
	return out


func _draw_aim() -> void:
	var fade: float = clampf(_aim_t / 0.4, 0.0, 1.0)
	for at in aim_marks():
		draw_rect(Rect2(Vector2(at) - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(0.13, 0.1, 0.13, 0.55 * fade))
		draw_rect(Rect2(Vector2(at) - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color(1.0, 0.93, 0.62, 0.95 * fade))


func _draw_nozzle() -> void:
	var tip: Rect2 = Rect2(6.0, -2.0, 3.0, 4.0)
	match dir & 7:
		1:
			tip = Rect2(-2.0, 6.0, 4.0, 3.0)
		2:
			tip = Rect2(-9.0, -2.0, 3.0, 4.0)
		3:
			tip = Rect2(-2.0, -9.0, 4.0, 3.0)
		4:
			tip = Rect2(5.0, 5.0, 3.0, 3.0)    ## вправо-вниз
		5:
			tip = Rect2(-8.0, 5.0, 3.0, 3.0)   ## влево-вниз
		6:
			tip = Rect2(-8.0, -8.0, 3.0, 3.0)  ## влево-вверх
		7:
			tip = Rect2(5.0, -8.0, 3.0, 3.0)   ## вправо-вверх
	draw_rect(tip, C_METAL_D)
	draw_rect(tip.grow(-1.0), C_FRAME)


## Предмет, который сейчас горит (для шкалы). 0 — не знаем, берём уголь.
func _burning_item() -> int:
	if color == Beams.G:
		return IDs.I.COPPER_ORE
	if color == Beams.B:
		return IDs.I.CRYSTAL
	return IDs.I.COAL


func dismantle() -> int:
	_spill_fuel()
	return super()


func _on_destroyed() -> void:
	_spill_fuel()


func _spill_fuel() -> void:
	for e in fuel:
		if int(e[1]) > 0:
			ItemEntity.drop(int(e[0]), int(e[1]), global_position + Vector2(0.0, -4.0))
	fuel.clear()


# ------------------------------------------------------------- СОХРАНЕНИЕ (#37)
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["fuel"] = fuel.duplicate(true)
	d["burn_left"] = burn_left
	d["color"] = color
	d["enabled"] = enabled
	# Отдых мира (AwayLight) считает до первого такта логики: без приказа горелка жгла бы уголь зря.
	if light_stop:
		d["light_stop"] = true
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	fuel.clear()
	var src = d.get("fuel", [])
	if src is Array:
		for e in src:
			if e is Array and e.size() >= 2 and int(e[1]) > 0 and input_accepts(int(e[0])):
				fuel.append([int(e[0]), int(e[1])])
	burn_left = float(d.get("burn_left", burn_left))
	color = int(d.get("color", color)) & 7
	enabled = bool(d.get("enabled", enabled))
	light_stop = bool(d.get("light_stop", false))
	_stop_now = light_stop
	_lit = burning()
	_mark_beam()
	queue_redraw()


# ------------------------------------------------------------- СЕТЬ (ADR-002)
## Байт пламени: цвет — 3 бита, горит — бит 3. Байт запаса — единицы в топке.
## burn_left клиенту для луча не нужен: луч детерминирован по «горит/цвет».
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var flame: int = color & 7
	if burning():
		flame |= 8
	if not enabled:
		flame |= 16
	# dir 0..7 не влезает в два бита базы (биты 2–3 — рубильник генератора).
	# Три старших бита байта пламени были свободны: длина пакета та же,
	# старый пакет с нулями там читается как dir 0..3 из флагов базы.
	flame |= (dir & 7) << 5
	b.append(flame)
	b.append(mini(255, fuel_units()))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 2:
		return -1
	var was: bool = burning()
	var prev: int = color
	color = int(b[o]) & 7
	var lit: bool = (int(b[o]) & 8) != 0
	enabled = (int(b[o]) & 16) == 0
	# Запас клиент не жжёт: одна фиктивная единица, чтобы шкала и «горит» совпали.
	var stock: int = int(b[o + 1])
	fuel.clear()
	if stock > 0:
		fuel.append([_burning_item(), stock])
	burn_left = 1.0 if lit else 0.0
	# Старшие биты байта пламени — dir 0..7. В старом пакете их нет (нули):
	# тогда направление — два бита базы, 0..3. База их для turn_steps = 8 не пишет.
	var packed_dir: int = (int(b[o]) >> 5) & 7
	var d: int = packed_dir if packed_dir != 0 else ((int(b[1]) >> NF_DIR_SHIFT) & 3)
	var turned: bool = d != dir
	if turned:
		dir = d
		_aim_t = AIM_SEC
	if burning() != was or color != prev or turned:
		_mark_beam()
	queue_redraw()
	return o + 2
