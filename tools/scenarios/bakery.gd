extends ScenarioBase
## Пекарня (#1203, docs/cats.md «Пекарня»; хотелка детей: «мука из пшеницы, молоко, хлеб, яблочный
## пирог, печенье»). Печка печёт не только вишнёвый пирог: что в лапе — то и печёт.
##  * данные: хлеб, яблочный пирог и кокосовое печенье — еда, не ставятся; рецепты печки;
##    у каждой выпечки «что это» и «где взять», у печки шаг про лапу; строку печки открывает и они;
##  * лапа выбирает (Oven.bake_for): вишня — вишнёвый, яблоко — яблочный, кокос — печенье,
##    мука — хлеб, выпечка — она же; яйцо, уголь, пустая лапа — то, что печка пекла; в Снегу
##    шишка — вишнёвый пирог;
##  * подсказка у печки — про то, что испечёт E с этой лапой;
##  * E с мукой: не хватает угля — печка говорит, чего, и не переходит на хлеб; хватает — хлеб;
##  * печка печёт пирог, E с кокосом — переходит на печенье: яйца и вишни прошлой выпечки — в
##    рюкзак, мука и уголь остаются, пирог в печи допекается пирогом; печенья выходит горсть;
##  * тележка возит то, что нужно выпечке печки: хлебу яйца не нужны;
##  * сохранение и запись сети помнят, что печка печёт и что в печи; незнакомое из файла — пирог;
##  * печь пекарни Города печёт по лапе, сразу; лавка пекарни и прилавок торгуют выпечкой.

## Площадка в небе: каменный пол в ряду P от клетки bx.
const P: int = 30
const TILE: float = 16.0
const W: int = 16

var bx: int = 0
var top: float = float(P) * TILE


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_data()
	_paw()
	_build()
	await _hints()
	await _bread()
	await _switch()
	_cart()
	_save_net()
	_city()
	_trade()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var food: bool = true
	for id in [IDs.I.BREAD, IDs.I.APPLE_PIE, IDs.I.COOKIE]:
		food = food and DB.item_food(int(id)) > 0.0 and float(Balance.FATIGUE_FOOD.get(int(id), 0.0)) > 0.0 \
				and DB.item_place(int(id)) == "" and DB.item_max_stack(int(id)) >= 20
	ok("хлеб, яблочный пирог и печенье — еда: лечат и бодрят, не ставятся", food
			and DB.item_name(IDs.I.BREAD) == "Хлеб" and DB.item_name(IDs.I.APPLE_PIE) == "Яблочный пирог"
			and DB.item_name(IDs.I.COOKIE) == "Кокосовое печенье")
	ok("яблочный пирог сытный, как вишнёвый; хлеб сытнее яйца и плодов; горсть печенья сытнее кокоса",
			DB.item_food(IDs.I.APPLE_PIE) == DB.item_food(IDs.I.PIE) and DB.item_food(IDs.I.BREAD) > DB.item_food(IDs.I.COCONUT)
			and DB.item_food(IDs.I.COOKIE) * float(Balance.COOKIE_OUT) > DB.item_food(IDs.I.COCONUT))
	ok("выпечка печки по номерам: вишнёвый пирог, яблочный, хлеб, печенье, блинчики", Oven.BAKES == [IDs.I.PIE,
			IDs.I.APPLE_PIE, IDs.I.BREAD, IDs.I.COOKIE, IDs.I.PANCAKE] and Oven.item_of(Oven.BREAD) == IDs.I.BREAD
			and Oven.out_of(Oven.COOKIE) == Balance.COOKIE_OUT
			and Oven.out_of(Oven.BREAD) == 1 and Oven.out_of(Oven.PIE) == 1)
	var apple: String = Oven.needs_text("", Oven.APPLE_PIE)
	var bread: String = Oven.needs_text("", Oven.BREAD)
	var cookie: String = Oven.needs_text("", Oven.COOKIE)
	ok("рецепты: «%s», «%s», «%s»" % [apple, bread, cookie], apple == "мука, яйцо, яблоко × %d и уголь" % Balance.PIE_CHERRIES
			and bread == "мука × %d и уголь" % Balance.BREAD_FLOUR and cookie == "мука, кокос и уголь"
			and Oven.needs_text() == "мука, яйцо, вишня × %d и уголь" % Balance.PIE_CHERRIES)
	var noted: bool = true
	for id in [IDs.I.BREAD, IDs.I.APPLE_PIE, IDs.I.COOKIE]:
		noted = noted and ItemNotes.about(int(id)) != "" and ItemNotes.how_to_get(int(id)).contains("печке")
	var paw_step: bool = false
	for step in ItemNotes.howto(IDs.I.OVEN):
		paw_step = paw_step or String(step).contains("кокос — печенье")
	ok("у выпечки — «что это» и «где взять», у печки — шаг про лапу", noted and paw_step
			and ItemNotes.how_to_get(IDs.I.BREAD).contains("мукой в лапе"), ItemNotes.how_to_get(IDs.I.BREAD))
	var signs: bool = true
	for id in [IDs.I.BREAD, IDs.I.APPLE_PIE, IDs.I.COOKIE]:
		signs = signs and DB.BAKE_SIGNS.has(int(id))
	ok("строку печки в рецептах открывает и новая выпечка", signs)


## Лапа выбирает выпечку.
func _paw() -> void:
	var picks: Dictionary = {IDs.I.CHERRY: Oven.PIE, IDs.I.APPLE: Oven.APPLE_PIE, IDs.I.COCONUT: Oven.COOKIE,
			IDs.I.FLOUR: Oven.BREAD, IDs.I.PIE: Oven.PIE, IDs.I.BREAD: Oven.BREAD, IDs.I.APPLE_PIE: Oven.APPLE_PIE,
			IDs.I.COOKIE: Oven.COOKIE, IDs.I.EGG: -1, IDs.I.COAL: -1, IDs.I.STONE: -1, IDs.I.NONE: -1}
	var bad: Array = []
	for id in picks:
		if Oven.bake_for(int(id)) != int(picks[id]):
			bad.append("%s → %d" % [DB.item_name(int(id)), Oven.bake_for(int(id))])
	ok("лапа выбирает: вишня — вишнёвый, яблоко — яблочный, кокос — печенье, мука — хлеб; яйцо и уголь — ничего",
			bad.is_empty(), ", ".join(PackedStringArray(bad)))
	var cone: int = IDs.I.SEED_SPRUCE
	var meadow_cone: int = Oven.bake_for(cone)
	var here: String = World.biome
	World.biome = Biomes.SNOW
	var snow_cone: int = Oven.bake_for(cone)
	World.biome = here
	ok("в Снегу шишка в лапе — вишнёвый пирог, в Мурграде шишка ничего не выбирает", snow_cone == Oven.PIE and meadow_cone == -1)


# ------------------------------------------------------------------ ПЕЧКА

func _build() -> void:
	bx = World.beacon_cell.x + 30
	if World.village_cell.x >= 0 and absi(World.village_cell.x - (bx + W / 2)) < 90:
		bx = World.beacon_cell.x - 60
	clear_box(Vector2i(bx - 6, 0), W + 13, P + 6)
	for x in range(bx, bx + W + 1):
		World.set_tile(x, P, IDs.T.STONE)


func _cell(col: int) -> Vector2i:
	return Vector2i(bx + col, P - 1)


## Поставить героя на площадку в клетку col и дождаться земли.
func _stand(col: int) -> void:
	release_all()
	player.global_position = Vector2(float(bx + col) * TILE + 8.0, top - 11.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Рюкзак пуст; в нём — только то, что дали: {предмет: сколько}. В лапе — hold (0 — пустая лапа).
func _pack(items: Dictionary, hold: int = 0) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	for id in items:
		player.inv.add(int(id), int(items[id]))
	player.inv.changed.emit()
	if hold > 0 and slot_of(hold) >= 0 and slot_of(hold) < player.inv.hotbar_size:
		player.inv.selected = slot_of(hold)
	else:
		select_empty_slot()


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)


func _oven() -> Oven:
	return World.machines.get(_cell(6)) as Oven


## Подсказка у печки — про то, что испечёт E с этой лапой.
func _hints() -> void:
	await _stand(4)
	var oven: Oven = put_machine("Oven", _cell(6), 0) as Oven
	if oven == null:
		return
	aim(oven.global_position)
	var rows: Array = [
		[0, "[E] — в печку: мука, яйцо, вишня × %d, уголь" % Balance.PIE_CHERRIES],
		[IDs.I.APPLE, "[E] — в печку: мука, яйцо, яблоко × %d, уголь" % Balance.PIE_CHERRIES],
		[IDs.I.FLOUR, "[E] — хлеб: мука × %d, уголь" % Balance.BREAD_FLOUR],
		[IDs.I.COCONUT, "[E] — печенье: мука, кокос, уголь"],
		[IDs.I.EGG, "[E] — в печку: мука, яйцо, вишня × %d, уголь" % Balance.PIE_CHERRIES],
	]
	var bad: Array = []
	for row in rows:
		_pack({int(row[0]): 1} if int(row[0]) > 0 else {}, int(row[0]))
		await wait(0.25)
		var want: String = String(row[1]) + " · [X] — забрать"
		if UI.hud.hint_text != want:
			bad.append("«%s»" % UI.hud.hint_text)
	ok("подсказка у печки — про то, что в лапе: пустая лапа и яйцо — пирог, яблоко — яблочный, мука — хлеб, кокос — печенье",
			bad.is_empty(), "; ".join(PackedStringArray(bad)))


## Хлеб: с мукой в лапе, без угля печка не переходит.
func _bread() -> void:
	var oven: Oven = _oven()
	if oven == null:
		return
	_pack({IDs.I.FLOUR: Balance.BREAD_FLOUR}, IDs.I.FLOUR)
	UI.hud.clear_notes()
	await _press_e()
	ok("мука в лапе, угля нет: «Для хлеба нужно …», печка ничего не взяла и печёт прежнее", oven.bake == Oven.PIE
			and oven.stock.is_empty() and not oven.baking and player.inv.count_of(IDs.I.FLOUR) == Balance.BREAD_FLOUR
			and note_has("Для хлеба нужно: мука × %d и уголь. Не хватает: уголь." % Balance.BREAD_FLOUR)
			and note_has("в земле"))
	_pack({IDs.I.FLOUR: Balance.BREAD_FLOUR, IDs.I.COAL: Balance.BREAD_COAL}, IDs.I.FLOUR)
	UI.hud.clear_notes()
	await _press_e()
	ok("мука и уголь: печка печёт хлеб — «Заложено! Хлеб испечётся …»", oven.bake == Oven.BREAD and oven.baking
			and oven.in_oven == Oven.BREAD and player.inv.count_of(IDs.I.FLOUR) == 0 and player.inv.count_of(IDs.I.COAL) == 0
			and note_has("Заложено! Хлеб испечётся через %d секунд" % int(Balance.OVEN_BAKE_TIME)))
	await wait(0.3)
	ok("подсказка: хлеб печётся", UI.hud.hint_text.begins_with("[E] — заложить ещё. Хлеб печётся:"), "«%s»" % UI.hud.hint_text)
	var baked: bool = await wait_until(func() -> bool: return oven.made == 1, Balance.OVEN_BAKE_TIME + 2.0)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.BREAD) == 1, 3.0)
	ok("хлеб испёкся и уже в рюкзаке", baked and got and player.inv.count_of(IDs.I.PIE) == 0,
			"хлеба %d" % player.inv.count_of(IDs.I.BREAD))
	# Пустая лапа: печка печёт то, что пекла, — снова хлеб.
	_pack({IDs.I.FLOUR: Balance.BREAD_FLOUR, IDs.I.COAL: Balance.BREAD_COAL})
	UI.hud.clear_notes()
	await _press_e()
	ok("пустая лапа — печка печёт прежнее: снова хлеб", oven.bake == Oven.BREAD and oven.in_oven == Oven.BREAD and oven.baking)
	await wait_until(func() -> bool: return oven.made == 2, Balance.OVEN_BAKE_TIME + 2.0)
	await wait(0.3)


## Печка печёт пирог; E с кокосом — переходит на печенье.
func _switch() -> void:
	var oven: Oven = _oven()
	if oven == null:
		return
	var chest: Chest = put_machine("Chest", _cell(8), 0) as Chest
	oven.set_process(false)
	oven.bake = Oven.PIE
	oven.in_oven = Oven.PIE
	oven.stock = {IDs.I.FLOUR: 2, IDs.I.EGG: 2, IDs.I.CHERRY: 2 * Balance.PIE_CHERRIES, IDs.I.COAL: 2}
	oven._in_work = {IDs.I.FLOUR: Balance.PIE_FLOUR, IDs.I.EGG: Balance.PIE_EGGS, IDs.I.CHERRY: Balance.PIE_CHERRIES,
			IDs.I.COAL: Balance.PIE_COAL}
	oven.baking = true
	oven.job = Balance.OVEN_BAKE_TIME - 0.5
	var made0: int = oven.made
	# Кокоса в рюкзаке нет: печка говорит, чего не хватает, и печёт прежнее.
	_pack({IDs.I.CHERRY: 1}, IDs.I.CHERRY)
	player.inv.add(IDs.I.EGG, 1)
	UI.hud.clear_notes()
	oven.interact(player)
	ok("вишня в лапе — печка и так печёт пирог: E закладывает его, а не переходит", oven.bake == Oven.PIE)
	_pack({IDs.I.COCONUT: 1}, IDs.I.COCONUT)
	UI.hud.clear_notes()
	oven.interact(player)
	var flour_left: int = int(oven.stock.get(IDs.I.FLOUR, 0))
	ok("кокос в лапе: печка печёт печенье, лишнее для него — снова в рюкзаке, мука и уголь остались в печке",
			oven.bake == Oven.COOKIE and oven.in_oven == Oven.PIE and oven.baking
			and player.inv.count_of(IDs.I.EGG) == 2 and player.inv.count_of(IDs.I.CHERRY) == 2 * Balance.PIE_CHERRIES
			and player.inv.count_of(IDs.I.COCONUT) == 0 and flour_left == 2 and int(oven.stock.get(IDs.I.COAL, 0)) == 2
			and not oven.stock.has(IDs.I.EGG) and not oven.stock.has(IDs.I.CHERRY) and oven.sets() == 1
			and note_has("Заложено! В печке припасов ещё на 1 противень") and note_has("Припасы прошлой выпечки — снова в рюкзаке"),
			"печка %s, рюкзак: яиц %d, вишен %d" % [str(oven.stock), player.inv.count_of(IDs.I.EGG), player.inv.count_of(IDs.I.CHERRY)])
	oven.set_process(true)
	var pie: bool = await wait_until(func() -> bool: return oven.made == made0 + 1, 3.0)
	ok("пирог в печи допёкся пирогом и лёг в сундук", pie and chest != null and chest_count(chest, IDs.I.PIE) == 1
			and chest_count(chest, IDs.I.COOKIE) == 0)
	var cookies: bool = await wait_until(func() -> bool: return oven.made == made0 + 2, Balance.OVEN_BAKE_TIME + 3.0)
	await wait(0.2)
	ok("следом испеклось печенье: в сундуке горсть — %d штуки" % Balance.COOKIE_OUT, cookies and chest != null
			and chest_count(chest, IDs.I.COOKIE) == Balance.COOKIE_OUT and not oven.baking,
			"печенья %d" % (chest_count(chest, IDs.I.COOKIE) if chest != null else -1))
	remove_machine(_cell(8))
	await wait(0.1)


## Тележка возит припасы того, что печка печёт.
func _cart() -> void:
	var oven: Oven = _oven()
	if oven == null:
		return
	oven.set_process(false)
	oven.bake = Oven.BREAD
	oven.stock = {}
	ok("хлебу печка берёт муку и уголь, а яйца и вишни — нет", oven.input_accepts(IDs.I.FLOUR) and oven.input_accepts(IDs.I.COAL)
			and not oven.input_accepts(IDs.I.EGG) and not oven.input_accepts(IDs.I.CHERRY) and not oven.input_accepts(IDs.I.BREAD))
	var chest: Chest = put_machine("Chest", _cell(2), 0) as Chest
	var cart: WorkCart = put_machine("Cart", _cell(3), 0) as WorkCart
	chest.receive_item(IDs.I.EGG, 3)
	chest.receive_item(IDs.I.FLOUR, 2)
	ok("тележка везёт хлебу муку мимо яиц", cart != null and WorkCart.pick(chest, oven) == IDs.I.FLOUR
			and not WorkCart.accepts(oven, IDs.I.EGG), str(WorkCart.pick(chest, oven)))
	oven.bake = Oven.COOKIE
	ok("печенью — и кокос", oven.input_accepts(IDs.I.COCONUT) and not oven.input_accepts(IDs.I.APPLE))
	oven.bake = Oven.APPLE_PIE
	ok("яблочному пирогу — яблоки и яйца, а вишни — нет", oven.input_accepts(IDs.I.APPLE) and oven.input_accepts(IDs.I.EGG)
			and not oven.input_accepts(IDs.I.CHERRY))
	remove_machine(_cell(3))
	remove_machine(_cell(2))
	oven.bake = Oven.PIE
	oven.set_process(true)


## Сохранение и запись сети.
func _save_net() -> void:
	var a: Oven = put_machine("Oven", _cell(10), 0) as Oven
	var b: Oven = put_machine("Oven", _cell(12), 0) as Oven
	if a == null or b == null:
		return
	a.set_process(false)
	b.set_process(false)
	a.bake = Oven.COOKIE
	a.in_oven = Oven.BREAD
	a.stock = {IDs.I.FLOUR: 3, IDs.I.COCONUT: 2, IDs.I.COAL: 2}
	a._in_work = {IDs.I.FLOUR: Balance.BREAD_FLOUR, IDs.I.COAL: Balance.BREAD_COAL}
	a.baking = true
	a.job = 2.0
	var d: Dictionary = a.save_state()
	b.load_state(d)
	ok("сохранение помнит, что печка печёт и что в печи", b.bake == Oven.COOKIE and b.in_oven == Oven.BREAD and b.baking
			and b.stock == a.stock and b.sets() == 2, str(d))
	var old: Dictionary = d.duplicate(true)
	old.erase("bake")
	old.erase("in_oven")
	b.load_state(old)
	var old_ok: bool = b.bake == Oven.PIE and b.in_oven == Oven.PIE
	var junk: Dictionary = d.duplicate(true)
	junk["bake"] = 99
	junk["in_oven"] = "хлеб"
	junk["stock"] = {IDs.I.APPLE: 5, IDs.I.COCONUT: 500, IDs.I.STONE: 3}
	b.load_state(junk)
	ok("сохранение до пекарни — вишнёвый пирог; незнакомое из файла — тоже; яблоки и кокосы печка хранит",
			old_ok and b.bake == Oven.PIE and b.in_oven == Oven.PIE and int(b.stock.get(IDs.I.APPLE, 0)) == 5
			and int(b.stock.get(IDs.I.COCONUT, 0)) == 99 and not b.stock.has(IDs.I.STONE), str(b.stock))
	var bytes: PackedByteArray = a.net_state()
	var c: Oven = MachineBase.create("Oven") as Oven
	var used: int = c.apply_net_state(bytes)
	ok("запись сети: что печка печёт и что в печи", used == bytes.size() and c.bake == Oven.COOKIE and c.in_oven == Oven.BREAD
			and c.baking and c._net_sets == 2, "%d байт" % bytes.size())
	c.free()
	remove_machine(_cell(10))
	remove_machine(_cell(12))


# ------------------------------------------------------------------ ПЕКАРНЯ ГОРОДА И ТОРГОВЛЯ

func _city() -> void:
	var rows: Array = [
		[{IDs.I.FLOUR: Balance.BREAD_FLOUR, IDs.I.COAL: Balance.BREAD_COAL}, IDs.I.FLOUR, IDs.I.BREAD, 1, "Хлеб готов!"],
		[{IDs.I.FLOUR: 1, IDs.I.EGG: 1, IDs.I.APPLE: Balance.PIE_CHERRIES, IDs.I.COAL: 1}, IDs.I.APPLE, IDs.I.APPLE_PIE, 1,
				"Пирог готов! Яблочный"],
		[{IDs.I.FLOUR: 1, IDs.I.COCONUT: 1, IDs.I.COAL: 1}, IDs.I.COCONUT, IDs.I.COOKIE, Balance.COOKIE_OUT, "Печенье готово!"],
		[{IDs.I.FLOUR: 1, IDs.I.EGG: 1, IDs.I.CHERRY: Balance.PIE_CHERRIES, IDs.I.COAL: 1}, 0, IDs.I.PIE, 1, "Пирог готов! Вишнёвый"],
	]
	var bad: Array = []
	for row in rows:
		_pack(row[0], int(row[1]))
		var said: String = Tr.shown(HouseInterior.bake(player))
		var raw: String = HouseInterior.bake(player)
		if player.inv.count_of(int(row[2])) != int(row[3]) or not said.begins_with(String(row[4])) \
				or player.inv.count_of(IDs.I.FLOUR) != 0:
			bad.append("%s: «%s»" % [DB.item_name(int(row[2])), said])
		elif HouseInterior.BAKE_READY.has(raw):
			bad.append("второй раз без припасов: «%s»" % Tr.shown(raw))
	ok("печь пекарни печёт по лапе и сразу: мука — хлеб, яблоко — яблочный, кокос — горсть печенья, пустая лапа — вишнёвый",
			bad.is_empty(), "; ".join(PackedStringArray(bad)))
	_pack({IDs.I.FLOUR: 1, IDs.I.COAL: 1}, IDs.I.FLOUR)
	var lack: String = Tr.shown(HouseInterior.bake(player))
	ok("на хлеб муки мало: печь говорит, сколько нужно", lack.begins_with("Для хлеба нужно: мука × %d и уголь" % Balance.BREAD_FLOUR)
			and lack.contains("Не хватает: мука") and player.inv.count_of(IDs.I.FLOUR) == 1, lack)
	_pack({})


func _trade() -> void:
	var sold: Array = []
	for g in CityShop.GOODS["counter_pie"]:
		sold.append(int(g[0]))
	ok("лавка пекарни по очереди продаёт пирог, хлеб, яблочный пирог и печенье",
			sold == [IDs.I.PIE, IDs.I.BREAD, IDs.I.APPLE_PIE, IDs.I.COOKIE] and not CityShop.deal_of(IDs.I.COOKIE).is_empty(), str(sold))
	var bad: Array = []
	for id in [IDs.I.BREAD, IDs.I.APPLE_PIE, IDs.I.COOKIE]:
		var order: int = 0
		for g in Farm.GOODS:
			if int(g[0]) == int(id):
				order = int(g[1])
		var asked: int = 0
		var bare: int = 0
		for s in 40:
			for o in Farm.make_plan(1300 + s, Farm.STARS_MAX, Biomes.CITY, {int(id): order}):
				if int(o[0]) == int(id):
					asked += 1
			for o in Farm.make_plan(1300 + s, Farm.STARS_MAX, Biomes.CITY, {int(id): order - 1}):
				if int(o[0]) == int(id):
					bare += 1
		if order <= 0 or asked <= 0 or bare > 0 or not Farm.shelf_only(int(id), Biomes.CITY):
			bad.append("%s: заказ %d, с запасом %d, без %d" % [DB.item_name(int(id)), order, asked, bare])
	ok("у прилавка выпечка — товар «с полки»: лежит в сундуках — за ней приходят", bad.is_empty(),
			"; ".join(PackedStringArray(bad)))
