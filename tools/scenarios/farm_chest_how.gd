extends ScenarioBase
## Место без сундука по E говорит, где сундук взять (игра ребёнка 21.12.2026; docs/workers.md):
## корзина весь вечер ждала «поставь сундук рядом», ребёнок ставил ящики заказа, а сундук так и
## не сделал, хотя медной руды в рюкзаке было 17 — на сундук хватало.
##  * E у корзины без сундука — за строкой о месте вторая, по рюкзаку героя (Workplace.chest_how):
##    меди нет — слиток из руды, руду копают в жилах; руды хватает — «Руды у тебя хватает»; слитков
##    хватает — «открой рюкзак, раздел «Хозяйство»»; сундук в рюкзаке — «поставь его»; числа — из
##    рецептов; строка влезает в ленту на ПК и на телефоне;
##  * у корзины без работника, пенька лесоруба и верстака без сундука — то же;
##  * сундук поставлен — строки нет; сундук рядом с замочком — тоже нет (там «сундук рядом с
##    замочком»); удочка без копилки (её «нет сундука» — это копилка) этой строки не говорит.

const BASKET_DX: int = 1
const CHEST_DX: int = 3
const OTHER_DX: int = 12

var _row: int = 0
var _bx: int = 0
var _need: int = 0
var _per: int = 0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	var base: int = stand_in_corridor(1)
	_row = base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	Game.farm.clear()
	_need = int(DB.find_recipe_for(IDs.I.CHEST)["in"][IDs.I.COPPER_INGOT])
	_per = int(DB.find_recipe_for(IDs.I.COPPER_INGOT)["in"][IDs.I.COPPER_ORE])
	_empty_bag()
	await wait(0.3)
	var basket: Workplace = _place("Basket", BASKET_DX) as Workplace
	if basket == null:
		finish()
		return
	ok("корзина без сундука: место говорит «поставь сундук рядом»", basket.lacks_chest()
			and basket.lacks().contains("поставь сундук рядом"), basket.lacks())
	# Свободная корзина: строка «где взять сундук» — и без работника.
	_said(basket, "свободная корзина, меди нет — слиток из руды, руду копают в жилах",
			"Руду копают в жилах под землёй", true)
	ok("работник у корзины", Workers.try_hire(player, basket.global_position) != "" and basket.worker > 0)
	await wait(0.5)
	_said(basket, "корзина с работником, меди нет — то же", "Руду копают в жилах под землёй", true)
	player.inv.add(IDs.I.COPPER_ORE, _need * _per)
	_said(basket, "руды на сундук хватает — сначала слитки, «Руды у тебя хватает»", "руды хватает", true)
	player.inv.remove_id(IDs.I.COPPER_ORE, _per)
	player.inv.add(IDs.I.COPPER_INGOT, 1)
	_said(basket, "слиток и руда на остальные — тоже хватает", "руды хватает", true)
	_empty_bag()
	player.inv.add(IDs.I.COPPER_INGOT, _need)
	_said(basket, "слитков хватает — «открой рюкзак, раздел «Хозяйство»»", "(нужно %d): рюкзак, раздел «Хозяйство»" % _need, true)
	player.inv.add(IDs.I.CHEST, 1)
	_said(basket, "сундук в рюкзаке — «поставь его»", "Сундук у тебя в рюкзаке", true)
	_empty_bag()
	# Числа — из рецептов и Balance.
	UI.hud.clear_notes()
	basket.interact(player)
	var line: String = Tr.shown(Workplace.chest_how(player))
	ok("в строке числа из рецептов и радиус сундука", line.contains("(нужно %d)" % _need) and line.contains("(по %d)" % _per)
			and line.contains("%d клеток" % Balance.WORK_CHEST_CELLS), line)
	# Сундук поставлен — строки нет.
	var chest: Chest = _place("Chest", CHEST_DX) as Chest
	_said(basket, "сундук рядом — строки «где взять сундук» нет", "Сундук делают лапками", false)
	ok("с сундуком корзина его не просит", chest != null and not basket.lacks_chest(), basket.lacks())
	# Сундук с замочком: свой ответ, не «где взять».
	if chest != null:
		chest.stash = true
		_said(basket, "сундук рядом с замочком — строки «где взять сундук» нет", "Сундук делают лапками", false)
		ok("с замочком место говорит про замочек", basket.lacks().contains("замочком"), basket.lacks())
		remove_machine(Vector2i(_bx + CHEST_DX, _row))
	basket.worker = 0
	remove_machine(Vector2i(_bx + BASKET_DX, _row))
	await _others()
	_cleanup()
	finish()


## Пенёк лесоруба и верстак без сундука — та же строка; удочка без копилки — нет.
func _others() -> void:
	for kind in ["Lumber", "Bench"]:
		var m: Workplace = _place(kind, OTHER_DX) as Workplace
		if m == null:
			continue
		# Пустая лапа: вещь в лапе у верстака стала бы образцом.
		select_empty_slot()
		await wait(0.2)
		ok("%s без сундука: место его просит" % kind, m.lacks_chest(), m.lacks())
		_said(m, "%s без сундука — где взять сундук" % kind, "Руду копают в жилах под землёй", true)
		remove_machine(Vector2i(_bx + OTHER_DX, _row))
	var rod: Workplace = _place("Rod", OTHER_DX) as Workplace
	if rod != null:
		await wait(0.2)
		ok("удочке сундук не нужен — она его не просит", not rod.lacks_chest(), rod.lacks())
		_said(rod, "E у удочки — строки «где взять сундук» нет", "Сундук делают лапками", false)
		remove_machine(Vector2i(_bx + OTHER_DX, _row))


## E у места: в ленте есть (или нет) строка с part; если есть — она влезает в ленту целиком.
func _said(m: Workplace, label: String, part: String, want: bool) -> void:
	UI.hud.clear_notes()
	m.interact(player)
	var found: String = ""
	for t in note_texts():
		if String(t).contains(part):
			found = String(t)
	if want:
		ok(label, found != "" and fits_feed(found), " | ".join(PackedStringArray(note_texts())))
	else:
		ok(label, found == "", " | ".join(PackedStringArray(note_texts())))


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


## Меди и сундуков в рюкзаке нет, лапа пуста.
func _empty_bag() -> void:
	for id in [IDs.I.CHEST, IDs.I.COPPER_INGOT, IDs.I.COPPER_ORE]:
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	for dx in [BASKET_DX, CHEST_DX, OTHER_DX]:
		remove_machine(Vector2i(_bx + dx, _row))
	_empty_bag()
	UI.hud.clear_notes()
	Game.workers_waiting.clear()
	player.invuln = 0.0
