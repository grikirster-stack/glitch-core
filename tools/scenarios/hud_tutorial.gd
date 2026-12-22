extends ScenarioBase
## Обучение первых минут (#170): копай → крафт горелки → поставить → терминал.
## Питания нет: терминал читается всегда, шаг «питание» не наступает.


func run() -> void:
	var base: int = stand_in_corridor(14)    # герой на bx+15
	clear_input()
	var hud: HUD = UI.hud
	var bx: int = World.beacon_cell.x
	await _frames(hud, 3)
	# Шаг «копай» считает рецепт горелки из db.gd: камень и глина.
	var rec: Dictionary = DB.find_recipe_for(IDs.I.BURNER)
	ok("обучение считает рецепт горелки", int(rec["in"].get(IDs.I.STONE, 0)) == HUD.TUT_STONE
			and int(rec["in"].get(IDs.I.CLAY, 0)) == HUD.TUT_CLAY, str(rec.get("in", {})))
	# Стартовый набор может нести глину и камень: строка считает их, не ноль.
	player.inv.remove_id(IDs.I.CLAY, player.inv.count_of(IDs.I.CLAY))
	player.inv.remove_id(IDs.I.STONE, player.inv.count_of(IDs.I.STONE))
	player.inv.add(IDs.I.STONE, 1)
	# Стартовый набор мог уже дать «крафт» (шаг назад не идёт) — начинаем с «копай».
	hud.tutorial_step = HUD.Tut.DIG
	await _frames(hud, 3)
	await wait(0.3)
	ok("старт: шаг «копай» 1/4, камень 1/4, глина 0/2", hud.tutorial_step == HUD.Tut.DIG
			and hud.tutorial_text.begins_with("1/4 Копай")
			and hud.tutorial_text.contains("камень 1/%d" % HUD.TUT_STONE)
			and hud.tutorial_text.contains("глина 0/%d" % HUD.TUT_CLAY),
			"«%s»" % hud.tutorial_text)
	# Запись прогона пишет подсказку, только когда она на экране: на ПК в свободной игре её нет.
	ok("на ПК шаг обучения не на экране — в запись прогона не идёт", UI.touch_on or not hud.tutorial_seen())
	player.inv.add(IDs.I.CLAY, HUD.TUT_CLAY)
	await wait(0.4)
	ok("глина есть, камня мало — ещё «копай»", hud.tutorial_step == HUD.Tut.DIG, "«%s»" % hud.tutorial_text)
	player.inv.add(IDs.I.STONE, HUD.TUT_STONE - 1)
	await _step(hud, HUD.Tut.CRAFT)
	ok("камень 4/4 и глина 2/2 → шаг «крафт» 2/4", hud.tutorial_step == HUD.Tut.CRAFT
			and hud.tutorial_text.begins_with("2/4 Крафт"), "«%s»" % hud.tutorial_text)
	player.inv.remove_id(IDs.I.CLAY, HUD.TUT_CLAY)
	player.inv.remove_id(IDs.I.STONE, HUD.TUT_STONE)
	player.inv.add(IDs.I.BURNER, 1)
	await _step(hud, HUD.Tut.PLACE)
	ok("горелка в инвентаре → шаг «поставить»", hud.tutorial_step == HUD.Tut.PLACE
			and hud.tutorial_text.contains("Горелка"), "«%s»" % hud.tutorial_text)
	await _bagged(hud)
	player.inv.remove_id(IDs.I.BURNER, 1)
	await _frames(hud, 3)
	ok("горелка ушла из инвентаря — шаг назад не идёт", hud.tutorial_step == HUD.Tut.PLACE, str(hud.tutorial_step))

	var far_cell: Vector2i = Vector2i(bx + 17, base - 1)
	ok("горелка поставлена", MachineBase.place_machine("Burner", far_cell))
	var far = World.machines.get(far_cell)
	if far == null:
		finish()
		return
	await wait(0.4)
	# Курсор прошлого сценария остаётся в мире: пустая клетка рядом с горелкой
	# и лампа стартового набора дают «ПКМ — поставить» вместо забора.
	aim(far.global_position)
	await wait(0.4)
	ok("у горелки без топлива в руке — подсказка «забрать»",
			hud.hint_text == HUD.HINT_PICKUP_BURNER, "«%s»" % hud.hint_text)
	hold(KEY_2)
	await wait(0.4)
	release(KEY_2)
	# С топливом в лапе плашка говорит, что сделает E, а забор — хвостом: раньше она
	# оставалась «[X] — забрать горелку · [E] — рубильник», хотя E с углём топит.
	ok("уголь в руке — [E] топит горелку, забор [X] — хвостом",
			hud.hint_text == HUD.HINT_BURNER_FUEL_PICK, "«%s»" % hud.hint_text)
	hold(KEY_E)
	await wait(0.3)
	release(KEY_E)
	ok("E с углём затопил горелку", float(far.burn_left) > 0.0, "пламя %.1f" % float(far.burn_left))
	await _step(hud, HUD.Tut.TERMINAL)
	ok("горелка рядом → шаг «терминал» 4/4 (не 5/4)", hud.tutorial_step == HUD.Tut.TERMINAL
			and hud.tutorial_text.begins_with("4/4 Терминал"), "«%s»" % hud.tutorial_text)

	stand_in_corridor(4)
	await wait(0.4)
	ok("у терминала без ТЭЦ — «выполнить задание»", hud.hint_text == HUD.HINT_TERMINAL,
			"«%s»" % hud.hint_text)
	var r0: int = hud.stat_redraws
	hold(KEY_E)
	await wait_until(func() -> bool: return Game.tasks_done > 0, 5.0)
	release(KEY_E)
	ok("задание выполнено", Game.tasks_done > 0)
	await _step(hud, HUD.Tut.DONE)
	ok("цепочка пройдена — строка обучения пуста", hud.tutorial_step == HUD.Tut.DONE
			and hud.tutorial_text == "", "«%s»" % hud.tutorial_text)
	ok("HUD перерисован после смены шага", hud.stat_redraws > r0)
	finish()


## Хотбар занят (на телефоне в нём шесть ячеек, набор новичка занимает все) — готовая горелка
## ложится в рюкзак. Раньше шаг всё равно говорил «выбери в хотбаре», а строка «Скрафчено» —
## «в инвентаре»: ребёнок искал горелку внизу экрана.
func _bagged(hud: HUD) -> void:
	var inv: Inventory = player.inv
	var at: int = -1
	for i in inv.slots.size():
		if inv.slots[i].id == IDs.I.BURNER:
			at = i
	var bag: int = -1
	for i in range(inv.hotbar_size, mini(inv.open, inv.size)):
		if inv.slots[i].is_empty():
			bag = i
			break
	ok("горелка в хотбаре, в рюкзаке есть место", at >= 0 and at < inv.hotbar_size and bag >= 0
			and inv.in_hotbar(IDs.I.BURNER), "ячейка %d, свободная в рюкзаке %d" % [at, bag])
	if at < 0 or bag < 0:
		return
	var in_bar: String = hud.tutorial_text
	var made_bar: String = InvOps.craft_text(player, IDs.I.BURNER, 1)
	inv.slots[bag] = inv.slots[at]
	inv.slots[at] = ItemStack.new()
	inv.changed.emit()
	await wait(0.4)
	var in_bag: String = hud.tutorial_text
	var made_bag: String = InvOps.craft_text(player, IDs.I.BURNER, 1)
	ok("горелка в рюкзаке — шаг говорит, где она и что с ней сделать", not inv.in_hotbar(IDs.I.BURNER)
			and in_bag.begins_with("3/4 Горелка в рюкзаке") and in_bag.contains("хотбар") and in_bag != in_bar,
			"в хотбаре «%s», в рюкзаке «%s»" % [in_bar, in_bag])
	ok("строка «Скрафчено» говорит, куда легла вещь, и что постройку надо переложить в хотбар",
			made_bar.ends_with("— в хотбаре.") and made_bag.contains("— в рюкзаке. Переложи в хотбар")
			and InvOps.craft_text(player, IDs.I.CLAW_PICK, 1) == "Скрафчено: %s ×1 — в рюкзаке." % DB.item_name(IDs.I.CLAW_PICK),
			"«%s» / «%s»" % [made_bar, made_bag])
	UI.touch_on = true
	var phone: String = hud.tutorial_line(HUD.Tut.PLACE, 0, 0, true)
	UI.touch_on = false
	ok("на телефоне тот же шаг — про тап, и в строке есть действие", phone.contains("тапни") and phone.contains("хотбар")
			and hud._touch_has_action(phone), "«%s»" % phone)
	inv.slots[at] = inv.slots[bag]
	inv.slots[bag] = ItemStack.new()
	inv.changed.emit()
	await wait(0.4)
	ok("переложил в хотбар — шаг снова «поставь у базы»", hud.tutorial_text == in_bar, "«%s»" % hud.tutorial_text)


## Подождать n кадров HUD (а не секунд: первый кадр бывает длинным).
func _frames(hud: HUD, n: int) -> void:
	var f0: int = hud.stat_frames
	await wait_until(func() -> bool: return hud.stat_frames >= f0 + n, 5.0)


## Подождать, пока обучение не дойдёт до шага (пересчёт — раз в 0.25 с).
func _step(hud: HUD, step: int) -> void:
	await wait_until(func() -> bool: return hud.tutorial_step >= step, 2.0)
