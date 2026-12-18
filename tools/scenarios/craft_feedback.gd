extends ScenarioBase
## Крафт понятен без README (#69): подсказка рецепта и обратная связь клика.
##
## Мышь — настоящими событиями в _gui_input панели, как в inventory_transfer.
## 1. Наведение на рецепт с нехваткой: подсказка называет вход словами,
##    «есть 0 / нужно 2», и как его добыть («копай жилы под землёй», «сделай лапками:
##    песок ×2»).
## 2. Клик по нему: ничего не скрафчено, строка обратной связи называет нехватку и как
##    добыть первое, чего не хватает; строка рецепта вспыхивает красным.
## 3. Рецепт без чертежа в списке не рисуется (#169).
## Станков больше нет (#170): вкладка одна, «Крафт».
## 4. Успешный ручной крафт: «Скрафчено: …», вспышка зелёная.
## 5. Без мыши (ADR-032): ↓ выбирает рецепт, подсказка — про выбранный, Enter делает его;
##    мышь сдвинули — выбор клавишами гаснет.

var panel: InventoryPanel = null


func run() -> void:
	player.invuln = 1.0e9
	panel = UI.panel
	stand_in_corridor(12)
	await wait(0.3)
	player.inv.remove_id(IDs.I.COPPER_ORE, player.inv.count_of(IDs.I.COPPER_ORE))
	player.inv.mark_seen(IDs.I.COPPER_ORE)
	var hand: Array = DB.recipes_for("hand")
	var copper: Dictionary = _find(hand, IDs.I.COPPER_INGOT)
	var burner: Dictionary = _find(hand, IDs.I.BURNER)
	ok("рецепты медного слитка и горелки есть", not copper.is_empty() and not burner.is_empty())
	if copper.is_empty() or burner.is_empty():
		finish()
		return

	key_event(KEY_I)
	await wait(0.3)
	ok("панель открыта", panel.visible)

	# ---- 1. Подсказка рецепта с нехваткой ----------------------------------------
	# Строка — в списке панели, не в полном DB: закрытые чертежи там не рисуются.
	var row: Rect2 = _row_of(panel._recipes("hand"), copper)
	await _move(row.position + Vector2(60, 12))
	# _tip_target — то, что рисует окно: у мыши это рецепт под курсором (у пальца — только «осмотр»).
	var tip: String = _joined(panel._tooltip_for(panel._tip_target()))
	ok("подсказка называет вход словами и «есть/нужно»", tip.contains("Медная руда — есть 0 / нужно 2"), tip)
	ok("подсказка называет выход и как делается", tip.contains("Медный слиток") and tip.contains("Делается лапками"), tip)
	ok("подсказка говорит, как добыть то, чего не хватает, и не называет нехватку второй раз",
			tip.contains("Медная руда — есть 0 / нужно 2 | копай жилы под землёй") and not tip.contains("Не хватает"), tip)
	# Вход, который сам делается лапками, подсказка раскрывает составом; про вход, которого
	# хватает, молчит.
	var mirror: Dictionary = _find(hand, IDs.I.MIRROR)
	var glass: int = player.inv.count_of(IDs.I.GLASS)
	player.inv.remove_id(IDs.I.GLASS, glass)
	player.inv.add(IDs.I.COPPER_INGOT, 2)
	panel._count_inventory()
	var mtip: String = _joined(panel._recipe_tooltip(mirror))
	ok("не хватает стекла — подсказка зеркала называет, из чего оно; про слитки, которых хватает, молчит",
			mtip.contains("Стекло — есть 0 / нужно 1 | сделай лапками: песок ×2")
			and not mtip.contains("сделай лапками: медная руда"), mtip)
	player.inv.remove_id(IDs.I.COPPER_INGOT, 2)
	if glass > 0:
		player.inv.add(IDs.I.GLASS, glass)
	panel._count_inventory()

	# ---- 2. Клик с нехваткой --------------------------------------------------------
	var ingots: int = player.inv.count_of(IDs.I.COPPER_INGOT)
	await _click(row.position + Vector2(60, 12))
	ok("с нехваткой ничего не скрафчено", player.inv.count_of(IDs.I.COPPER_INGOT) == ingots)
	ok("обратная связь: чего не хватает и как это добыть",
			panel.last_feedback == "Не хватает: Медная руда (ещё 2) — копай жилы под землёй.", panel.last_feedback)
	ok("строка рецепта вспыхнула красным", not panel._flash_ok and panel._flash_rec == copper)

	# ---- 3. Рецепт без чертежа скрыт; горелка открыта сразу -------------------------
	var wall: Dictionary = _find(DB.recipes, IDs.I.STEEL_WALL)
	ok("стальная стена без чертежа не в списке панели", wall.is_empty() or not panel._recipes("hand").has(wall))
	ok("вкладка одна — «Крафт»", panel.TABS.size() == 1 and String(panel.TABS[0]) == "Крафт")
	for id in burner["in"].keys():
		player.inv.add(int(id), int(burner["in"][id]))
	panel._check_cache()
	var arow: Rect2 = _row_of(panel._recipes("hand"), burner)
	await _click(arow.position + Vector2(60, 12))
	ok("горелка скрафчена без дерева технологий", player.inv.count_of(IDs.I.BURNER) == 1)
	panel.scroll = 0

	# ---- 4. Успешный ручной крафт --------------------------------------------------
	player.inv.add(IDs.I.COPPER_ORE, 4)
	await _click(_row_of(panel._recipes("hand"), copper).position + Vector2(60, 12))
	ok("слиток скрафчен кликом мыши", player.inv.count_of(IDs.I.COPPER_INGOT) == ingots + 1)
	ok("обратная связь «Скрафчено: Медный слиток»", panel.last_feedback.begins_with("Скрафчено: Медный слиток"),
			panel.last_feedback)
	ok("строка рецепта вспыхнула зелёным", panel._flash_ok and panel._flash_rec == copper)

	# ---- 5. Без мыши: ↓ ↑ выбирают рецепт, Enter делает (ADR-032) -------------------
	player.inv.add(IDs.I.COPPER_ORE, 2)
	var ingots2: int = player.inv.count_of(IDs.I.COPPER_INGOT)
	panel.scroll = 0
	panel._pick_off()
	await _tap(KEY_DOWN)
	var first_pick: bool = panel.pick == 0 and not panel.picked_recipe().is_empty()
	var guard: int = 0
	while panel.picked_recipe() != copper and guard < 120:
		await _tap(KEY_DOWN)
		guard += 1
	var on_copper: bool = panel.picked_recipe() == copper
	var seen: bool = panel.scroll <= panel.pick and panel.pick < panel.scroll + panel.recipe_rows()
	var tip2: String = _joined(panel._tooltip_for(panel._tip_target()))
	await _tap(KEY_ENTER)
	ok("без мыши: первое ↓ — верхний рецепт, ↓ ведут к слитку (строка видна), подсказка — про него; Enter — слиток сделан",
			first_pick and on_copper and seen and tip2.contains("Медный слиток")
			and player.inv.count_of(IDs.I.COPPER_INGOT) == ingots2 + 1, "%d шагов · %s" % [guard, tip2.left(80)])
	await _move(Vector2(4, 4))
	ok("мышь сдвинули — рамки выбора клавишами нет, подсказка снова под курсором", panel.picked_recipe().is_empty())

	key_event(KEY_I)
	await wait(0.3)
	ok("панель закрыта", not UI.blocking())
	finish()


func _find(list: Array, out_id: int) -> Dictionary:
	for r in list:
		if int(r["out"]) == out_id:
			return r
	return {}


## Строка рецепта rec: список листается так, чтобы она была видна.
func _row_of(list: Array, rec: Dictionary) -> Rect2:
	var idx: int = list.find(rec)
	panel.scroll = mini(idx, panel._max_scroll())
	return panel._recipe_row_rect(idx - panel.scroll)


func _move(pos: Vector2) -> void:
	var mv: InputEventMouseMotion = InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	panel._gui_input(mv)
	await wait(0.08)


func _click(pos: Vector2) -> void:
	await _move(pos)
	for pressed in [true, false]:
		var ev: InputEventMouseButton = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		panel._gui_input(ev)
	await wait(0.1)


## Нажать и отпустить клавишу — настоящими событиями: их слышит UI._input, герою клавиша не залипает.
func _tap(code: int) -> void:
	for pressed in [true, false]:
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await wait(0.03)


func _joined(lines: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for l in lines:
		parts.append(String(l["t"]))
	return " | ".join(parts)
