class_name WorkCart
extends Workplace
## Тележка (docs/workers.md, этап 1): рабочее место возчика. Котик берёт из сундука за
## спиной тележки и везёт в первую постройку впереди по прямой (до CART_REACH клеток),
## которая это примет: сундук, кормушку, горелку, печку. Что нести, решает приёмник: кормушка
## берёт только лакомства, горелка — только топливо, печка — припасы пирога, поэтому фильтры
## не нужны. Ящик заказа (OrderBox) берёт только заказанное и не больше числа: набран — тележка
## везёт дальше по прямой, а некуда — встаёт: «заказ выполнен».
## ПКМ поворачивает тележку. Цель — на прямой, а идёт котик по дороге (WorkerPath): в обход
## стены, по шахте с этажа на этаж. Ходка тем дольше, чем длиннее дорога.

const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_WOOD_HI: Color = Color("#C89260")
const C_WHEEL: Color = Color("#3A3340")
## Запись тележки после хвоста рабочего места: образец груза u16.
const NET_CART: int = 2
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)

## Образец груза: тележка возит только этот предмет (IDs.I.NONE — всё подряд). Выбирают его
## как верстаку: E у тележки — окно со «всё подряд», вещами из сундука за ней и из рюкзака
## (SamplePanel, ADR-007, этап 0); E с вещью из сундука в лапе — сразу, та же вещь ещё раз —
## снова всё подряд. Без образца в молл наверху ехало всё вперемешку (плейтест, декабрь 2026).
var only: int = IDs.I.NONE
var _dest: Vector2i = Vector2i.ZERO
var _carry_id: int = IDs.I.NONE
var _carry_n: int = 0


func _init() -> void:
	super()   # слушает луч
	kind = "Cart"
	can_turn = true
	z_index = 3


func job_key() -> String:
	return "возит груз на тележке"   # i18n: таблица


func place_key() -> String:
	return "тележка"   # i18n: таблица


## Тележке нужен сундук за спиной и постройка впереди, которая принимает груз.
func setup_word() -> String:
	if source() == null:
		return Tr.word("сзади нет сундука")
	return "" if _has_target() else Tr.word("везти некуда")


## Есть ли впереди (не дальше CART_REACH клеток) постройка, куда возят: сундук или то, что
## принимает предметы. Рабочие места и копилки тележка проезжает.
func _has_target() -> bool:
	return target() != null


## Первая постройка впереди (не дальше CART_REACH клеток), куда возят груз (takes_cargo); null —
## такой нет. По ней же рисуется линия тележки, когда курсор на ней (FarmLinks).
func target() -> MachineBase:
	for k in range(1, Balance.CART_REACH + 1):
		var m = World.machines.get(cell + _ahead() * k)
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or m is Workplace or m is FishPail:
			continue
		if takes_cargo(m):
			return m
	return null


## Постройка, в которую возят груз: сундук или то, что принимает предметы (кормушка, горелка,
## огонёк, пресс, печка). По этому же списку кладёт груз заводной котик (ClockworkConsole).
static func takes_cargo(m) -> bool:
	return m is Chest or m is WormFeeder or m is Burner or m is Ember or m is Press or m is Oven


func _ahead() -> Vector2i:
	return Vector2i(Beams.DIR[dir & 3])


## Куда смотрит прямая тележки: шаг на клетку вперёд (по ней ищут, кто примет груз).
func line_dir() -> Vector2i:
	return _ahead()


## Сундук за спиной тележки (ящик червя червя — тоже сундук).
func source() -> Chest:
	var m = World.machines.get(cell - _ahead())
	if m != null and is_instance_valid(m) and not m.is_queued_for_deletion() and m is Chest:
		return m
	return null


## Возьмёт ли постройка m предмет id.
static func accepts(m, id: int) -> bool:
	if m is Chest:
		return chest_room(m, id)
	return bool(m.input_accepts(id))


## Что из сундука src возьмёт постройка dst: первый подходящий предмет (NONE — ничего).
## want — образец тележки: только этот предмет (NONE — любой).
static func pick(src: Chest, dst, want: int = IDs.I.NONE) -> int:
	for s in src.slots:
		if not s.is_empty() and (want == IDs.I.NONE or s.id == want) and accepts(dst, s.id):
			return s.id
	return IDs.I.NONE


## Что тележка повезёт прямо сейчас: {"why": Why.NONE, "k": клеток до цели, "id": предмет} —
## или {"why": почему везти нечего}. Ничего не берёт: по этому ответу и начинается ходка, и
## работники решают, есть ли тут дело.
func _plan() -> Dictionary:
	var from: Chest = source()
	if from == null:
		return {"why": Why.NO_SOURCE}
	# Сундук ушедшего хозяина чужой тележке не отдаёт (NetLapse.locked_for): иначе замок
	# обходился бы тележкой у запертого сундука.
	if not from.gives_to(self):
		return {"why": Why.LOCKED}
	# Первая постройка впереди, которая что-то из сундука примет.
	var any: bool = false
	var full: bool = false
	var done: bool = false
	var loaded: bool = false
	for s in from.slots:
		if not s.is_empty() and (only == IDs.I.NONE or s.id == only):
			loaded = true
			break
	for k in range(1, Balance.CART_REACH + 1):
		var m = World.machines.get(cell + _ahead() * k)
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or m is Workplace or m is FishPail:
			continue
		# Из сундука ушедшего хозяина его тележка возит только в его же постройки: чужой сундук
		# или горелку, поставленные у неё на пути, она проезжает (NetLapse.cargo_barred).
		if NetLapse.cargo_barred(from, m):
			continue
		any = true
		var id: int = pick(from, m, only)
		if id == IDs.I.NONE:
			if m is OrderBox:
				# Ящик заказа берёт только заказанное: груз в нём заказан и набран — заказ выполнен;
				# не заказан вовсе — этому ящику он не нужен, как лакомство горелке.
				done = done or _order_met(from, m)
			else:
				# Сундук берёт всё: не взял — значит, полон.
				full = full or (loaded and m is Chest)
			continue
		return {"why": Why.NONE, "k": k, "id": id}
	if full:
		return {"why": Why.CHEST_FULL}
	if done:
		return {"why": Why.DONE}
	return {"why": Why.NOTHING if any else Why.NO_TARGET}


## В сундуке from лежит то, что заказано в ящике box (и что возит тележка), — и заказ на это набран.
func _order_met(from: Chest, box: OrderBox) -> bool:
	for s in from.slots:
		if not s.is_empty() and (only == IDs.I.NONE or s.id == only) and box.ordered(s.id):
			return true
	return false


func work_why() -> int:
	return int(_plan()["why"])


func _start_trip() -> void:
	_finish_trip()   # груз прошлой ходки, прерванной сохранением
	var plan: Dictionary = _plan()
	if int(plan["why"]) != Why.NONE:
		_go(St.IDLE, int(plan["why"]))
		return
	var from: Chest = source()
	var k: int = int(plan["k"])
	var id: int = int(plan["id"])
	var c: Vector2i = cell + _ahead() * k
	var m = World.machines.get(c)
	var n: int = 0
	# В ящик заказа — не больше, чем там не хватает: лишнее не катаем туда и обратно.
	var cap: int = mini(Balance.CART_LOAD, (m as OrderBox).wants(id)) if m is OrderBox else Balance.CART_LOAD
	while n < cap and accepts(m, id) and from.take_any(id) == id:
		n += 1
	if n <= 0:
		_go(St.IDLE, Why.NOTHING)
		return
	InvOps.chest_changed(from)
	_dest = c
	_carry_id = id
	_carry_n = n
	trip_cells = _ahead() * k
	# Ходка тем дольше, чем дальше везти: по дороге, а не по прямой (в обход — дольше).
	var road: int = path_cells()
	_leave(Balance.CART_BASE + Balance.CART_PER_CELL * float(road if road > 0 else k))
	_sound("pickup", -14.0, 0.9)


## У приёмника: отдать груз. Что не взяли (или приёмник сняли) — везём обратно.
func _midway() -> void:
	var m = World.machines.get(_dest)
	if m == null or not is_instance_valid(m) or m.is_queued_for_deletion():
		return
	var left: int = _carry_n
	if m is Chest:
		left = stow(m, _carry_id, _carry_n)
		InvOps.chest_changed(m)
	else:
		left = int(m.receive_item(_carry_id, _carry_n))
	_count(_carry_n - left)
	_carry_n = left
	_sound("place", -14.0, 1.1)


## Дома: остаток — обратно в сундук, не влез — на землю у тележки.
func _finish_trip() -> void:
	if _carry_n <= 0:
		return
	var left: int = _carry_n
	var src: Chest = source()
	if src != null:
		left = stow(src, _carry_id, _carry_n, true)
		InvOps.chest_changed(src)
	if left > 0:
		# Сундук набили доверху, пока тележка ездила (класть в запертый сундук можно всем): груз
		# хозяина, которого нет в мире, ждёт его на земле — гостю в лапы не идёт.
		put_out(_carry_id, left, global_position + Vector2(0.0, -6.0), src)
	_carry_n = 0


## Ходку прервали (закат, погас белый луч): груз не пропадает — обратно в сундук. Раньше его
## затирала следующая ходка.
func _go(s: int, w: int) -> void:
	if state == St.WORK and s != St.WORK and _carry_n > 0 and Net.is_authority():
		_finish_trip()
	super(s, w)


func _on_destroyed() -> void:
	if _carry_n > 0 and Net.is_authority():
		put_out(_carry_id, _carry_n, global_position + Vector2(0.0, -6.0), source())
		_carry_n = 0
	super()


## Вещь в лапе героя (IDs.I.NONE — в лапе пусто).
func _shown_by(p) -> int:
	if p == null or not is_instance_valid(p) or p.get("inv") == null:
		return IDs.I.NONE
	var st: ItemStack = p.inv.selected_stack()
	return IDs.I.NONE if st == null or st.is_empty() else int(st.id)


## Годится ли вещь id в образец: такая лежит в сундуке за тележкой — или она уже образец (её
## показывают, чтобы снять). Герой почти всегда что-то держит в лапе: с чем попало E и
## подсказка остаются обычными, образец случайно не поставить.
func _can_sample(id: int) -> bool:
	if id == IDs.I.NONE:
		return false
	if id == only:
		return true
	var from: Chest = source()
	return from != null and Stall.chest_count(from, id) > 0


## E у тележки (хост и одиночная): в лапе хозяина вещь из сундука за тележкой — образец груза,
## тележка возит только её; та же вещь ещё раз — снова всё подряд. Иначе — что тут происходит
## (и погладить работника).
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var shown: int = _shown_by(p)
	if not _can_sample(shown) or (owner_uid >= 0 and not mine(p)):
		super(p)
		return
	if shown == only:
		_set_only(IDs.I.NONE)
		p.tell("Тележка снова возит всё подряд.", Color(0.75, 1.0, 0.7))
	else:
		_set_only(shown)
		p.tell(Tr.pack("Тележка возит только: %s. Покажи ту же вещь ещё раз — и она снова повезёт всё подряд.",
				[Tr.word(DB.item_name(only), true)]), Color(0.75, 1.0, 0.7))


func _set_only(id: int) -> void:
	only = id
	_sound("pickup", -10.0, 1.2)
	if state == St.IDLE:
		_timer = minf(_timer, 0.2)
	queue_redraw()


func takes_sample() -> bool:
	return true


func sample_now() -> int:
	return only


## Окно образца: «всё подряд», вещи из сундука за тележкой, нынешний образец и вещи из рюкзака
## hero — без повторов, по порядку ячеек.
func sample_choices(hero) -> Array:
	var out: Array = [IDs.I.NONE]
	var from: Chest = source()
	if from != null:
		for s in from.slots:
			if not s.is_empty() and not out.has(int(s.id)):
				out.append(int(s.id))
	if only != IDs.I.NONE and not out.has(only):
		out.append(only)
	if hero != null and is_instance_valid(hero) and hero.get("inv") != null:
		for s in hero.inv.slots:
			if s != null and not s.is_empty() and not out.has(int(s.id)):
				out.append(int(s.id))
	return out


## E с вещью из сундука за тележкой (или с нынешним образцом) в лапе меняет образец сразу.
func quick_sample(hero) -> bool:
	return _can_sample(_shown_by(hero))


## Хост и одиночная: образец груза id из окна (IDs.I.NONE — всё подряд). Груз выбирает хозяин
## тележки. Ответ — ключ или Tr.pack.
func set_sample_by(p, id: int) -> String:
	if owner_uid >= 0 and not mine(p):
		return Tr.pack("Груз выбирает хозяин тележки — %s.", [owner_nick if owner_nick != "" else Tr.word("другой игрок")])
	if id == IDs.I.NONE:
		if only == IDs.I.NONE:
			return Tr.word("Тележка и так возит всё подряд.")
		_set_only(IDs.I.NONE)
		return Tr.word("Тележка снова возит всё подряд.")
	if not DB.item_defs.has(id):
		return ""
	if id == only:
		return Tr.pack("Тележка и так возит только: %s.", [Tr.word(DB.item_name(only), true)])
	_set_only(id)
	return Tr.pack("Тележка возит только: %s.", [Tr.word(DB.item_name(only), true)])


## Свободную тележку зовём повернуть в подсказке (на телефоне хвост после « · » плашка
## отрезает сама). У занятой на это нет места: о повороте говорит строка по E. С вещью в лапе
## подсказка говорит, что сделает E: поставит или снимет образец груза.
func logic_hint() -> String:
	var me = Game.player
	var shown: int = _shown_by(me)
	if _can_sample(shown) and (owner_uid < 0 or mine(me)):
		return tr("[E] — возить всё подряд") if shown == only else tr("[E] — возить только: %s") % Tr.lower(Tr.s(DB.item_name(shown)))
	if worker > 0:
		return super()
	return super() + tr(" · ПКМ — повернуть")


func status_pack() -> String:
	var tail: String = Tr.pack(" Возит только: %s.", [Tr.word(DB.item_name(only), true)]) if only != IDs.I.NONE \
			else Tr.word(" Чтобы возила одно — нажми E у тележки и выбери груз.")
	if worker > 0 and state == St.IDLE and (why == Why.NO_TARGET or why == Why.NO_SOURCE):
		return Tr.join([super(), Tr.word(" Тележку можно повернуть: стрелка на столбике — куда везти."), tail], "")
	# Сундук за спиной заперт (NetLapse): он чужой — хозяин в мире или нет (Ф1). Поворот и образец не
	# помогут — нужен свой сундук.
	if worker > 0 and state == St.IDLE and why == Why.LOCKED:
		return Tr.join([super(), Tr.word(" Сундук за тележкой чужой: взять из него нельзя. Поставь за ней свой сундук.")], "")
	return Tr.join([super(), tail], "")


func why_short() -> String:
	if state == St.IDLE and why == Why.NOTHING:
		return tr("нечего везти")
	return super()


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if only != IDs.I.NONE:
		d["only"] = only
	if _carry_n > 0:
		d["cargo"] = [_carry_id, _carry_n]
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var id: int = int(d.get("only", IDs.I.NONE))
	only = id if DB.item_defs.has(id) else IDs.I.NONE
	_carry_n = 0
	var cargo: Variant = d.get("cargo")
	if cargo is Array and (cargo as Array).size() == 2 and DB.item_defs.has(int(cargo[0])):
		_carry_id = int(cargo[0])
		_carry_n = clampi(int(cargo[1]), 0, Balance.CART_LOAD)


## Хвост после хвоста рабочего места: образец груза u16.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_CART)
	b.encode_u16(o, clampi(only, 0, 0xFFFF))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_CART:
		return -1
	var id: int = b.decode_u16(o)
	id = id if DB.item_defs.has(id) else IDs.I.NONE
	if id != only:
		only = id
		queue_redraw()
	return o + NET_CART


func _draw() -> void:
	# Стоянка: столбик со стрелкой, куда везти.
	var ahead: Vector2 = Vector2(_ahead())
	draw_rect(Rect2(-1.0, -2.0, 2.0, 10.0), C_WOOD_D)
	draw_rect(Rect2(-4.0, -6.0, 8.0, 5.0), C_WOOD)
	draw_rect(Rect2(-4.0, -6.0, 8.0, 1.0), C_WOOD_HI)
	var tip: Vector2 = Vector2(0.0, -3.5) + ahead * 2.0
	draw_rect(Rect2(tip - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), Color("#FFE070"))
	draw_rect(Rect2(tip - ahead * 2.0 - Vector2(0.5, 0.5), Vector2(1.0, 1.0)), Color("#FFE070"))
	# Тележка: у стоянки, а в ходке — перед котиком по ходу (туда — с грузом, обратно —
	# пустая). Котик идёт по дороге (worker_spot): по полу катит тележку перед собой, по
	# стене несёт её над головой. Дороги нет — оба идут напрямик «дымовым шагом».
	var icon: bool = has_meta("icon")
	var spot: Dictionary = worker_spot()
	var feet: Vector2 = spot["at"]
	var face: int = int(spot["face"])
	var moving: bool = bool(spot["walk"]) and not icon
	if not moving and ahead.x != 0.0:
		face = int(signf(ahead.x))
	var c: Vector2 = Vector2(1.0, 4.0) if icon else Vector2(7.0, 4.0)
	# Тележку котик берёт только в ходку: пока он идёт сюда с прежнего места, она стоит.
	var hauling: bool = moving and state == St.WORK
	if hauling:
		c = Vector2(feet.x, feet.y - 26.0) if bool(spot["climb"]) else Vector2(feet.x + 11.0 * float(face), feet.y - 4.0)
		if in_wall(feet):
			# В стене тележки не видно, как и котика: «дымовой шаг» (Workplace._draw_smoke).
			_draw_smoke(feet)
			return
	draw_rect(Rect2(c.x - 6.0, c.y - 3.0, 12.0, 5.0), C_WOOD_D)
	draw_rect(Rect2(c.x - 5.0, c.y - 2.0, 10.0, 3.0), C_WOOD)
	draw_rect(Rect2(c.x - 6.0, c.y - 3.0, 12.0, 1.0), C_WOOD_HI)
	draw_rect(Rect2(c.x - 5.0, c.y + 2.0, 3.0, 2.0), C_WHEEL)
	draw_rect(Rect2(c.x + 2.0, c.y + 2.0, 3.0, 2.0), C_WHEEL)
	var loaded: bool = icon or (state == St.WORK and not _returning())
	if loaded:
		var col: Color = DB.item_color(_carry_id) if _carry_id != IDs.I.NONE and Net.is_authority() else Color("#8E9AA8")
		draw_rect(Rect2(c.x - 4.0, c.y - 6.0, 8.0, 3.0), col)
		draw_rect(Rect2(c.x - 4.0, c.y - 6.0, 8.0, 1.0), col.lightened(0.3))
	if icon:
		return
	# Котик толкает тележку сзади по ходу.
	_draw_worker(feet, face, Color(0, 0, 0, 0), hauling)
	# Образец груза — табличкой над столбиком (своим слоем): издали видно, что возит эта тележка.
	if PixelCanvas.can_draw():
		refresh_plate()


## Табличка образца груза над столбиком (MachineBase.plate_rect).
func plate_rect() -> Rect2:
	return Rect2(-6.0, -20.0, 12.0, 12.0) if only != IDs.I.NONE and not has_meta("icon") else Rect2()


## Образец на табличке (слой таблички, MachineBase.draw_plate). Рядом другие таблички — лесенкой
## (MachinePlates): поднятая стоит без ножки.
func draw_plate(ci: CanvasItem, r: Rect2, lift: float) -> void:
	var tex: Texture2D = DB.item_texture(only)
	if tex == null:
		return
	ci.draw_rect(Rect2(r.position - Vector2(0.0, lift), r.size), C_PLATE)
	if lift <= 0.0:
		ci.draw_rect(Rect2(-1.0, -8.0, 2.0, 2.0), C_PLATE)
	ci.draw_texture_rect(tex, Rect2(r.position + Vector2(2.0, 2.0 - lift), Vector2(8.0, 8.0)), false)
