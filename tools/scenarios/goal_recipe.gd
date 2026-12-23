extends ScenarioBase
## Цель карточки «Сейчас» в списке рецептов рюкзака (запись игры ребёнка 21.12.2026: карточка звала
## «Сделай доску склада», всё для неё было, а рюкзак он открыл клавишей — и сделал из брёвен доски):
##  * рюкзак открыт клавишей — рецепт цели первой строкой, у него одно слово «цель», в подсказке —
##    «Это твоя цель сейчас.»; остальные рецепты — в прежнем порядке;
##  * слитка не хватает — первым слиток, вторым то, для чего он; слиток сделан при открытом окне —
##    строки не переехали, пометка осталась у доски склада;
##  * цель прежняя — прокрутка и раздел игрока на месте; цель сменилась — список с начала, раздел,
##    где её нет, сменяется на «Всё»;
##  * доска склада в рюкзаке — рецепт больше не цель; в мастерской целей нет;
##  * телефон лёжа и экран стоя: строка цели на экране, слово внутри строки.

const GOAL_WORD: String = "цель"

var panel: InventoryPanel = null
var _kept: Array = []


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	panel = UI.panel
	var hud: HUD = UI.hud
	var v: Voyage = Game.voyage
	if panel == null or hud == null or v == null:
		ok("рюкзак, HUD и котолёт есть", false)
		finish()
		return
	_kept = [IDs.I.LOG, IDs.I.COPPER_INGOT, IDs.I.COPPER_ORE, IDs.I.STORAGE]
	var had: Dictionary = {}
	for id in _kept:
		had[id] = player.inv.count_of(id)
	var cat0: int = panel.cat
	var scroll0: int = panel.scroll
	var need: Dictionary = DB.find_recipe_for(IDs.I.STORAGE)["in"]

	# Всё для доски склада на руках — окно открывают клавишей, как ребёнок.
	_set_count(IDs.I.STORAGE, 0)
	_set_count(IDs.I.COPPER_ORE, 4)
	_set_count(IDs.I.LOG, int(need[IDs.I.LOG]))
	_set_count(IDs.I.COPPER_INGOT, int(need[IDs.I.COPPER_INGOT]))
	hud._compute_tracker()
	ok("карточка зовёт сделать доску склада", hud.card_text == "Сделай доску склада"
			and hud.recipe_goals() == [IDs.I.STORAGE], "%s · %s" % [hud.card_text, str(hud.recipe_goals())])
	panel.set_cat(CraftCats.ALL)
	key_event(KEY_I)
	await wait(0.4)
	var rows: Array = panel.listed()
	var plain: Array = DB.recipes_for("hand").filter(func(r: Dictionary) -> bool: return DB.recipe_unlocked(r, player))
	var was: int = plain.find(DB.find_recipe_for(IDs.I.STORAGE))
	print("  ЗАМЕР: рецепт цели — строка 1 из %d (была %d-й, без прокрутки видно %d)" % [rows.size(), was + 1, panel.recipe_rows()])
	ok("рюкзак открыт клавишей — рецепт цели первой строкой", panel.visible and _first() == IDs.I.STORAGE
			and panel.scroll == 0, DB.item_name(_first()))
	var rest: Array = rows.slice(1)
	plain.remove_at(was)
	ok("остальные рецепты — в прежнем порядке", rest == plain, "%d и %d" % [rest.size(), plain.size()])
	ok("слово «цель» — у одной строки, внутри неё", await _marks() == 1 and _mark_in(0))
	var tip: Array = panel._recipe_tooltip(DB.find_recipe_for(IDs.I.STORAGE)).map(func(l: Dictionary) -> String: return String(l["t"]))
	var tip2: Array = panel._recipe_tooltip(DB.find_recipe_for(IDs.I.PLANKS)).map(func(l: Dictionary) -> String: return String(l["t"]))
	ok("подсказка рецепта говорит, что это цель, у другого рецепта — нет", tip.has("Это твоя цель сейчас.")
			and not tip2.has("Это твоя цель сейчас."), " | ".join(PackedStringArray(tip)))

	# Цель прежняя: прокрутка и раздел — как оставил игрок.
	panel.scroll = 3
	panel.open(player)
	ok("цель прежняя — прокрутка игрока на месте", panel.scroll == 3, str(panel.scroll))
	panel.close()

	# Не хватает слитка: первым — он, вторым — то, ради чего.
	_set_count(IDs.I.COPPER_INGOT, int(need[IDs.I.COPPER_INGOT]) - 1)
	hud._compute_tracker()
	var other: int = -1
	for c in CraftCats.COUNT:
		if c != CraftCats.ALL and not CraftCats.in_cat(IDs.I.COPPER_INGOT, c) and panel.cat_list().has(c):
			other = c
	if other >= 0:
		panel.set_cat(other)
	panel.scroll = 3
	panel.open(player)
	rows = panel.listed()
	ok("не хватает слитка — первым слиток, вторым доска склада, список с начала и во «Всё»",
			_first() == IDs.I.COPPER_INGOT and int(rows[1]["out"]) == IDs.I.STORAGE and panel.scroll == 0
			and panel.cat == CraftCats.ALL and other >= 0, "%s, %s · раздел %d из-под %d" % [DB.item_name(_first()),
			DB.item_name(int(rows[1]["out"])), panel.cat, other])
	ok("помечены обе строки", await _marks() == 2)
	var before: Array = rows.duplicate()
	panel._craft(DB.find_recipe_for(IDs.I.COPPER_INGOT))
	await wait(0.8)
	ok("слиток сделан при открытом окне — строки на местах, пометка только у доски склада", panel.listed() == before
			and hud.recipe_goals() == [IDs.I.STORAGE] and await _marks() == 1 and _mark_in(1), str(hud.recipe_goals()))
	panel.close()

	# Телефон лёжа и экран стоя.
	var touch0: bool = UI.touch_on
	for screen in [[Vector2(1600, 720), "телефон лёжа"], [Vector2(1280, 2844), "экран стоя"]]:
		UI.touch_on = true
		UI.force_canvas = screen[0]
		hud._compute_tracker()
		panel.open(player)
		ok("%s: строка цели первая, слово внутри неё" % screen[1], _first() == IDs.I.STORAGE and await _marks() == 1
				and _mark_in(0))
		panel.close()
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0

	# Доска склада в рюкзаке: делать её больше не зовут.
	panel.open(player)
	panel._craft(DB.find_recipe_for(IDs.I.STORAGE))
	await wait(0.8)
	ok("доска склада сделана — рецепт больше не цель", player.inv.count_of(IDs.I.STORAGE) == 1
			and not hud.recipe_goals().has(IDs.I.STORAGE) and not panel._goals.has(IDs.I.STORAGE),
			"%s · %s" % [hud.card_text, str(hud.recipe_goals())])
	panel.close()

	await _full_bag(hud, need)

	# Мастерская: карточка пуста — и целей в рюкзаке нет.
	_set_count(IDs.I.STORAGE, 0)
	var creative0: bool = Game.creative
	Game.creative = true
	hud._compute_tracker()
	var none: bool = panel._goals_now().is_empty()
	Game.creative = creative0
	ok("в мастерской целей в рюкзаке нет", none)

	for id in _kept:
		_set_count(id, int(had[id]))
	panel._cache_size = -1
	panel.cat = cat0
	panel.scroll = scroll0
	hud._compute_tracker()
	UI.hud.clear_notes()
	player.invuln = 0.0
	finish()


## Рюкзак полон: сделанная доска склада лежит у ног, и карточка говорит о ней, а не о брёвнах на вторую
## («Снег», сид 777, #1516). Игрок бросает стопку клавишей Q — доска прыгает в рюкзак.
func _full_bag(hud: HUD, need: Dictionary) -> void:
	_set_count(IDs.I.STORAGE, 0)
	_set_count(IDs.I.COPPER_ORE, 0)
	_set_count(IDs.I.LOG, int(need[IDs.I.LOG]) + 2)
	_set_count(IDs.I.COPPER_INGOT, int(need[IDs.I.COPPER_INGOT]) + 1)
	var had: int = player.inv.count_of(IDs.I.STONE)
	while not player.inv.is_full():
		player.inv.add(IDs.I.STONE, 50)
	hud._compute_tracker()
	var asked: String = hud.card_text
	InvOps.do_craft(player, DB.find_recipe_for(IDs.I.STORAGE), null)
	hud._compute_tracker()
	ok("рюкзак полон, доска у ног — «Освободи место в рюкзаке», а не «Собери брёвна»", asked == "Сделай доску склада"
			and player.inv.count_of(IDs.I.STORAGE) == 0 and hud.card_text == "Освободи место в рюкзаке"
			and hud.card_at.distance_to(player.global_position) < 64.0
			and hud.tracker_detail.ends_with("лишнее возьми в рюкзаке и жми Q"), "%s · %s" % [hud.card_text, hud.tracker_detail])
	panel.open(player)
	var threw: int = 0
	for s in player.inv.size:
		if threw == 0 and player.inv.get_slot(s).id == IDs.I.STONE:
			threw = panel.drop_slot("inv", s, player.inv.get_slot(s).count)
	panel.close()
	for k in 40:
		if player.inv.count_of(IDs.I.STORAGE) > 0:
			break
		await wait(0.1)
	hud._compute_tracker()
	ok("бросил стопку камня — доска в рюкзаке, «Поставь доску склада»", threw > 0
			and hud.card_text == "Поставь доску склада", "брошено %d · %s" % [threw, hud.card_text])
	_set_count(IDs.I.STORAGE, 0)
	_set_count(IDs.I.STONE, had)


func _first() -> int:
	return int(panel.listed()[0]["out"])


func _set_count(id: int, n: int) -> void:
	var now: int = player.inv.count_of(id)
	if now > n:
		player.inv.remove_id(id, now - n)
	elif now < n:
		player.inv.add(id, n - now)


## Сколько строк на экране помечено словом «цель» (последний кадр окна).
var _seen: Array = []


func _marks() -> int:
	panel.mouse_pos = Vector2(-1, -1)
	panel.text_audit = []
	panel.queue_redraw()
	for k in 3:
		await get_tree().process_frame
	_seen = []
	for e in panel.text_audit:
		if String(e["full"]) == GOAL_WORD and String(e["text"]) == GOAL_WORD and String(e["tag"]) == "recipe":
			_seen.append(e)
	panel.text_audit = null
	return _seen.size()


## Слово «цель» — внутри строки row списка.
func _mark_in(row: int) -> bool:
	return not _seen.is_empty() and panel._recipe_row_rect(row).encloses(_seen[0]["rect"])
