extends ScenarioBase
## Крафт: открыть панель (I), скрафтить по рецепту → предмет в инвентаре.
##
## Панель открывается настоящей клавишей I — так же, как у человека.
##
## Рецепт выбираем кликом по видимой строке через обычную доставку событий GUI.

func run() -> void:
	# Заготовка: руда на ручной крафт.
	player.inv.add(IDs.I.COPPER_ORE, 5)
	var ore_before: int = player.inv.count_of(IDs.I.COPPER_ORE)
	ok("руда есть в инвентаре", ore_before > 0, "руды %d" % ore_before)

	# Открываем панель крафта.
	key_event(KEY_I)
	await wait(0.4)
	ok("панель крафта открыта", UI.blocking() and UI.panel.visible)

	# Ищем рецепт медного слитка.
	var recipes: Array = DB.recipes_for("hand")
	var rec: Dictionary = {}
	for r in recipes:
		if int(r["out"]) == IDs.I.COPPER_INGOT:
			rec = r
			break
	ok("рецепт медного слитка есть", not rec.is_empty())
	if rec.is_empty():
		key_event(KEY_I)
		await wait(0.2)
		finish()
		return

	# Рецепт должен быть открыт находкой руды и виден после прокрутки.
	var panel: InventoryPanel = UI.panel
	panel.focus_recipe(IDs.I.COPPER_INGOT)
	var row: int = panel._recipes("hand").find(rec) - panel.scroll
	ok("строка слитка видна", row >= 0 and row < panel.recipe_rows())
	var pos := panel.get_global_transform_with_canvas() * panel._recipe_row_rect(row).get_center()
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.position = pos
		ev.global_position = pos
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		get_viewport().push_input(ev, true)
	await wait(0.3)
	var ingots: int = player.inv.count_of(IDs.I.COPPER_INGOT)
	ok("слиток получен", ingots > 0, "слитков %d" % ingots)
	ok("руда списана", player.inv.count_of(IDs.I.COPPER_ORE) < ore_before,
			"было %d, стало %d" % [ore_before, player.inv.count_of(IDs.I.COPPER_ORE)])
	ok("счётчик крафта вырос", Game.stats_crafted > 0, "крафтов %d" % Game.stats_crafted)

	# Закрываем панель.
	key_event(KEY_I)
	await wait(0.3)
	ok("панель закрыта", not UI.blocking())
	finish()
