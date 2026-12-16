class_name Oven
extends MachineBase
## Печка (docs/cats.md, «Пирог своими лапами»; хотелка детей): печёт вишнёвый пирог из муки,
## яйца, плодов и угля. E у печки закладывает из рюкзака припасы на один пирог — ровно то,
## чего в печке недостаёт; если в рюкзаке чего-то нет, печка ничего не берёт и говорит, чего
## не хватает и где это взять. Пирог печётся OVEN_BAKE_TIME секунд; готовый ложится в сундук
## рядом (как у верстака: не дальше WORK_CHEST_CELLS клеток), а без сундука падает у печки.
##
## Припасы возит и тележка (WorkCart): печка принимает их, пока каждого не наберётся на
## OVEN_SETS пирогов. Сняли печку — припасы и пирог, что был в работе, падают на землю.
## Плод — вишня, а в краю, где сакуры не растут, годится и местный (Biomes.local_item): шишка
## или гриб. Печь пекарни Города котиков (HouseInterior.bake) печёт по тому же рецепту, сразу.
## Считает хост; клиенту — один байт: печётся ли пирог и на сколько пирогов припасов.

const NET_TAIL: int = 1
const C_OUT: Color = Color("#3A2420")
const C_BRICK: Color = Color("#B5654A")
const C_BRICK_D: Color = Color("#8A4636")
const C_BRICK_HI: Color = Color("#D48A66")
const C_MOUTH: Color = Color("#2A1814")
const C_FIRE: Color = Color("#FF8A2A")
const C_FIRE_HI: Color = Color("#FFE27A")
const C_CRUST: Color = Color("#E0A458")
const C_SACK: Color = Color("#F4EBD8")
const C_SMOKE: Color = Color("#DAD4CC")

## Где взять то, чего не хватило на пирог.
# i18n: таблица
const WHERE: Dictionary = {
	IDs.I.FLOUR: "мука — из колосков, лапками",
	IDs.I.EGG: "яйца — в гнёздах пыхтунов",
	IDs.I.CHERRY: "вишни — на сакурах",
	IDs.I.COAL: "уголь — в земле",
}

## Припасы в печке, что ещё не пошли в пирог: предмет → сколько.
var stock: Dictionary = {}
## Пирог печётся; job — сколько секунд он уже в печи (0..OVEN_BAKE_TIME).
var baking: bool = false
var job: float = 0.0
## Пирогов испечено (для сценариев).
var made: int = 0
## Хост: что ушло на пирог в работе ({предмет: сколько}) — вернётся, если печку снимут.
var _in_work: Dictionary = {}
## Клиент: на сколько пирогов припасов (у хоста — sets()).
var _net_sets: int = 0


func _init() -> void:
	kind = "Oven"
	z_index = 3


# ------------------------------------------------------------------ РЕЦЕПТ

## Плоды, что годятся в пирог в этом краю: местный (вишня; без сакур — шишка или гриб) и
## вишня, если её сюда привезли. Первый — тот, что называет подсказка.
static func fruits() -> Array:
	var local: int = Biomes.local_item(World.biome, IDs.I.CHERRY)
	return [IDs.I.CHERRY] if local == IDs.I.CHERRY else [local, IDs.I.CHERRY]


## Рецепт пирога по порядку закладки: [[предметы на выбор], сколько].
static func recipe() -> Array:
	return [
		[[IDs.I.FLOUR], Balance.PIE_FLOUR],
		[[IDs.I.EGG], Balance.PIE_EGGS],
		[fruits(), Balance.PIE_CHERRIES],
		[[IDs.I.COAL], Balance.PIE_COAL],
	]


## Все предметы, что идут в пирог в этом краю.
static func part_ids() -> Array:
	var out: Array = []
	for part in recipe():
		out.append_array(part[0])
	return out


## «мука, яйцо, вишня × 2 и уголь» (last — чем отделить последнее: « и » или «, »; пусто — « и »
## на языке игрока).
static func needs_text(last: String = "") -> String:
	var rows: Array = []
	for part in recipe():
		rows.append([int(part[0][0]), int(part[1])])
	return list_text(rows, last)


## Перечень [[предмет, сколько], ...] словами: «мука и вишня × 2». Пустой last — « и ».
static func list_text(rows: Array, last: String = "") -> String:
	if last == "":
		last = Tr.s(" и ")
	var parts: PackedStringArray = PackedStringArray()
	for row in rows:
		var n: int = int(row[1])
		parts.append(Tr.s(DB.item_name(int(row[0]))).to_lower() + (" × %d" % n if n > 1 else ""))
	if parts.size() <= 1:
		return "".join(parts)
	return ", ".join(parts.slice(0, parts.size() - 1)) + last + parts[parts.size() - 1]


## То же для Tr.pack: названия и связку « и » переведёт тот, кому строку покажут. last, как у
## list_text: пустой — « и » (слово каталога), иначе — как есть («, » у подсказки).
static func list_word(rows: Array, last: String = "") -> String:
	var parts: Array = []
	for row in rows:
		var n: int = int(row[1])
		var name: String = Tr.word(DB.item_name(int(row[0])), true)
		parts.append(Tr.join([name, " × %d" % n], "") if n > 1 else name)
	if parts.size() <= 1:
		return Tr.join(parts, "")
	var tail: String = Tr.word(" и ") if last == "" else last
	return Tr.join([Tr.join(parts.slice(0, parts.size() - 1)), tail, parts[parts.size() - 1]], "")


## Состав пирога словами для Tr.pack.
static func needs_word(last: String = "") -> String:
	var rows: Array = []
	for part in recipe():
		rows.append([int(part[0][0]), int(part[1])])
	return list_word(rows, last)


## «1 пирог», «3 пирога», «5 пирогов».
static func pies_text(n: int) -> String:
	return "%d %s" % [n, Tr.n(n, ["пирог", "пирога", "пирогов"])]


## То же для Tr.pack: число и слово по числу выберет тот, кому строку покажут.
static func pies_word(n: int) -> String:
	return Tr.join([n, Tr.plural(n, ["пирог", "пирога", "пирогов"])], " ")


static func _held(counts: Dictionary, ids: Array) -> int:
	var n: int = 0
	for id in ids:
		n += int(counts.get(int(id), 0))
	return n


## Что взять из рюкзака inv, чтобы припасов (вместе с тем, что уже лежит, — have) стало на
## sets пирогов: {"take": [[предмет, сколько], ...], "lack": [[предмет, сколько], ...]}.
## lack не пуст — в рюкзаке не хватает: тогда не берут ничего.
static func plan(inv: Inventory, have: Dictionary = {}, sets_wanted: int = 1) -> Dictionary:
	var take: Array = []
	var lack: Array = []
	for part in recipe():
		var ids: Array = part[0]
		var left: int = sets_wanted * int(part[1]) - _held(have, ids)
		for id in ids:
			var n: int = mini(left, inv.count_of(int(id)))
			if n > 0:
				take.append([int(id), n])
				left -= n
		if left > 0:
			lack.append([int(ids[0]), left])
	return {"take": take, "lack": lack}


## Строка герою: что нужно на пирог, чего не хватает (lack из plan) и где это взять.
static func lack_line(lack: Array) -> String:
	return Tr.shown(lack_pack(lack))


## То же для Tr.pack: печка и печь пекарни говорят это и герою клиента — переведёт он сам.
## Первая подсказка «где взять» — с заглавной.
static func lack_pack(lack: Array) -> String:
	var tips: Array = []
	for row in lack:
		if WHERE.has(int(row[0])):
			tips.append(Tr.word(String(WHERE[int(row[0])]), false, tips.is_empty()))
	var tail: String = Tr.join([" ", Tr.join(tips, "; "), "."], "") if not tips.is_empty() else ""
	return Tr.pack("Для пирога нужно: %s. Не хватает: %s.%s", [needs_word(), list_word(lack), tail])


# ------------------------------------------------------------------ ПРИПАСЫ

## На сколько пирогов в печке припасов (не считая того, что печётся).
func sets() -> int:
	if not Net.is_authority():
		return _net_sets
	var n: int = Balance.OVEN_SETS
	for part in recipe():
		n = mini(n, _held(stock, part[0]) / int(part[1]))
	return n


## Сколько ещё предмета id возьмёт печка: каждого припаса — не больше чем на OVEN_SETS пирогов.
func room_for(id: int) -> int:
	for part in recipe():
		if (part[0] as Array).has(id):
			return maxi(0, Balance.OVEN_SETS * int(part[1]) - _held(stock, part[0]))
	return 0


func input_accepts(item_id: int) -> bool:
	return room_for(item_id) > 0


## Тележка, раздатчик, E издали с припасом в лапе: берёт столько, сколько ещё влезет.
func receive_item(item_id: int, count: int) -> int:
	if not Net.is_authority() or count <= 0:
		return count
	var take: int = mini(count, room_for(item_id))
	if take <= 0:
		return count
	stock[item_id] = int(stock.get(item_id, 0)) + take
	queue_redraw()
	return count - take


## E у печки (хост и одиночная): заложить из рюкзака припасы на ещё один пирог.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var inv: Inventory = p.get("inv")
	if inv == null:
		return
	if raid_stopped:
		p.tell(Tr.pack("Печка стоит после налёта. %s.", [Tr.word(REPAIR_AFTER_RAID)]), Color(1.0, 0.8, 0.6))
		return
	var ready: int = sets()
	if ready >= Balance.OVEN_SETS:
		p.tell(Tr.pack("Печка полна: припасов на %s. Пироги испекутся один за другим.", [pies_word(ready)]),
				Color(1.0, 0.85, 0.6))
		return
	var todo: Dictionary = plan(inv, stock, ready + 1)
	if not (todo["lack"] as Array).is_empty():
		p.tell(lack_pack(todo["lack"]), Color(1.0, 0.85, 0.6))
		return
	for row in todo["take"]:
		inv.remove_id(int(row[0]), int(row[1]))
		stock[int(row[0])] = int(stock.get(int(row[0]), 0)) + int(row[1])
	_sound("place", -10.0, 0.9)
	if baking:
		p.tell(Tr.pack("Заложено! В печке припасов ещё на %s — испекутся следом.", [pies_word(sets())]),
				Color(0.75, 1.0, 0.7))
	else:
		_start()
		p.tell(Tr.pack("Заложено! Пирог испечётся через %d секунд — и выпадет у печки.", [int(Balance.OVEN_BAKE_TIME)]),
				Color(0.75, 1.0, 0.7))
	queue_redraw()


# ------------------------------------------------------------------ ВЫПЕЧКА

func _process(delta: float) -> void:
	super(delta)
	# СЕТЬ (ADR-002): печёт хост. Клиент рисует по net_state.
	if not Net.is_authority() or raid_stopped:
		return
	if not baking and sets() > 0:
		_start()
	if not baking:
		return
	job += delta
	progress = clampf(job / maxf(Balance.OVEN_BAKE_TIME, 0.001), 0.0, 1.0)
	if job >= Balance.OVEN_BAKE_TIME:
		_finish()


## Набор уходит из припасов в печь: местный плод — первым, привозная вишня — потом.
func _start() -> void:
	if baking or sets() <= 0:
		return
	_in_work = {}
	for part in recipe():
		var left: int = int(part[1])
		for id in part[0]:
			var n: int = mini(left, int(stock.get(int(id), 0)))
			if n <= 0:
				continue
			stock[int(id)] = int(stock[int(id)]) - n
			if int(stock[int(id)]) <= 0:
				stock.erase(int(id))
			_in_work[int(id)] = int(_in_work.get(int(id), 0)) + n
			left -= n
	baking = true
	job = 0.0
	progress = 0.0
	anim = 1.0
	_sound("craft", -12.0, 0.8)
	queue_redraw()


## Пирог готов: в сундуки рядом, ближние первыми; сундуков нет или полны — на землю у печки.
func _finish() -> void:
	baking = false
	job = 0.0
	progress = 0.0
	_in_work = {}
	made += 1
	var left: int = 1
	for m in Workplace.chests_near(cell):
		# Пока того, кто поставил печку, нет в мире, пирог идёт в его сундуки и в ничьи: чужой
		# сундук, подставленный ближе, печка пропускает (NetLapse.stranger_to).
		if NetLapse.stranger_to(self, m):
			NetLapse.tell_skipped(self, m)
			continue
		# Сундук соседа по миру закрыт: пирог из него потом не забрать — печка его пропускает.
		if (m as Chest).neighbour() != null:
			continue
		left = Workplace.stow(m, IDs.I.PIE, left)
		if left <= 0:
			InvOps.chest_changed(m)
			break
	if left > 0:
		put_out(IDs.I.PIE, left, global_position + Vector2(0.0, -6.0))
	anim = 1.0
	_sound("gondola_bell", -10.0, 1.3)
	queue_redraw()


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


## Сняли печку — припасы и то, что ушло на пирог в работе, падают на землю.
func _on_destroyed() -> void:
	for src in [stock, _in_work]:
		for id in (src as Dictionary).keys():
			if int(src[id]) > 0:
				ItemEntity.drop(int(id), int(src[id]), global_position + Vector2(0.0, -4.0))
	stock = {}
	_in_work = {}
	baking = false
	job = 0.0
	progress = 0.0


func has_time_animation() -> bool:
	return baking


# ------------------------------------------------------------------ СТРОКИ

## Подсказка над хотбаром (ET_LOGIC): читает и клиент — только то, что ходит по сети. Вместе
## с хвостом « · [X] — забрать» входит в плашку ПК (сценарий hint_fit).
func logic_hint() -> String:
	if raid_stopped:
		return tr("Печка стоит: почини камнем или хламом")
	if not baking:
		return tr("[E] — в печку: %s") % needs_text(", ")
	var pct: int = int(round(progress * 100.0))
	if sets() >= Balance.OVEN_SETS:
		return tr("Пирог печётся: %d %%. Печка полна") % pct
	return tr("[E] — заложить ещё. Пирог печётся: %d %%") % pct


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var icon: bool = has_meta("icon")
	var lit: bool = baking or icon
	var t: float = Time.get_ticks_msec() * 0.001
	# Труба за сводом: справа, с тёмной шапкой.
	draw_rect(Rect2(2.0, -13.0, 5.0, 8.0), C_OUT)
	draw_rect(Rect2(3.0, -12.0, 3.0, 7.0), C_BRICK_D)
	draw_rect(Rect2(3.0, -12.0, 1.0, 7.0), C_BRICK)
	draw_rect(Rect2(1.0, -14.0, 7.0, 2.0), C_OUT)
	# Кирпичный свод: низ — во всю клетку, верх — уже на пиксель с каждой стороны.
	draw_rect(Rect2(-8.0, -4.0, 16.0, 12.0), C_OUT)
	draw_rect(Rect2(-7.0, -7.0, 14.0, 4.0), C_OUT)
	draw_rect(Rect2(-7.0, -3.0, 14.0, 10.0), C_BRICK)
	draw_rect(Rect2(-6.0, -6.0, 12.0, 3.0), C_BRICK)
	draw_rect(Rect2(-6.0, -6.0, 12.0, 1.0), C_BRICK_HI)
	# Швы кладки: ряды и вразбежку — стыки.
	for row in 3:
		var y: float = -3.0 + float(row) * 4.0
		draw_rect(Rect2(-7.0, y, 14.0, 1.0), C_BRICK_D)
		var shift: float = 0.0 if row % 2 == 0 else 2.0
		for k in 4:
			var x: float = -6.0 + shift + float(k) * 4.0
			if x < 7.0:
				draw_rect(Rect2(x, y + 1.0, 1.0, 3.0), C_BRICK_D)
	# Устье: тёмная арка; когда печётся — огонь снизу и румяный пирог над ним.
	draw_rect(Rect2(-5.0, -2.0, 10.0, 9.0), C_OUT)
	draw_rect(Rect2(-4.0, -3.0, 8.0, 1.0), C_OUT)
	draw_rect(Rect2(-4.0, -1.0, 8.0, 8.0), C_MOUTH)
	draw_rect(Rect2(-3.0, -2.0, 6.0, 1.0), C_MOUTH)
	if lit:
		var lick: float = 0.0 if icon else roundf(sin(t * 9.0))
		draw_rect(Rect2(-4.0, 5.0, 8.0, 2.0), C_FIRE)
		draw_rect(Rect2(-3.0, 4.0 - maxf(lick, 0.0), 2.0, 2.0), C_FIRE)
		draw_rect(Rect2(1.0, 4.0 + minf(lick, 0.0), 2.0, 2.0), C_FIRE)
		draw_rect(Rect2(-1.0, 5.0, 2.0, 1.0), C_FIRE_HI)
		draw_rect(Rect2(-3.0, 1.0, 6.0, 2.0), C_OUT)
		draw_rect(Rect2(-2.0, 1.0, 4.0, 1.0), C_CRUST)
		draw_rect(Rect2(-1.0, 0.0, 2.0, 1.0), C_CRUST)
	# Мешочки муки на своде, слева от трубы: на сколько пирогов ещё припасов (до четырёх).
	var waiting: int = 2 if icon else sets()
	for k in mini(waiting, 4):
		var sx: float = -7.0 + float(k) * 2.0
		draw_rect(Rect2(sx, -10.0, 3.0, 4.0), C_OUT)
		draw_rect(Rect2(sx + 1.0, -9.0, 1.0, 2.0), C_SACK)
	# Дым из трубы: три клубка всплывают и тают.
	if baking and PixelCanvas.can_draw():
		for k in 3:
			var rise: float = fmod(t * 7.0 + float(k) * 5.0, 15.0)
			var puff: Color = Color(C_SMOKE, 0.75 * (1.0 - rise / 15.0))
			var drift: float = roundf(sin(t * 1.7 + float(k) * 2.0) * 1.5)
			draw_rect(Rect2(3.0 + drift, -16.0 - roundf(rise), 3.0, 2.0), puff)
	if baking:
		_draw_progress(6.0)


# ------------------------------------------------------------------ СОХРАНЕНИЕ (#37)

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if not stock.is_empty():
		d["stock"] = stock.duplicate()
	if baking:
		d["baking"] = true
		d["job"] = job
		d["in_work"] = _in_work.duplicate()
	if made > 0:
		d["made"] = made
	return d


## Чужие предметы из файла не берём: только припасы пирога (в любом краю), в разумном числе.
func load_state(d: Dictionary) -> void:
	super(d)
	stock = _load_parts(d.get("stock", {}))
	_in_work = _load_parts(d.get("in_work", {}))
	baking = bool(d.get("baking", false)) and not _in_work.is_empty()
	job = clampf(float(d.get("job", 0.0)), 0.0, Balance.OVEN_BAKE_TIME) if baking else 0.0
	made = maxi(0, int(d.get("made", 0)))
	if not baking:
		_in_work = {}
		progress = 0.0
	queue_redraw()


static func _load_parts(v) -> Dictionary:
	var ok: Array = [IDs.I.FLOUR, IDs.I.EGG, IDs.I.COAL, IDs.I.CHERRY]
	ok.append_array(Biomes.LOCAL_FRUIT.values())
	var out: Dictionary = {}
	var src: Dictionary = load_counts(v)
	for id in src.keys():
		if ok.has(int(id)):
			out[int(id)] = mini(int(src[id]), 99)
	return out


# ------------------------------------------------------------------ СЕТЬ (ADR-002)

## Хвост после базы: бит 0 — пирог печётся, биты 1–7 — на сколько пирогов припасов.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append((1 if baking else 0) | (clampi(sets(), 0, 127) << 1))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var hot: bool = (int(b[o]) & 1) != 0
	var n: int = int(b[o]) >> 1
	if hot != baking or n != _net_sets:
		baking = hot
		_net_sets = n
		queue_redraw()
	return o + NET_TAIL
