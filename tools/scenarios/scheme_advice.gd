extends ScenarioBase
## Схемы доходят до двора (docs/logic.md, «Схемы хозяйства»). Площадка в небе над лагерем, постройки
## ставит код.
##  * рецепты: копилка без горелки и зеркала открывает огонёк, рычаг и датчик, датчик — всё остальное;
##  * советник: рыбы мало — «Пруд дышит», копилку обокрали — «Копилка под замком», полна — «Копилка
##    полна», заказ не набран — «Заказ зовёт» или «Заводной подвоз»; двор в порядке, чужой или
##    мастерская — тишина; схема собрана — совета больше нет;
##  * тетрадь: открывается на совете один раз, раздел «Сейчас пригодится» сверху, «почему» и «где взять»;
##  * призрак встаёт к стоящей удочке: пруд справа — как в тетради, слева — зеркально, соседи с обеих
##    сторон — лучом сверху; схема собирается по нему без второй удочки и командует рыбаком;
##  * горелка днём светит в никуда — «Горелка на ночь», червь спит голодный — «Червь сыт»: призрак встаёт к
##    своей горелке и к кормушке у своей норы, схема работает, и совета больше нет;
##  * зеркальный «Заводной подвоз» набирает заказ, нейрон в зеркале помнит свои входы;
##  * лента: одна строка, когда совет продержался, и не чаще раза за запуск;
##  * цена: сырьё на блоки каждой схемы двора — строки «ЦЕНА СХЕМЫ» (таблица в docs/logic.md); первая помощь
##    двору не дороже FIRST_ORE руды и не требует чертежа.

const FLOOR_W: int = 44
const ROD_X: int = 16
const POND_W: int = 8
## Ширина страницы тетради в самом узком окне ПК, px интерфейса.
const WHY_W: float = 594.0
## Схемы первой помощи: о беде двора советник скажет в ленте, и собрать их надо с одной вылазки.
const FIRST: Array[String] = ["Пруд дышит", "Заказ зовёт", "Копилка под замком", "Копилка полна", "Соперник впереди",
		"Червь сыт", "Горелка на ночь"]
## Меди и железа на первую помощь: ребёнок 23.12.2026 за час накопал 44 руды.
const FIRST_ORE: int = 8
## Сырьё, которое копают и рубят: глубже рецепт не разбираем.
const RAW: Array[int] = [IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.SAND, IDs.I.COAL, IDs.I.CRYSTAL, IDs.I.STONE, IDs.I.CLAY,
		IDs.I.LOG]

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	stand_at_cell(_o + Vector2i(ROD_X - 6, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	Fishery.ensure()
	SchemeAdvice.reset()
	await wait(0.3)
	_recipes()
	_prices()
	_turns()
	await _pond_right()
	await _pond_left()
	await _pond_squeezed()
	await _pail()
	await _orders()
	await _mirror_works()
	await _bakery()
	_miner()
	await _burner()
	await _worm()
	await _feed()
	_words()
	_wipe()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 8, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
		for y in range(_o.y + 1, _o.y + 5):
			World.set_tile(x, y, IDs.T.STONE)


func _put(kind: String, x: int, dir: int = 0, dy: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _o + Vector2i(x, dy), dir)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


func _wipe() -> void:
	GhostPlan.stop()
	for c in World.machines.keys():
		if (c as Vector2i).x >= _o.x - 3 and (c as Vector2i).x < _o.x + FLOOR_W + 3 and (c as Vector2i).y <= _o.y + 4:
			var m = World.machines[c]
			if m is Workplace:
				(m as Workplace).worker = 0
			if m is FishPail:
				(m as FishPail).fish = 0
			remove_machine(c)
	Game.workers_waiting.clear()
	_clear_yard()


func _dig_pond(x0: int) -> void:
	for x in range(_o.x + x0, _o.x + x0 + POND_W):
		for y in [_o.y + 1, _o.y + 2]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)


## Удочка с рыбаком у пруда, где рыбы part от предела.
func _rod(pond_x: int, part: float) -> WorkRod:
	_dig_pond(pond_x)
	var rod: WorkRod = _put("Rod", ROD_X) as WorkRod
	rod.take_worker(0, Game.day_number, rod.cell)
	rod._look()
	rod.body()["fish"] = float(rod.fish_cap) * part
	rod._look()
	return rod


func _titles() -> Array:
	var out: Array = []
	for e in SchemeAdvice.picks(player):
		out.append(String(e["title"]))
	return out


func _scheme(title: String) -> Dictionary:
	return SchemeBook.PAGES[SchemeAdvice.page_of(title)]


## Игрок ставит блоки в призраки: чего нет — встаёт, как от клика (призрак сам повернёт и настроит).
func _fill(g: GhostPlan) -> int:
	var n: int = 0
	for e in g.cells.duplicate():
		if not bool(e["done"]) and MachineBase.place_machine(String(e["kind"]), e["c"]):
			n += 1
			var m = World.machines[e["c"]]
			if m is Ember:
				(m as Ember).add_coal(Balance.EMBER_FUEL_MAX)
	return n


# ------------------------------------------------------------------ РЕЦЕПТЫ

func _recipes() -> void:
	var saved: Dictionary = player.inv.seen_items
	player.inv.seen_items = {}
	var ember: Dictionary = DB.find_recipe_for(IDs.I.EMBER)
	var sensor: Dictionary = DB.find_recipe_for(IDs.I.SENSOR)
	var opened: Array = DB.recipes_opened_by(IDs.I.FISH_PAIL, player)
	var shut: bool = not DB.recipe_unlocked(ember, player) and not DB.recipe_unlocked(sensor, player)
	player.inv.mark_seen(IDs.I.FISH_PAIL)
	ok("копилка без горелки открывает огонёк, рычаг и датчик", shut and opened.size() == 8 and opened.has(sensor)
			and DB.recipe_unlocked(ember, player) and DB.recipe_unlocked(sensor, player)
			and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.LEVER), player), "новых рецептов %d" % opened.size())
	ok("«Пруд дышит» хозяин с копилкой может сделать весь", _all_open("Пруд дышит"))
	ok("мигалка и пульт ждут датчика", not DB.recipe_unlocked(DB.find_recipe_for(IDs.I.BLINKER), player)
			and not DB.recipe_unlocked(DB.find_recipe_for(IDs.I.CLOCKWORK), player))
	player.inv.mark_seen(IDs.I.SENSOR)
	ok("датчик открывает мигалку, задержку, счётчик и пульт", DB.recipe_unlocked(DB.find_recipe_for(IDs.I.BLINKER), player)
			and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.DELAY), player)
			and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.COUNTER), player)
			and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.CLOCKWORK), player))
	player.inv.seen_items = saved


func _all_open(title: String) -> bool:
	for id in SchemeBook.need_of(_scheme(title)):
		if id != IDs.I.WORK_ROD and not DB.recipe_unlocked(DB.find_recipe_for(int(id)), player):
			return false
	return true


# ------------------------------------------------------------------ ПОВОРОТЫ

func _turns() -> void:
	var bad: Array = []
	for p in SchemeBook.PAGES:
		for how in [GhostPlan.Turn.SIDE, GhostPlan.Turn.FLIP]:
			var once: Dictionary = GhostPlan.turned(p, how)
			if once.is_empty():
				continue
			var twice: Dictionary = GhostPlan.turned(once, how)
			for i in (p["cells"] as Array).size():
				var a: Array = p["cells"][i]
				var b: Array = twice["cells"][i]
				if int(a[0]) != int(b[0]) or int(a[1]) != int(b[1]) or int(a[4]) != int(b[4]) or int(a[5]) != int(b[5]):
					bad.append("%s/%d" % [String(p["title"]), how])
					break
			if twice["beams"] != p["beams"]:
				bad.append("%s/%d лучи" % [String(p["title"]), how])
	ok("повернуть схему дважды — вернётся прежняя, все страницы", bad.is_empty(), ", ".join(PackedStringArray(bad)))
	var rush: Dictionary = GhostPlan.turned(_scheme("Рывок рыбака"), GhostPlan.Turn.SIDE)
	var brain: Array = []
	for c in rush["cells"]:
		if int(c[2]) == IDs.I.NEURON:
			brain = [int(c[4]), Neuron.unpacked(int(c[5]))]
	ok("нейрон в зеркале: носик влево, «за» — справа, «против» — сверху", brain[0] == 2
			and brain[1][0] == PackedInt32Array([1, 0, 0, -1]) and int(brain[1][1]) == 1, str(brain))
	ok("лента котика вверх ногами не ходит, экран не зеркалим", GhostPlan.turned(_scheme("Заводной подвоз"), GhostPlan.Turn.FLIP).is_empty()
			and GhostPlan.turned({"cells": [[0, 0, IDs.I.SCREEN, "", 0, 0]]}, GhostPlan.Turn.SIDE).is_empty())


# ------------------------------------------------------------------ ПРУД

func _pond_right() -> void:
	ok("пустой двор — советов нет", _titles().is_empty(), str(_titles()))
	var rod: WorkRod = _rod(ROD_X + 1, 0.45)
	ok("рыбы почти половина — рыбак справляется, совета нет", rod.fish_n > 0 and _titles().is_empty(), "%d из %d" % [rod.fish_n, rod.fish_cap])
	rod.body()["fish"] = float(rod.fish_cap) * 0.3
	rod._look()
	var first: Array = SchemeAdvice.picks(player)
	ok("рыбы мало — совет «Пруд дышит» со счётом", not first.is_empty() and String(first[0]["title"]) == "Пруд дышит"
			and String(first[0]["why"]).contains("%d из %d" % [rod.fish_n, rod.fish_cap]) and first[0]["cell"] == rod.cell, str(first))
	Game.creative = true
	ok("в мастерской советов нет", SchemeAdvice.picks(player).is_empty())
	Game.creative = false
	var book: SchemeBook = UI.schemes
	book.page = 3
	book.list_scroll = 0
	UI.toggle_schemes()
	await wait(0.2)
	var rows: Array = book._rows()
	var heads: Array = []
	for k in rows.size():
		if rows[k]["kind"] == "head":
			heads.append(k)
	ok("тетрадь открылась на совете, раздел «Сейчас пригодится» наверху и виден", book.visible
			and String(book.current()["s"]["title"]) == "Пруд дышит" and book.list_scroll == 0 and heads.size() >= 2
			and int(heads[1]) - int(heads[0]) == 1 + book.advice.size() and int(heads[0]) + 1 < book._vis_rows
			and book.advice_of(book.page).get("why", "") != "", "страница %d" % book.page)
	var had: Dictionary = {}
	for id in [IDs.I.EMBER, IDs.I.SENSOR]:
		had[id] = player.inv.count_of(id)
		if had[id] > 0:
			player.inv.remove_id(id, had[id])
	ok("страница говорит, где взять первый блок", SchemeBook.lack_how(_scheme("Пруд дышит")).begins_with(DB.item_name(IDs.I.EMBER) + ": "),
			SchemeBook.lack_how(_scheme("Пруд дышит")))
	ok("удочка уже стоит — второй в «Нужно» не просят", SchemeBook.standing(book.advice_of(book.page)) == IDs.I.WORK_ROD)
	book.press("build")
	var g: GhostPlan = GhostPlan.active
	ok("призрак встал к удочке хозяина, как в тетради: огонёк слева, вторая удочка не нужна", g != null and g.pending() == 2
			and g._by_cell.has(rod.cell) and int(g._by_cell[_o + Vector2i(ROD_X - 3, 0)]["item"]) == IDs.I.EMBER
			and g.blocked() == 0 and book.last_note.contains(DB.item_name(IDs.I.WORK_ROD)), book.last_note)
	if g == null:
		return
	_fill(g)
	var rests: bool = await wait_until(func() -> bool: return rod.told_stop(), 4.0)
	ok("собрал — рыбак отдыхает, пока рыбы мало", rests and not is_instance_valid(g) or rests and g.pending() == 0)
	await _settle()
	ok("схема стоит — совета больше нет", not _titles().has("Пруд дышит"), str(_titles()))
	_wipe()
	await _settle()
	# Второй раз на совет тетрадь сама не прыгает: игрок листает, что хотел.
	_rod(ROD_X + 1, 0.3)
	book.page = 3
	UI.toggle_schemes()
	ok("второй раз тетрадь остаётся на своей странице, совет — в списке", book.page == 3 and not book.advice.is_empty())
	book.close()
	_wipe()
	await _settle()


func _pond_left() -> void:
	var rod: WorkRod = _rod(ROD_X - POND_W, 0.3)
	stand_at_cell(_o + Vector2i(ROD_X + 6, 0))
	var spot: Dictionary = GhostPlan.spot_for(player, _scheme("Пруд дышит"), rod.cell)
	var g: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
	var mirrored: bool = spot["join"] == rod.cell and g.pending() == 2 \
			and int(g._by_cell.get(_o + Vector2i(ROD_X + 3, 0), {}).get("item", 0)) == IDs.I.EMBER
	_fill(g)
	var rests: bool = await wait_until(func() -> bool: return rod.told_stop(), 4.0)
	ok("пруд слева — схема зеркальная, огонёк справа, и она работает", mirrored and rests, str(spot["at"] - _o))
	_wipe()
	await _settle()


func _pond_squeezed() -> void:
	_rod(ROD_X + 1, 0.3)
	var rod: WorkRod = World.machines[_o + Vector2i(ROD_X, 0)] as WorkRod
	_put("Chest", ROD_X - 1)
	_put("Pail", ROD_X - 2)
	_put("Chest", ROD_X + 1)
	stand_at_cell(_o + Vector2i(ROD_X - 6, 0))
	var spot: Dictionary = GhostPlan.spot_for(player, _scheme("Пруд дышит"), rod.cell)
	var g: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
	var above: bool = spot["join"] == rod.cell and g.blocked() == 0 \
			and int(g._by_cell.get(_o + Vector2i(ROD_X, -3), {}).get("item", 0)) == IDs.I.EMBER
	_fill(g)
	var rests: bool = await wait_until(func() -> bool: return rod.told_stop(), 4.0)
	ok("с боков занято — луч сверху вниз, и он работает", above and rests, str(spot["at"] - _o))
	# Вторая удочка: первая со схемой, призрак идёт к той, что без неё.
	var other: WorkRod = _put("Rod", ROD_X + 12) as WorkRod
	spot = GhostPlan.spot_for(player, _scheme("Пруд дышит"))
	ok("у первой удочки схема есть — призрак встаёт ко второй", spot["join"] == other.cell, str(spot["join"] - _o))
	# Чужая удочка — не своя.
	other.owner_uid = 777
	spot = GhostPlan.spot_for(player, _scheme("Пруд дышит"))
	ok("чужая удочка не в счёт — свободное место рядом", spot["join"] == GhostPlan.NO_CELL
			and spot["at"] == GhostPlan.anchor_for(player, _scheme("Пруд дышит")))
	_wipe()
	await _settle()


# ------------------------------------------------------------------ КОПИЛКА И ЗАКАЗ

func _pail() -> void:
	var pail: FishPail = _put("Pail", ROD_X) as FishPail
	pail.fish = 6
	ok("копилка цела — тишина", _titles().is_empty(), str(_titles()))
	pail.robbed = 2
	pail.robbed_day = Game.day_number
	var pick: Array = SchemeAdvice.picks(player)
	ok("рыбок унесли — «Копилка под замком»", not pick.is_empty() and String(pick[0]["title"]) == "Копилка под замком"
			and String(pick[0]["why"]).contains("2"), str(_titles()))
	var spot: Dictionary = GhostPlan.spot_for(player, _scheme("Копилка под замком"), pail.cell)
	var g: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
	_fill(g)
	await _settle()
	ok("призрак встал к копилке, датчик на страже — совета нет", spot["join"] == pail.cell and not _titles().has("Копилка под замком"),
			str(_titles()))
	_wipe()
	pail = _put("Pail", ROD_X) as FishPail
	pail.fish = Balance.PAIL_CAP
	ok("копилка полна — «Копилка полна»", _titles() == ["Копилка полна"], str(_titles()))
	pail.owner_uid = 777
	ok("чужая копилка — не наше дело", _titles().is_empty(), str(_titles()))
	_wipe()
	await _settle()


func _orders() -> void:
	var box: OrderBox = _put("OrderBox", ROD_X) as OrderBox
	ok("заказа нет — совета нет", _titles().is_empty(), str(_titles()))
	box.set_order(0, IDs.I.GLASS)
	ok("заказ не набран, а возить нечего — тишина", _titles().is_empty(), str(_titles()))
	var stock: Chest = _put("Chest", ROD_X + 5) as Chest
	stock.receive_item(IDs.I.GLASS, 5)
	ok("товар в сундуке рядом, верстака нет — «Заводной подвоз»", _titles() == ["Заводной подвоз"], str(_titles()))
	box.carrier.worker = 5
	ok("у ящика есть носильщик — котика не советуем", _titles().is_empty(), str(_titles()))
	box.carrier.worker = 0
	remove_machine(stock.cell)
	var bench: WorkBench = _put("Bench", ROD_X + 8) as WorkBench
	box.set_order(0, IDs.I.APPLE)
	ok("яблоки верстак не делает — тишина", _titles().is_empty(), str(_titles()))
	# Рецепт стекла герой видит, только подержав песок.
	var seen: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items.erase(IDs.I.SAND)
	box.set_order(0, IDs.I.GLASS)
	ok("рецепт заказанного ещё не открыт — тишина", _titles().is_empty(), str(_titles()))
	player.inv.seen_items[IDs.I.SAND] = true
	var pick: Array = SchemeAdvice.picks(player)
	ok("верстак делает заказанное — «Заказ зовёт»", not pick.is_empty() and String(pick[0]["title"]) == "Заказ зовёт"
			and pick[0]["cell"] == bench.cell, str(_titles()))
	player.inv.seen_items = seen
	var spot: Dictionary = GhostPlan.spot_for(player, _scheme("Заказ зовёт"), bench.cell)
	var g: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
	_fill(g)
	var near: OrderBox = null
	for d in [Vector2i(-2, -1), Vector2i(2, -1)]:
		if World.machines.get(bench.cell + d) is OrderBox:
			near = World.machines[bench.cell + d]
	if near != null:
		near.owner_uid = WormPets.uid_of(player)
		near.set_order(0, IDs.I.GLASS)
	var called: bool = near != null and await wait_until(func() -> bool: return bench.told_call(), 3.0)
	ok("«Заказ зовёт» встаёт к верстаку и зовёт работника", spot["join"] == bench.cell and called, str(spot["at"] - _o))
	_wipe()
	await _settle()


## Зеркальный «Заводной подвоз»: пульт смотрит влево, зеркало наклонено иначе — заказ всё равно набран.
func _mirror_works() -> void:
	var was: bool = Game.creative
	Game.creative = true
	var s: Dictionary = GhostPlan.turned(_scheme("Заводной подвоз"), GhostPlan.Turn.SIDE)
	var g: GhostPlan = GhostPlan.start(s, _o + Vector2i(5, 0))
	g.build_all()
	await wait(0.6)
	Game.creative = was
	var box: OrderBox = null
	var src: Chest = null
	for c in s["cells"]:
		var m = World.machines.get(_o + Vector2i(5, 0) + Vector2i(int(c[0]), int(c[1]) - 1))
		if m is OrderBox:
			box = m
		elif m is Chest:
			src = m
	var filled: bool = false
	if box != null and src != null:
		box.set_order(0, IDs.I.GLASS)
		var need: int = box.target(IDs.I.GLASS)
		src.receive_item(IDs.I.GLASS, need + 4)
		filled = await wait_until(func() -> bool: return box.have(IDs.I.GLASS) >= need, 8.0 * ceilf(float(need) / float(Balance.CLOCKWORK_CARRY)) + 12.0)
	ok("зеркальный «Заводной подвоз» набирает заказ", filled, "в ящике %d" % (box.have(IDs.I.GLASS) if box != null else -1))
	_wipe()
	await _settle()


## Заказаны пироги, печка есть — «Заводная пекарня»: призрак встаёт к печке, котик носит плоды.
func _bakery() -> void:
	var box: OrderBox = _put("OrderBox", ROD_X + 12) as OrderBox
	box.set_order(0, IDs.I.APPLE_PIE)
	var alone: Array = _titles()
	var oven: Oven = _put("Oven", ROD_X) as Oven
	oven.placed_by = 777
	var foreign: Array = _titles()
	oven.placed_by = WormPets.uid_of(player)
	var pick: Array = SchemeAdvice.picks(player)
	ok("заказаны пироги, своя печка стоит — «Заводная пекарня»; печки нет или она чужая — тишина", alone.is_empty()
			and foreign.is_empty() and _titles() == ["Заводная пекарня"] and pick[0]["cell"] == oven.cell,
			"%s %s %s" % [str(alone), str(foreign), str(_titles())])
	var spot: Dictionary = GhostPlan.spot_for(player, _scheme("Заводная пекарня"), oven.cell)
	var g: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
	var need: int = g.pending()
	_fill(g)
	await _settle()
	var over: OrderBox = World.machines.get(oven.cell + Vector2i.UP) as OrderBox
	var stock: Chest = null
	for m in World.machines.values():
		if m is Chest and (m as Chest).kind == "Chest" and absi((m as Chest).cell.x - oven.cell.x) <= 4:
			stock = m
	var baked: bool = false
	if over != null and stock != null:
		over.owner_uid = WormPets.uid_of(player)
		over.set_order(0, IDs.I.APPLE_PIE)
		over.want_n[0] = 2
		stock.owner_uid = WormPets.uid_of(player)
		stock.receive_item(IDs.I.APPLE, 8)
		oven.bake = Oven.APPLE_PIE
		for id in [IDs.I.FLOUR, IDs.I.EGG, IDs.I.COAL]:
			oven.receive_item(id, 4)
		baked = await wait_until(func() -> bool: return over.have(IDs.I.APPLE_PIE) >= 2, 40.0)
	ok("призрак встал к своей печке, котик отнёс плоды, пироги в ящике; схема стоит — совета нет", spot["join"] == oven.cell
			and need == 6 and baked and _titles().is_empty(), "блоков %d, пирогов %d, советы %s" % [need,
			over.have(IDs.I.APPLE_PIE) if over != null else -1, str(_titles())])
	_wipe()
	await _settle()


func _miner() -> void:
	var lost: Array = []
	for title in ["Пруд дышит", "Копилка под замком", "Копилка полна", "Заказ зовёт", "Заводной подвоз", "Соперник впереди",
			"Заводной шахтёр", "Шахтёр зовёт", "Ночная смена", "Червь сыт", "Горелка на ночь", "Заводная пекарня",
			SchemeAdvice.ANSWER]:
		if SchemeAdvice.page_of(title) < 0:
			lost.append(title)
	ok("у каждого совета есть страница тетради", lost.is_empty(), ", ".join(PackedStringArray(lost)))
	var back: Vector2 = player.global_position
	var x: int = World.W / 2 + 30
	var deep: Vector2i = Vector2i(x, World.surface[x] + SchemeAdvice.DEEP + 5)
	player.global_position = World.cell_to_world(deep)
	ok("глубоко под землёй — «Заводной шахтёр»", _titles() == ["Заводной шахтёр"], str(_titles()))
	_miner_stone()
	player.global_position = back
	ok("наверху шахтёра не советуем", _titles().is_empty(), str(_titles()))
	# Котик докопал и стоит, а у сундука нет датчика.
	var pult: ClockworkConsole = _put("Clockwork", 4) as ClockworkConsole
	var box: Chest = _put("Chest", 5) as Chest
	pult.set_starter(3)
	pult.state = ClockworkConsole.St.FAIL
	pult._stood = ClockworkConsole.ORE_CALL + 1.0
	var empty: Array = _titles()
	box.receive_item(IDs.I.STONE, 5)
	var full: Array = _titles()
	(_put("Sensor", 5, BeamSensor.MODE_BOX, -1))
	ok("шахтёр докопал, руда лежит — «Шахтёр зовёт»; датчик стоит — совета нет", empty.is_empty() and full == ["Шахтёр зовёт"]
			and _titles().is_empty(), "%s %s %s" % [str(empty), str(full), str(_titles())])
	_wipe()


## Груз просит камня — совет называет, сколько; хватает — прежние слова.
func _miner_stone() -> void:
	var v: Voyage = Game.voyage
	var was: Array = [v.board_cell, v.cargo_need, v.cargo_have, v.cargo_ready]
	var bag: int = player.inv.count_of(IDs.I.STONE)
	player.inv.remove_id(IDs.I.STONE, bag)
	v.board_cell = _o
	v.cargo_need = {IDs.I.STONE: 80}
	v.cargo_have = {}
	v.cargo_ready = false
	var asks: String = String(SchemeAdvice.picks(player)[0]["why"])
	v.cargo_have = {IDs.I.STONE: 60}
	var few: String = String(SchemeAdvice.picks(player)[0]["why"])
	v.board_cell = was[0]
	v.cargo_need = was[1]
	v.cargo_have = was[2]
	v.cargo_ready = was[3]
	player.inv.add(IDs.I.STONE, bag)
	ok("на груз нужно 80 камней — совет о них, осталось 20 — о руде", asks.contains("80") and few.contains("руды"), "%s | %s" % [asks, few])


# ------------------------------------------------------------------ ЦЕНА

func _prices() -> void:
	var from: int = SchemeAdvice.page_of("Пруд дышит")
	var dear: Array = []
	for i in range(from, SchemeBook.PAGES.size()):
		var page: Dictionary = SchemeBook.PAGES[i]
		var title: String = String(page["title"])
		var need: Dictionary = SchemeBook.need_of(page)
		# Рабочее место, сундук и горелка, ради которых схему и ставят, во дворе уже есть.
		for id in GhostPlan.JOIN + [IDs.I.CHEST, IDs.I.BURNER]:
			if id != IDs.I.WORM_FEEDER:
				need.erase(id)
		var raw: Dictionary = {}
		var spare: Dictionary = {}
		for id in need:
			_raw(int(id), int(need[id]), raw, spare)
		var words: PackedStringArray = []
		for id in raw:
			words.append("%s %d" % [DB.item_name(int(id)), int(raw[id])])
		print("ЦЕНА СХЕМЫ: %s: %s%s" % [title, ", ".join(words), "" if SchemeAdvice.open_to_build(page) else " · по чертежу"])
		if FIRST.has(title) and (int(raw.get(IDs.I.COPPER_ORE, 0)) + int(raw.get(IDs.I.IRON_ORE, 0)) > FIRST_ORE
				or not SchemeAdvice.open_to_build(page)):
			dear.append("%s: %s" % [title, ", ".join(words)])
	ok("схемы первой помощи — не дороже %d руды и без чертежа" % FIRST_ORE, dear.is_empty(), " | ".join(PackedStringArray(dear)))


## Разобрать n штук предмета id на сырьё raw; spare — лишнее из рецептов, где выходит по две штуки.
func _raw(id: int, n: int, raw: Dictionary, spare: Dictionary) -> void:
	var left: int = maxi(0, n - int(spare.get(id, 0)))
	spare[id] = maxi(0, int(spare.get(id, 0)) - n)
	if left == 0:
		return
	var made: Dictionary = {} if RAW.has(id) else ItemNotes.recipe_of(id)
	if made.is_empty():
		raw[id] = int(raw.get(id, 0)) + left
		return
	var times: int = ceili(float(left) / float(made["amount"]))
	for part in made["in"]:
		_raw(int(part), int(made["in"][part]) * times, raw, spare)
	spare[id] = int(spare.get(id, 0)) + times * int(made["amount"]) - left


# ------------------------------------------------------------------ ГОРЕЛКА И ЧЕРВЬ

func _burner() -> void:
	var b: Burner = _put("Burner", ROD_X, 3) as Burner
	var cold: Array = _titles()
	b.add_fuel(IDs.I.COAL, 4)
	await _settle()
	var pick: Array = SchemeAdvice.picks(player)
	Game.time_of_day = Balance.NIGHT_START + 0.05
	var night: Array = _titles()
	Game.time_of_day = 0.3
	b.placed_by = 777
	var alien: Array = _titles()
	b.placed_by = 0
	_put("Mirror", ROD_X, 0, -3)
	var busy: Array = _titles()
	remove_machine(_o + Vector2i(ROD_X, -3))
	ok("горелка днём светит в никуда — «Горелка на ночь»; пустая, ночью, чужая и с делом — тишина", cold.is_empty()
			and pick.size() == 1 and String(pick[0]["title"]) == "Горелка на ночь" and pick[0]["cell"] == b.cell
			and night.is_empty() and alien.is_empty() and busy.is_empty(), "%s %s %s %s" % [str(cold), str(night), str(alien), str(busy)])
	var spot: Dictionary = GhostPlan.spot_for(player, _scheme("Горелка на ночь"), b.cell)
	var g: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
	var need: int = g.pending()
	_fill(g)
	var stops: bool = await wait_until(func() -> bool: return b.light_stop, 4.0)
	Game.time_of_day = Balance.NIGHT_START + 0.05
	var shines: bool = await wait_until(func() -> bool: return b.burning(), 4.0)
	Game.time_of_day = 0.3
	var again: bool = await wait_until(func() -> bool: return b.light_stop, 4.0)
	ok("призрак встал к своей горелке: днём она стоит, ночью горит, носик не повернулся", spot["join"] == b.cell and need == 2
			and stops and shines and again and b.dir == 3 and _titles().is_empty(), "%s, блоков %d" % [str(spot["join"] - _o), need])
	_wipe()
	await _settle()


func _worm() -> void:
	var bowl: WormFeeder = _put("WormFeeder", ROD_X) as WormFeeder
	var box: RequestBox = _put("RequestBox", ROD_X + 6) as RequestBox
	var home: WormBurrow = _put("WormBurrow", ROD_X + 3) as WormBurrow
	var before: Array = _titles()
	home.adopt(player, 3)
	home._timer = 0.0
	var sleeps: bool = await wait_until(func() -> bool: return home.state == WormBurrow.St.SLEEP, 4.0)
	var pick: Array = SchemeAdvice.picks(player)
	ok("червь спит голодный — «Червь сыт»", before.is_empty() and sleeps and box != null and pick.size() == 1
			and String(pick[0]["title"]) == "Червь сыт" and pick[0]["cell"] == bowl.cell, str(_titles()))
	var spot: Dictionary = GhostPlan.spot_for(player, _scheme("Червь сыт"), bowl.cell)
	var g: GhostPlan = GhostPlan.start(spot["s"], spot["at"])
	var need: int = g.pending()
	_fill(g)
	await _settle()
	var chest: Chest = null
	for m in World.machines.values():
		if m is Chest and not (m is RequestBox) and absi((m as Chest).cell.x - bowl.cell.x) <= 3:
			chest = m
	if chest != null:
		chest.owner_uid = WormPets.uid_of(player)
		chest.receive_item(IDs.I.CHERRY, 20)
	var full: bool = await wait_until(func() -> bool: return bowl.sense_full() and home.state == WormBurrow.St.AWAY, 20.0)
	await wait(3.0)
	var lying: int = ItemEntity.lying(bowl.cell, IDs.I.CHERRY).size()
	ok("раздатчик наполнил кормушку, червь ушёл в рейс, лишнего на полу не больше одной штуки", spot["join"] == bowl.cell and need == 4
			and full and lying <= 1 and chest_count(chest, IDs.I.CHERRY) >= 20 - Balance.PET_FEEDER_CAP - 2 and _titles().is_empty(),
			"в кормушке %d, в сундуке %d, на полу %d, блоков %d" % [bowl.food(), chest_count(chest, IDs.I.CHERRY), lying, need])
	home.clear()
	_wipe()
	for e in ItemEntity.lying(bowl.cell, IDs.I.CHERRY):
		e.queue_free()
	await _settle()


# ------------------------------------------------------------------ ЛЕНТА

func _feed() -> void:
	SchemeAdvice.reset()
	SchemeAdvice.in_scenario = true
	_rod(ROD_X + 1, 0.3)
	var before: int = _said()
	SchemeAdvice.tick(SchemeAdvice.QUIET_START - 1.0)
	SchemeAdvice.tick(SchemeAdvice.LOOK_EVERY)
	var early: int = _said()
	for k in 3:
		SchemeAdvice.tick(SchemeAdvice.LOOK_EVERY)
	var held: int = _said()
	for k in 4:
		SchemeAdvice.tick(SchemeAdvice.LOOK_EVERY)
	var once: int = _said()
	for k in 200:
		SchemeAdvice.tick(SchemeAdvice.LOOK_EVERY)
	ok("лента ждёт, говорит один раз и молчит дальше", before == 0 and early == 0 and held == 0 and once == 1 and _said() == 1,
			"%d %d %d %d %d" % [before, early, held, once, _said()])
	var line: String = ""
	for e in UI.hud.notes:
		if String(e.get("text", "")).contains("Пруд дышит"):
			line = String(e["text"])
	ok("строка ленты называет беду, схему и клавишу", line.contains("Рыбы в пруду мало") and line.contains("[N]") and fits_feed(line), line)
	SchemeAdvice.in_scenario = false
	SchemeAdvice.reset()
	_wipe()


## Совет на шести языках: строка ленты влезает, «почему» помещается на странице самого узкого окна ПК.
func _words() -> void:
	var says: Array = [   # i18n: нет — ключи каталога, переводит цикл ниже
		[SchemeAdvice.POND, "Рыбы в пруду мало: %d из %d. Пусть подрастёт.", [12, 48]],   # i18n: нет
		[SchemeAdvice.LOCK, "Из копилки унесли рыбок: %d. Замок отдаст меньше.", [12]],   # i18n: нет
		[SchemeAdvice.FULL, "Копилка полна: новый улов класть некуда.", []],   # i18n: нет
		[SchemeAdvice.HAUL, "Заказ не набран. Пусть вещи возит заводной котик.", []],   # i18n: нет
		[SchemeAdvice.BAKE, "Пироги не набраны. Плоды в печку отнесёт заводной котик.", []],   # i18n: нет
		[SchemeAdvice.ORDER, "Заказ не набран. Луч позовёт работника к верстаку.", []],   # i18n: нет
		[SchemeAdvice.RACE, "Ты отстаёшь на ярмарке. Луч позовёт продавца сразу.", []],   # i18n: нет
		[SchemeAdvice.MINER, "Ты глубоко: тут много руды, и котик накопает её сам.", []],   # i18n: нет
		[SchemeAdvice.FEED, "Червь спит голодный. Лакомства даст раздатчик.", []],   # i18n: нет
		[SchemeAdvice.BURN, "Горелка жжёт топливо и днём. Луч огонька включит её на ночь.", []],   # i18n: нет
		[SchemeAdvice.NIGHT, "Ночью верстак стоит. Накопленное солнце его разбудит.", []],   # i18n: нет
		[SchemeAdvice.ANSWER, "Снизу слышат стук. А видят ли они свет? Мигни лампой!", []],   # i18n: нет
	]
	var language: String = Tr.language()
	var touch: bool = UI.touch_on
	var font: Font = ThemeDB.fallback_font
	var wide: PackedStringArray = []
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for e in says:
			var why: String = Tr.s(String(e[1])) % (e[2] as Array)
			if font.get_string_size(why, HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FONT["small"]).x > WHY_W:
				wide.append("%s, страница: %s" % [lang, why])
			for on in [false, true]:
				UI.touch_on = on
				var line: String = SchemeAdvice.tip_line({"title": e[0], "why": why})
				if not fits_feed(line) or (lang != "ru" and has_cyrillic(line)):
					wide.append("%s, лента: %s" % [lang, line])
	UI.touch_on = touch
	Tr.set_language(language, false)
	ok("советы переведены и влезают в ленту и на страницу на шести языках", wide.is_empty(), " | ".join(wide))


func _said() -> int:
	var n: int = 0
	for e in UI.hud.notes:
		if String(e.get("text", "")).contains("Поможет схема"):
			n += 1
	return n


func _settle() -> void:
	for k in 2:
		World.beams.mark_dirty()
		await await_frame()
		await await_frame()
