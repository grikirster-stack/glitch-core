class_name Oven
extends MachineBase
## Печка (docs/cats.md, «Пирог своими лапами» и «Пекарня»; хотелки детей): печёт вишнёвый пирог
## из муки, яйца, плодов и угля, а ещё яблочный пирог, хлеб, кокосовое печенье (BAKES, #1203) и
## блинчики с молоком коровки-котика (#1216).
## Что печь, решает лапа героя: вишня — вишнёвый пирог, яблоко — яблочный, кокос — печенье,
## мука — хлеб, молоко — блинчики, сама выпечка — она же (bake_for); пустая лапа или другое —
## то, что печка пекла до этого. E у печки закладывает из рюкзака припасы на одну закладку — ровно
## то, чего в печке недостаёт; если в рюкзаке чего-то нет, печка ничего не берёт и говорит, чего не
## хватает и где это взять. Выпечка печётся OVEN_BAKE_TIME секунд; готовая ложится в сундук рядом (как у
## верстака: не дальше WORK_CHEST_CELLS клеток), а без сундука падает у печки.
##
## Другая выпечка: печка переходит на неё, только когда на неё хватает припасов (в печке и в
## рюкзаке); припасы прежней, которые новой не нужны, возвращаются в рюкзак, а то, что уже в
## печи, допекается прежним.
##
## Припасы возит и тележка (WorkCart): печка принимает припасы своей выпечки, пока каждого не
## наберётся на OVEN_SETS закладок. Сняли печку — припасы и то, что было в работе, падают на землю.
## Плод вишнёвого пирога — вишня, а в краю, где сакуры не растут, годится и местный
## (Biomes.local_item): шишка или гриб. Яблочному пирогу нужны яблоки, печенью — кокос: их
## местными не заменить. Печь пекарни Города котиков (HouseInterior.bake) печёт по тем же
## рецептам, сразу. Считает хост; клиенту — два байта: печётся ли, на сколько закладок припасов,
## что печка печёт и что сейчас в печи.

const NET_TAIL: int = 2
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
const C_LOAF: Color = Color("#C98B47")
const C_APPLE: Color = Color("#E03A3A")
const C_COOKIE: Color = Color("#B9824E")
const C_PANCAKE: Color = Color("#F2D28A")

## Выпечка по номерам: номер ходит в сохранении и по сети — только дописывать в конец.
const PIE: int = 0
const APPLE_PIE: int = 1
const BREAD: int = 2
const COOKIE: int = 3
const PANCAKES: int = 4
## Что выходит из печки: номер выпечки → предмет.
const BAKES: Array = [IDs.I.PIE, IDs.I.APPLE_PIE, IDs.I.BREAD, IDs.I.COOKIE, IDs.I.PANCAKE]

## Где взять то, чего не хватило на выпечку.
# i18n: таблица
const WHERE: Dictionary = {
	IDs.I.FLOUR: "мука — из колосков, лапками",
	IDs.I.EGG: "яйца — в гнёздах пыхтунов",
	IDs.I.CHERRY: "вишни — на сакурах",
	IDs.I.APPLE: "яблоки — на яблонях",
	IDs.I.COCONUT: "кокосы — на пальмах",
	IDs.I.MILK: "молоко — у коровки-котика на лугу",
	IDs.I.COAL: "уголь — в земле",
}

## Припасы в печке, что ещё не пошли в выпечку: предмет → сколько.
var stock: Dictionary = {}
## Что печка печёт (номер BAKES): по этому рецепту E и тележка закладывают припасы.
var bake: int = PIE
## Что сейчас в печи (номер BAKES): допекается прежнее, даже если печку перевели на другое.
var in_oven: int = PIE
## Печётся ли; job — сколько секунд оно уже в печи (0..OVEN_BAKE_TIME).
var baking: bool = false
var job: float = 0.0
## Закладок испечено (для сценариев).
var made: int = 0
## Хост: что ушло в работу ({предмет: сколько}) — вернётся, если печку снимут.
var _in_work: Dictionary = {}
## Клиент: на сколько закладок припасов (у хоста — sets()).
var _net_sets: int = 0


func _init() -> void:
	kind = "Oven"
	z_index = 3


# ------------------------------------------------------------------ РЕЦЕПТЫ

## Номер выпечки в пределах BAKES (из сети может прийти что угодно).
static func bake_index(b: int) -> int:
	return clampi(b, 0, BAKES.size() - 1)


## Номер выпечки из файла: незнакомый — вишнёвый пирог.
static func valid_bake(v) -> int:
	var b: int = int(v) if (v is int or v is float) else PIE
	return b if b >= 0 and b < BAKES.size() else PIE


## Предмет выпечки b.
static func item_of(b: int) -> int:
	return int(BAKES[bake_index(b)])


## Сколько штук выходит за одну закладку: печенья — горсть, блинчиков — стопка, остального — одна.
static func out_of(b: int) -> int:
	match bake_index(b):
		COOKIE:
			return Balance.COOKIE_OUT
		PANCAKES:
			return Balance.PANCAKE_OUT
	return 1


## Плоды, что годятся в вишнёвый пирог в этом краю: местный (вишня; без сакур — шишка или гриб)
## и вишня, если её сюда привезли. Первый — тот, что называет подсказка.
static func fruits() -> Array:
	var local: int = Biomes.local_item(World.biome, IDs.I.CHERRY)
	return [IDs.I.CHERRY] if local == IDs.I.CHERRY else [local, IDs.I.CHERRY]


## Рецепт выпечки b по порядку закладки: [[предметы на выбор], сколько]. Без номера — вишнёвый пирог.
static func recipe(b: int = PIE) -> Array:
	match bake_index(b):
		APPLE_PIE:
			return [
				[[IDs.I.FLOUR], Balance.PIE_FLOUR],
				[[IDs.I.EGG], Balance.PIE_EGGS],
				[[IDs.I.APPLE], Balance.PIE_CHERRIES],
				[[IDs.I.COAL], Balance.PIE_COAL],
			]
		BREAD:
			return [
				[[IDs.I.FLOUR], Balance.BREAD_FLOUR],
				[[IDs.I.COAL], Balance.BREAD_COAL],
			]
		COOKIE:
			return [
				[[IDs.I.FLOUR], Balance.COOKIE_FLOUR],
				[[IDs.I.COCONUT], Balance.COOKIE_COCONUT],
				[[IDs.I.COAL], Balance.COOKIE_COAL],
			]
		PANCAKES:
			return [
				[[IDs.I.FLOUR], Balance.PANCAKE_FLOUR],
				[[IDs.I.EGG], Balance.PANCAKE_EGGS],
				[[IDs.I.MILK], Balance.PANCAKE_MILK],
				[[IDs.I.COAL], Balance.PANCAKE_COAL],
			]
	return [
		[[IDs.I.FLOUR], Balance.PIE_FLOUR],
		[[IDs.I.EGG], Balance.PIE_EGGS],
		[fruits(), Balance.PIE_CHERRIES],
		[[IDs.I.COAL], Balance.PIE_COAL],
	]


## Все предметы, что идут в выпечку b в этом краю.
static func part_ids(b: int = PIE) -> Array:
	var out: Array = []
	for part in recipe(b):
		out.append_array(part[0])
	return out


## Все припасы всех выпечек (что печка вообще берёт и хранит).
static func all_part_ids() -> Array:
	var out: Array = [IDs.I.CHERRY]
	out.append_array(Biomes.LOCAL_FRUIT.values())
	for b in BAKES.size():
		for id in part_ids(b):
			if not out.has(int(id)):
				out.append(int(id))
	return out


## Что печь, когда у героя в лапе предмет id: выпечка, чей знак — этот предмет (плод
## вишнёвого пирога, яблоко, кокос, мука), или она сама. −1 — предмет ничего не выбирает:
## печка печёт то, что пекла.
static func bake_for(id: int) -> int:
	if id <= 0:
		return -1
	var own: int = BAKES.find(id)
	if own >= 0:
		return own
	if fruits().has(id):
		return PIE
	match id:
		IDs.I.APPLE:
			return APPLE_PIE
		IDs.I.COCONUT:
			return COOKIE
		IDs.I.FLOUR:
			return BREAD
		IDs.I.MILK:
			return PANCAKES
	return -1


## Предмет в лапе героя p (0 — лапа пуста или героя нет).
static func paw_id(p) -> int:
	if p == null or not is_instance_valid(p):
		return 0
	var inv: Inventory = p.get("inv")
	if inv == null:
		return 0
	var sel: ItemStack = inv.selected_stack()
	return 0 if sel == null or sel.is_empty() else sel.id


## «мука, яйцо, вишня × 2 и уголь» (last — чем отделить последнее: « и » или «, »; пусто — « и »
## на языке игрока).
static func needs_text(last: String = "", b: int = PIE) -> String:
	var rows: Array = []
	for part in recipe(b):
		rows.append([int(part[0][0]), int(part[1])])
	return list_text(rows, last)


## Перечень [[предмет, сколько], ...] словами: «мука и вишня × 2». Пустой last — « и ».
static func list_text(rows: Array, last: String = "") -> String:
	if last == "":
		last = Tr.s(" и ")
	var parts: PackedStringArray = PackedStringArray()
	for row in rows:
		var n: int = int(row[1])
		parts.append(Tr.lower(Tr.s(DB.item_name(int(row[0])))) + (" × %d" % n if n > 1 else ""))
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


## Состав выпечки b словами для Tr.pack.
static func needs_word(last: String = "", b: int = PIE) -> String:
	var rows: Array = []
	for part in recipe(b):
		rows.append([int(part[0][0]), int(part[1])])
	return list_word(rows, last)


## «1 пирог», «3 пирога», «5 пирогов».
static func pies_text(n: int) -> String:
	return "%d %s" % [n, Tr.n(n, ["пирог", "пирога", "пирогов"])]


## То же для Tr.pack: число и слово по числу выберет тот, кому строку покажут.
static func pies_word(n: int) -> String:
	return Tr.join([n, Tr.plural(n, ["пирог", "пирога", "пирогов"])], " ")


## Сколько закладок выпечки b — «на» сколько их хватит: «на 3 пирога», «на 2 буханки»,
## «на 1 противень» (печенье). Для Tr.pack — слово по числу выберет получатель.
static func sets_word(n: int, b: int = PIE) -> String:
	match bake_index(b):
		BREAD:
			return Tr.join([n, Tr.plural(n, ["буханку", "буханки", "буханок"])], " ")
		COOKIE:
			return Tr.join([n, Tr.plural(n, ["противень", "противня", "противней"])], " ")
		PANCAKES:
			return Tr.join([n, Tr.plural(n, ["сковородку", "сковородки", "сковородок"])], " ")
	return pies_word(n)


## То же сразу на языке игрока.
static func sets_text(n: int, b: int = PIE) -> String:
	match bake_index(b):
		BREAD:
			return "%d %s" % [n, Tr.n(n, ["буханку", "буханки", "буханок"])]
		COOKIE:
			return "%d %s" % [n, Tr.n(n, ["противень", "противня", "противней"])]
		PANCAKES:
			return "%d %s" % [n, Tr.n(n, ["сковородку", "сковородки", "сковородок"])]
	return pies_text(n)


static func _held(counts: Dictionary, ids: Array) -> int:
	var n: int = 0
	for id in ids:
		n += int(counts.get(int(id), 0))
	return n


## На сколько закладок выпечки b хватит припасов counts (не больше OVEN_SETS).
static func sets_of(counts: Dictionary, b: int = PIE) -> int:
	var n: int = Balance.OVEN_SETS
	for part in recipe(b):
		n = mini(n, _held(counts, part[0]) / int(part[1]))
	return n


## Что взять из рюкзака inv, чтобы припасов выпечки b (вместе с тем, что уже лежит, — have)
## стало на sets закладок: {"take": [[предмет, сколько], ...], "lack": [[предмет, сколько], ...]}.
## lack не пуст — в рюкзаке не хватает: тогда не берут ничего.
static func plan(inv: Inventory, have: Dictionary = {}, sets_wanted: int = 1, b: int = PIE) -> Dictionary:
	var take: Array = []
	var lack: Array = []
	for part in recipe(b):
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


## Строка герою: что нужно на выпечку b, чего не хватает (lack из plan) и где это взять.
static func lack_line(lack: Array, b: int = PIE) -> String:
	return Tr.shown(lack_pack(lack, b))


## То же для Tr.pack: печка и печь пекарни говорят это и герою клиента — переведёт он сам.
## Первая подсказка «где взять» — с заглавной.
static func lack_pack(lack: Array, b: int = PIE) -> String:
	var tips: Array = []
	for row in lack:
		if WHERE.has(int(row[0])):
			tips.append(Tr.word(String(WHERE[int(row[0])]), false, tips.is_empty()))
	var tail: String = Tr.join([" ", Tr.join(tips, "; "), "."], "") if not tips.is_empty() else ""
	var args: Array = [needs_word("", b), list_word(lack), tail]
	match bake_index(b):
		BREAD:
			return Tr.pack("Для хлеба нужно: %s. Не хватает: %s.%s", args)
		COOKIE:
			return Tr.pack("Для печенья нужно: %s. Не хватает: %s.%s", args)
		PANCAKES:
			return Tr.pack("Для блинчиков нужно: %s. Не хватает: %s.%s", args)
	return Tr.pack("Для пирога нужно: %s. Не хватает: %s.%s", args)


# ------------------------------------------------------------------ ПРИПАСЫ

## На сколько закладок в печке припасов (не считая того, что печётся).
func sets() -> int:
	if not Net.is_authority():
		return _net_sets
	return sets_of(stock, bake)


## Сколько ещё предмета id возьмёт печка: каждого припаса своей выпечки — не больше чем на
## OVEN_SETS закладок.
func room_for(id: int) -> int:
	for part in recipe(bake):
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


## E у печки (хост и одиночная): заложить из рюкзака припасы на ещё одну закладку. Предмет в
## лапе выбирает выпечку (bake_for); другая выпечка — через _switch.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var inv: Inventory = p.get("inv")
	if inv == null:
		return
	if raid_stopped:
		p.tell(Tr.pack("Печка стоит после налёта. %s.", [Tr.word(REPAIR_AFTER_RAID)]), Color(1.0, 0.8, 0.6))
		return
	var want: int = bake_for(paw_id(p))
	if want >= 0 and want != bake:
		_switch(p, inv, want)
		return
	var ready: int = sets()
	if ready >= Balance.OVEN_SETS:
		p.tell(_full_pack(ready), Color(1.0, 0.85, 0.6))
		return
	var todo: Dictionary = plan(inv, stock, ready + 1, bake)
	if not (todo["lack"] as Array).is_empty():
		p.tell(lack_pack(todo["lack"], bake), Color(1.0, 0.85, 0.6))
		return
	p.tell(_loaded_pack(_take(inv, todo["take"])), Color(0.75, 1.0, 0.7))
	queue_redraw()


## Перевести печку на выпечку want — как обычное E: на ещё одну закладку новой выпечки должно
## хватить припасов в печке (то, что ей годится) вместе с рюкзаком; не хватает — печка говорит,
## чего, и печёт прежнее. Припасы прежней выпечки, которые новой не нужны, — назад в рюкзак (не
## влезли — падают у печки). То, что уже в печи, допекается прежним (in_oven).
func _switch(p, inv: Inventory, want: int) -> void:
	var ids: Array = part_ids(want)
	var keep: Dictionary = {}
	var back: Dictionary = {}
	for id in stock.keys():
		if ids.has(int(id)):
			keep[int(id)] = int(stock[id])
		else:
			back[int(id)] = int(stock[id])
	var ready: int = sets_of(keep, want)
	var rows: Array = []
	if ready < Balance.OVEN_SETS:
		var todo: Dictionary = plan(inv, keep, ready + 1, want)
		if not (todo["lack"] as Array).is_empty():
			p.tell(lack_pack(todo["lack"], want), Color(1.0, 0.85, 0.6))
			return
		rows = todo["take"]
	bake = want
	stock = keep
	for id in back.keys():
		var left: int = inv.add(int(id), int(back[id]))
		if left > 0:
			ItemEntity.drop(int(id), left, global_position + Vector2(0.0, -4.0))
	var said: String = ""
	if not rows.is_empty():
		said = _loaded_pack(_take(inv, rows))
	elif not baking:
		_start()
		said = _loaded_pack(true)
	else:
		said = _full_pack(sets())
	if not back.is_empty():
		said = Tr.join([said, Tr.word("Припасы прошлой выпечки — снова в рюкзаке.")], " ")
	p.tell(said, Color(0.75, 1.0, 0.7))
	queue_redraw()


## Припасы из рюкзака — в печку. true — печка была свободна и сразу поставила выпечку в печь.
func _take(inv: Inventory, rows: Array) -> bool:
	for row in rows:
		inv.remove_id(int(row[0]), int(row[1]))
		stock[int(row[0])] = int(stock.get(int(row[0]), 0)) + int(row[1])
	_sound("place", -10.0, 0.9)
	if baking:
		return false
	_start()
	return true


## Что сказать, когда заложили: печка сразу поставила заложенное в печь (started) — «испечётся
## через N секунд»; в печи другое — на сколько закладок ещё припасов.
func _loaded_pack(started: bool) -> String:
	if started and bake_index(in_oven) == PANCAKES:
		# Блинчики — их много: «испекутся» и «выпадут».
		return Tr.pack("Заложено! Блинчики испекутся через %d секунд — и выпадут у печки.", [int(Balance.OVEN_BAKE_TIME)])
	if started:
		return Tr.pack("Заложено! %s испечётся через %d секунд — и выпадет у печки.",
				[Tr.word(DB.item_name(item_of(in_oven)), false, true), int(Balance.OVEN_BAKE_TIME)])
	return Tr.pack("Заложено! В печке припасов ещё на %s — испекутся следом.", [sets_word(sets(), bake)])


func _full_pack(ready: int) -> String:
	return Tr.pack("Печка полна: припасов на %s — всё испечётся по очереди.", [sets_word(ready, bake)])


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


## Закладка уходит из припасов в печь: местный плод — первым, привозная вишня — потом.
func _start() -> void:
	if baking or sets() <= 0:
		return
	_in_work = {}
	for part in recipe(bake):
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
	in_oven = bake
	baking = true
	job = 0.0
	progress = 0.0
	anim = 1.0
	_sound("craft", -12.0, 0.8)
	queue_redraw()


## Выпечка готова: в сундуки рядом, ближние первыми; сундуков нет или полны — на землю у печки.
func _finish() -> void:
	baking = false
	job = 0.0
	progress = 0.0
	_in_work = {}
	made += 1
	if is_instance_valid(Game.star_echo):
		Game.star_echo.worked(self)
	var item: int = item_of(in_oven)
	var left: int = out_of(in_oven)
	for m in Workplace.chests_near(cell):
		# Пока того, кто поставил печку, нет в мире, выпечка идёт в его сундуки и в ничьи: чужой
		# сундук, подставленный ближе, печка пропускает (NetLapse.stranger_to).
		if NetLapse.stranger_to(self, m):
			NetLapse.tell_skipped(self, m)
			continue
		# Сундук соседа по миру закрыт: выпечку из него потом не забрать — печка его пропускает.
		if (m as Chest).neighbour() != null:
			continue
		left = Workplace.stow(m, item, left)
		if left <= 0:
			InvOps.chest_changed(m)
			break
	if left > 0:
		put_out(item, left, global_position + Vector2(0.0, -6.0))
	anim = 1.0
	_sound("gondola_bell", -10.0, 1.3)
	queue_redraw()


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


## Сняли печку — припасы и то, что ушло в работу, падают на землю.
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

## Подсказка над хотбаром (ET_LOGIC): читает и клиент — только то, что ходит по сети, и лапа
## своего героя (Game.player): с яблоком в лапе подсказка — про яблочный пирог. Вместе с хвостом
## « · [X] — забрать» входит в плашку ПК (сценарий hint_fit).
func logic_hint() -> String:
	if raid_stopped:
		return tr("Печка стоит: почини камнем или хламом")
	var want: int = bake_for(paw_id(Game.player))
	if want < 0:
		want = bake
	if not baking or want != bake:
		return idle_hint(want)
	var pct: int = int(round(progress * 100.0))
	var full: bool = sets() >= Balance.OVEN_SETS
	match bake_index(in_oven):
		BREAD:
			return tr("Хлеб печётся: %d %%. Печка полна") % pct if full else tr("[E] — заложить ещё. Хлеб печётся: %d %%") % pct
		COOKIE:
			return tr("Печенье печётся: %d %%. Печка полна") % pct if full \
					else tr("[E] — заложить ещё. Печенье печётся: %d %%") % pct
		PANCAKES:
			return tr("Блинчики пекутся: %d %%. Печка полна") % pct if full \
					else tr("[E] — заложить ещё. Блинчики пекутся: %d %%") % pct
	return tr("Пирог печётся: %d %%. Печка полна") % pct if full else tr("[E] — заложить ещё. Пирог печётся: %d %%") % pct


## Что E заложит в печку для выпечки b: «[E] — в печку: мука, яйцо, вишня × 2, уголь».
static func idle_hint(b: int) -> String:
	match bake_index(b):
		BREAD:
			return Tr.s("[E] — хлеб: %s") % needs_text(", ", b)
		COOKIE:
			return Tr.s("[E] — печенье: %s") % needs_text(", ", b)
		PANCAKES:
			return Tr.s("[E] — блинчики: %s") % needs_text(", ", b)
	return Tr.s("[E] — в печку: %s") % needs_text(", ", b)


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
	# Устье: тёмная арка; когда печётся — огонь снизу и выпечка над ним.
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
		_draw_bake(PIE if icon else in_oven)
	# Мешочки муки на своде, слева от трубы: на сколько закладок ещё припасов (до четырёх).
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


## Что видно в устье над огнём: румяный пирог (у яблочного — яблочко сверху), буханка или
## три печеньки.
func _draw_bake(b: int) -> void:
	match bake_index(b):
		BREAD:
			draw_rect(Rect2(-3.0, 0.0, 6.0, 3.0), C_OUT)
			draw_rect(Rect2(-2.0, 0.0, 4.0, 2.0), C_LOAF)
			draw_rect(Rect2(-1.0, 0.0, 1.0, 1.0), C_CRUST)
			draw_rect(Rect2(1.0, 0.0, 1.0, 1.0), C_CRUST)
		COOKIE:
			draw_rect(Rect2(-3.0, 2.0, 6.0, 1.0), C_OUT)
			for x in [-3.0, -0.5, 2.0]:
				draw_rect(Rect2(x, 1.0, 1.5, 1.0), C_COOKIE)
		PANCAKES:
			draw_rect(Rect2(-3.0, 0.0, 6.0, 3.0), C_OUT)
			draw_rect(Rect2(-2.0, 0.0, 4.0, 1.0), C_PANCAKE)
			draw_rect(Rect2(-2.0, 1.0, 4.0, 1.0), C_CRUST)
		_:
			draw_rect(Rect2(-3.0, 1.0, 6.0, 2.0), C_OUT)
			draw_rect(Rect2(-2.0, 1.0, 4.0, 1.0), C_CRUST)
			draw_rect(Rect2(-1.0, 0.0, 2.0, 1.0), C_CRUST)
			if bake_index(b) == APPLE_PIE:
				draw_rect(Rect2(0.0, -1.0, 1.0, 1.0), C_APPLE)


# ------------------------------------------------------------------ СОХРАНЕНИЕ (#37)

func save_state() -> Dictionary:
	var d: Dictionary = super()
	if not stock.is_empty():
		d["stock"] = stock.duplicate()
	if bake != PIE:
		d["bake"] = bake
	if baking:
		d["baking"] = true
		d["job"] = job
		d["in_work"] = _in_work.duplicate()
		if in_oven != PIE:
			d["in_oven"] = in_oven
	if made > 0:
		d["made"] = made
	return d


## Чужие предметы из файла не берём: только припасы выпечки (в любом краю), в разумном числе.
## Сохранение без выпечки (до #1203) — вишнёвый пирог.
func load_state(d: Dictionary) -> void:
	super(d)
	stock = _load_parts(d.get("stock", {}))
	_in_work = _load_parts(d.get("in_work", {}))
	bake = valid_bake(d.get("bake", PIE))
	in_oven = valid_bake(d.get("in_oven", PIE))
	baking = bool(d.get("baking", false)) and not _in_work.is_empty()
	job = clampf(float(d.get("job", 0.0)), 0.0, Balance.OVEN_BAKE_TIME) if baking else 0.0
	made = maxi(0, int(d.get("made", 0)))
	if not baking:
		_in_work = {}
		in_oven = bake
		progress = 0.0
	queue_redraw()


static func _load_parts(v) -> Dictionary:
	var ok: Array = all_part_ids()
	var out: Dictionary = {}
	var src: Dictionary = load_counts(v)
	for id in src.keys():
		if ok.has(int(id)):
			out[int(id)] = mini(int(src[id]), 99)
	return out


# ------------------------------------------------------------------ СЕТЬ (ADR-002)

## Хвост после базы: байт 0 — бит 0 «печётся», биты 1–7 — на сколько закладок припасов;
## байт 1 — младшие четыре бита: что печка печёт, старшие: что сейчас в печи.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append((1 if baking else 0) | (clampi(sets(), 0, 127) << 1))
	b.append((bake_index(bake) & 0x0F) | ((bake_index(in_oven) & 0x0F) << 4))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var hot: bool = (int(b[o]) & 1) != 0
	var n: int = int(b[o]) >> 1
	var what: int = bake_index(int(b[o + 1]) & 0x0F)
	var inside: int = bake_index(int(b[o + 1]) >> 4)
	if hot != baking or n != _net_sets or what != bake or inside != in_oven:
		baking = hot
		_net_sets = n
		bake = what
		in_oven = inside
		queue_redraw()
	return o + NET_TAIL
