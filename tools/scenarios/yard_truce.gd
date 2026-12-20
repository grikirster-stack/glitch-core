extends ScenarioBase
## Пушок: добровольная вывеска, одна сделка, ссора и два пути обратно к обмену.

## Языки игры: карточка обмена проверяется на каждом.
const LANGS: Array = ["ru", "en", "es", "pt", "id", "tr"]

var _journal: JournalPanel
var _neighbour: YardNeighbour


func run() -> void:
	Game.time_of_day = 0.2
	player.invuln = 1.0e9
	_journal = UI.journal
	_neighbour = World.yard_neighbour
	ok("у лагеря есть Пушок и Большое дерево", is_instance_valid(_neighbour) and World.yard_stands())
	if not is_instance_valid(_neighbour) or not World.yard_stands():
		finish()
		return
	var original_touch: bool = UI.touch_on
	var original_canvas: Vector2 = UI.force_canvas
	var original_scale: float = UI.ui_scale
	UI.force_canvas = Vector2(1600.0, 720.0)
	UI.touch_on = true
	UI.ui_scale = 1.5
	_journal.open()
	_journal.show_page(JournalPanel.PAGE_WORLD)
	ok("в обычной игре карточки и записи в мире нет", _journal.world_truce_card().is_empty()
			and not Game.save_state().has("yard_truce_trial"))
	Game.rivalry_pilot = true
	ok("проба не вклинивается в первое задание Пушка", _journal.world_truce_card().is_empty()
			and not Game.set_yard_truce_enabled(true))
	player.global_position = _neighbour.global_position
	player.vel = Vector2.ZERO
	Game.neighbour_talk(player)
	player.inv.add(IDs.I.APPLE, 1)
	Game.neighbour_talk(player)
	_refresh()
	ok("после знакомства доступна одна кнопка, ярмарка сама не включилась", Game.yard_truce_available()
			and _hit("open").has_area() and not Game.rivalry_active() and not Game.yard_truce.enrolled)
	_tap("open")
	ok("согласие на пробу не означает согласие на соперничество", Game.yard_truce.enrolled and not Game.rivalry_active())
	_check_layout()
	_check_language()
	_check_trade()
	_trade_slot_after_payment()
	_first_quarrel()
	_wait_and_make_peace()
	_promised_exchange()
	_cancel_promise()
	_repair_restores_trade()
	_modes()
	_journal.close()
	_journal.show_page(JournalPanel.PAGE_DIARY)
	UI.touch_on = original_touch
	UI.force_canvas = original_canvas
	UI.ui_scale = original_scale
	Game.rivalry_pilot = false
	Game.yard_truce = Game.YardTruce.new()
	finish()


func _refresh() -> void:
	_journal._lay_key = []
	_journal._layout()


func _hit(action: String) -> Rect2:
	_journal._layout()
	for button in _journal._truce_buttons:
		if button["action"] == action:
			return button["rect"]
	return Rect2()


func _repair_label() -> String:
	for button in _journal.world_truce_card().get("buttons", []):
		if button["action"] == "repair":
			return String(button["label"])
	return ""


func _tap(action: String, swipe: bool = false) -> bool:
	var target: Rect2 = _hit(action)
	if not target.has_area():
		return false
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.position = target.get_center()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	_journal._gui_input(event)
	if swipe:
		var drag: InputEventScreenDrag = InputEventScreenDrag.new()
		drag.position = event.position
		drag.relative = Vector2(0.0, 32.0)
		_journal._gui_input(drag)
	event.pressed = false
	_journal._gui_input(event)
	return true


## Карточка обмена в нынешнем состоянии на всех языках игры: строки и кнопки — в своих областях.
func _check_layout() -> void:
	var font: Font = ThemeDB.fallback_font
	var font_size: int = UI.FONT["small"]
	var details: Array[String] = []
	var original: String = Tr.language()
	for code in LANGS:
		Tr.set_language(code, false)
		for display in [[Vector2(1280.0, 720.0), false, 1.0], [Vector2(1600.0, 720.0), true, 1.5],
				[Vector2(960.0, 540.0), true, 2.5], [Vector2(720.0, 1600.0), true, 2.0]]:
			UI.force_canvas = display[0]
			UI.touch_on = display[1]
			UI.ui_scale = display[2]
			_refresh()
			var panel: Rect2 = _journal._pr
			var card: Rect2 = _journal._block("world_truce")
			var log_rect: Rect2 = _journal._block("log")
			if not panel.grow(0.1).encloses(card) or not panel.grow(0.1).encloses(log_rect) or log_rect.intersects(card) \
					or log_rect.size.y < JournalPanel.HEAD + _journal._line_h():
				details.append("%s %s: панель %s, карточка %s, хроника %s" % [code, display[0], panel, card, log_rect])
			var hitboxes: Array[Rect2] = []
			for button in _journal._truce_buttons:
				var rect: Rect2 = button["rect"]
				var width: float = font.get_string_size(String(button["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
				if not card.grow(0.1).encloses(rect) or width > rect.size.x - 12.0 \
						or hitboxes.any(func(other: Rect2) -> bool: return other.intersects(rect)):
					details.append("%s %s: %s, надпись %.1f px, кнопка %s" % [code, display[0], button["label"], width, rect])
				hitboxes.append(rect)
	Tr.set_language(original, false)
	ok("кнопки и хроника в своих областях на ПК и на телефоне в обоих положениях, %d языков" % LANGS.size(),
			details.is_empty(), " / ".join(details.slice(0, 6)))
	UI.force_canvas = Vector2(1600.0, 720.0)
	UI.touch_on = true
	UI.ui_scale = 1.5
	_refresh()


func _check_language() -> void:
	var old: String = Tr.language()
	Tr.set_language("en", false)
	var labels: Array = _journal.world_truce_card()["buttons"]
	var choices: Dictionary = {}
	for button in labels:
		choices[button["action"]] = button["label"]
	ok("на английском видны вывеска и отложенный обмен без русских заглушек",
			choices.get("warn") == "Flip the sign" and choices.get("reserve") == "Ask to set aside an apple")
	Tr.set_language(old, false)
	_refresh()


func _check_trade() -> void:
	var wheat_cost: int = Game.YardTruce.WHEAT_COST
	var apple_before: int = player.inv.count_of(IDs.I.APPLE)
	var wheat_before: int = player.inv.count_of(IDs.I.WHEAT)
	ok("без колосков обмен не списывает ничего", wheat_before < wheat_cost and not Game.yard_truce_action("trade"))
	player.inv.add(IDs.I.WHEAT, wheat_cost * 3)
	wheat_before = player.inv.count_of(IDs.I.WHEAT)
	var full: Inventory = Inventory.new(6, 6)
	full.slots[0] = ItemStack.new(IDs.I.WHEAT, wheat_cost * 2)
	for i in range(1, full.size):
		full.slots[i] = ItemStack.new(IDs.I.STONE, 1)
	ok("полный рюкзак: запас колосков и право сделки остаются", not Game.yard_truce.trade(full)
			and full.count_of(IDs.I.WHEAT) == wheat_cost * 2 and not Game.yard_truce.traded)
	_refresh()
	_tap("trade")
	ok("обычный обмен: два колоска за одно яблоко, следующий в ту же смену не проходит",
			player.inv.count_of(IDs.I.WHEAT) == wheat_before - wheat_cost
			and player.inv.count_of(IDs.I.APPLE) == apple_before + 1 and not Game.yard_truce_action("trade"))


func _trade_slot_after_payment() -> void:
	var cost: int = Game.YardTruce.WHEAT_COST
	var exchange := Game.YardTruce.new()
	exchange.enrolled = true
	var bag: Inventory = Inventory.new(8, 6)
	bag.set_open(6)
	for i in range(bag.open):
		bag.slots[i] = ItemStack.new(IDs.I.STONE, 1)
	bag.slots[6] = ItemStack.new(IDs.I.WHEAT, cost)
	ok("освободившаяся запертая ячейка не годится для яблока", not exchange.trade(bag)
			and not exchange.traded and bag.count_of(IDs.I.WHEAT) == cost)
	bag.slots[0] = ItemStack.new(IDs.I.WHEAT, cost, 1)
	ok("обычная запертая стопка уходит раньше открытой с памятью; не берём оплату впустую",
			not exchange.trade(bag) and bag.count_of(IDs.I.WHEAT) == 2 * cost)
	bag.slots[0] = ItemStack.new(IDs.I.WHEAT, cost)
	var promised: bool = exchange.reserve() and exchange.prank()
	ok("в полном рюкзаке обещанное яблоко занимает ячейку оплаченных колосков", promised
			and exchange.trade(bag) and not exchange.reserved and exchange.upset
			and bag.slots[0].id == IDs.I.APPLE and bag.slots[0].count == 1 and bag.count_of(IDs.I.WHEAT) == cost)


func _first_quarrel() -> void:
	Game.set_rivalry_enabled(true)
	Game.rivalry.best = 28
	Game.rivalry.badges = FarmRivalry.BADGE_FIRST_CATCH
	var rank: Dictionary = Game.rivalry.save_state()
	var terrain: PackedByteArray = World.tiles.duplicate()
	var cash: int = Profile.read_fish()
	var machine_count: int = World.machines.size()
	var objective: int = Game.objective_stage
	_journal._drag_acc = -12.0  # остаток предыдущего жеста не поглощает начало следующего
	_tap("warn", true)
	ok("свайп по вывеске не вызывает ссору и не открывает подтверждение", not _hit("confirm").has_area()
			and not Game.yard_truce.upset)
	_tap("warn")
	ok("первый тап только предупреждает, можно отказаться", _hit("confirm").has_area() and not Game.yard_truce.upset)
	_check_layout()
	_tap("cancel")
	ok("отказ не меняет отношения", not _hit("confirm").has_area() and not Game.yard_truce.upset)
	_tap("warn")
	var at: Vector2 = player.global_position
	player.global_position += Vector2(400.0, 0.0)
	_tap("confirm")
	ok("издалека подтвердить нельзя, старое подтверждение закрыто", not Game.yard_truce.upset
			and not _hit("confirm").has_area())
	player.global_position = at
	_refresh()
	if not _hit("confirm").has_area():
		_tap("warn")
	_tap("confirm")
	ok("Пушок реагирует и приостанавливает только обмен", Game.yard_truce.upset
			and Game.yard_truce.wait_left == Game.YardTruce.WAIT_DAWNS
			and _neighbour.say_text.contains("Пока не меняемся") and not Game.yard_truce_action("trade"))
	ok("после сделки карточка не обещает лишнее яблоко за бревно",
			"Ремонт не вернёт обмен: сегодня уже менялись." in _journal.world_truce_card()["lines"]
			and _repair_label() == "Починить за бревно")
	_check_layout()
	ok("обычные советы Пушка доступны даже во время ссоры", not Game.neighbour_talk(player).is_empty()
			and Game.neighbour_state == YardNeighbour.St.DONE)
	ok("порча не влияет на территорию, машины, кошелёк, цель или ярмарку", World.tiles == terrain
			and World.machines.size() == machine_count and Profile.read_fish() == cash
			and Game.objective_stage == objective and Game.rivalry.save_state() == rank)
	ok("повтор недоступен и не удлиняет срок", not Game.yard_truce_action("flip")
			and Game.yard_truce.wait_left == Game.YardTruce.WAIT_DAWNS)
	var logs: int = player.inv.count_of(IDs.I.LOG)
	if logs > 0:
		player.inv.remove_id(IDs.I.LOG, logs)
	ok("без бревна платить нечем, можно дождаться бесплатного разговора", not Game.yard_truce_action("settle"))
	player.inv.add(IDs.I.LOG, Game.YardTruce.REPAIR_LOGS + 1)
	_refresh()
	_tap("repair")
	ok("ремонт стоит одно бревно; примирение не возвращает право портить или торговать сегодня",
			not Game.yard_truce.upset and Game.yard_truce.rested and player.inv.count_of(IDs.I.LOG) == 1
			and not Game.yard_truce_action("flip") and not Game.yard_truce_action("trade")
			and Game.rivalry.save_state() == rank)


func _wait_and_make_peace() -> void:
	_new_day(false)
	_refresh()
	_tap("warn")
	_tap("confirm")
	ok("после следующей сыгранной смены возможна новая проба", Game.yard_truce.upset and not Game.yard_truce.traded)
	ok("если обмен не использован, кнопка показывает, что бревно вернёт его сейчас",
			_repair_label() == "Вернуть обмен за бревно")
	_check_layout()
	_tap("hide")
	ok("можно убрать вывеску с экрана, не сбросив отношения", not Game.yard_truce.enrolled
			and Game.yard_truce.upset and _hit("open").has_area())
	_tap("open")
	var state: Dictionary = Save.decode(Save.encode({"game": Game.save_state()}))
	Game.load_state(state["game"])
	ok("в сохранении остаются добровольный вход, причина ссоры и срок", Game.yard_truce.enrolled
			and Game.yard_truce.upset and Game.yard_truce.wait_left == Game.YardTruce.WAIT_DAWNS)
	Away.apply(Balance.DAY_LENGTH)
	_new_day(true)
	ok("перерыв вне игры и пропущенная ночь не приближают примирение", Game.yard_truce.wait_left == Game.YardTruce.WAIT_DAWNS)
	_new_day(false)
	ok("первый сыгранный рассвет уменьшает срок, повтор не продлевает", Game.yard_truce.wait_left == 1
			and not Game.yard_truce_action("flip") and Game.yard_truce.wait_left == 1)
	var home: Vector2 = player.global_position
	player.global_position = _neighbour.global_position + Vector2(float(YardNeighbour.NOTICE) + 64.0, 0.0)
	_refresh()
	var away_card: Dictionary = _journal.world_truce_card()
	ok("вдали от Пушка журнал помнит причину и срок, но не предлагает ремонт на месте",
			"Пушок ждёт примирения у Большого дерева." in away_card["lines"]
			and (away_card["lines"] as Array).any(func(line: String) -> bool: return line.ends_with(": 1."))
			and not _hit("repair").has_area() and not Game.yard_truce_action("settle"))
	_new_day(false)
	_refresh()
	ok("журнал вдали говорит, что уже можно мириться бесплатно, но не мирит сам", Game.yard_truce.upset
			and "У Большого дерева уже можно бесплатно помириться с Пушком." in _journal.world_truce_card()["lines"]
			and not _hit("peace").has_area())
	player.global_position = home
	player.vel = Vector2.ZERO
	_refresh()
	var wood: int = player.inv.count_of(IDs.I.LOG)
	_tap("peace")
	ok("после второго сыгранного рассвета примирение бесплатное и обмен снова работает",
			not Game.yard_truce.upset and player.inv.count_of(IDs.I.LOG) == wood and Game.yard_truce_action("trade"))


func _promised_exchange() -> void:
	_new_day(false)
	var wheat: int = player.inv.count_of(IDs.I.WHEAT)
	if wheat > 0:
		player.inv.remove_id(IDs.I.WHEAT, wheat)
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	var logs: int = player.inv.count_of(IDs.I.LOG)
	_refresh()
	_tap("reserve", true)
	ok("свайп не бронирует сделку", not Game.yard_truce.reserved)
	_tap("reserve")
	ok("можно договориться заранее: без колосков, залога или бесплатного яблока",
			Game.yard_truce.reserved and not Game.yard_truce_action("reserve")
			and player.inv.count_of(IDs.I.WHEAT) == 0 and player.inv.count_of(IDs.I.APPLE) == apples)
	_tap("warn")
	ok("предупреждение объясняет, что прежняя договорённость остаётся",
			(_journal.world_truce_card()["lines"] as Array).has(Tr.s("Пушок сдержит обещание: яблоко останется за тобой.")))
	_tap("confirm")
	ok("Пушок прямо говорит, что сдержит обещание, но новых сделок нет",
			Game.yard_truce.upset and Game.yard_truce.reserved and _neighbour.say_text.contains("Яблоко отложил")
			and not _hit("reserve").has_area() and not Game.yard_truce_action("reserve"))
	var pickup: String = "Яблоко отложено. Забери за %d колоска без ремонта." % Game.YardTruce.WHEAT_COST
	ok("для обещанного яблока сразу видно, что платить бревном не нужно",
			pickup in _journal.world_truce_card()["lines"] and _repair_label() == "Починить за бревно")
	_check_layout()
	var language: String = Tr.language()
	Tr.set_language("en", false)
	_check_layout()
	Tr.set_language(language, false)
	_refresh()
	_tap("hide")
	var state: Dictionary = Save.decode(Save.encode({"game": Game.save_state()}))
	Game.load_state(state["game"])
	ok("отложенная сделка не пропала после скрытия и загрузки", not Game.yard_truce.enrolled
			and Game.yard_truce.reserved and Game.yard_truce.upset)
	_refresh()
	_tap("open")
	_new_day(false)
	ok("рассвет не стирает обещание; без припасов обмен не проходит",
			Game.yard_truce.wait_left == 1 and Game.yard_truce.reserved and not Game.yard_truce_action("trade"))
	var cost: int = Game.YardTruce.WHEAT_COST
	var full: Inventory = Inventory.new(6, 6)
	full.slots[0] = ItemStack.new(IDs.I.WHEAT, cost * 2)
	for i in range(1, full.size):
		full.slots[i] = ItemStack.new(IDs.I.STONE, 1)
	ok("если яблоко некуда положить, колоски и обещание остаются", not Game.yard_truce.trade(full)
			and full.count_of(IDs.I.WHEAT) == cost * 2 and Game.yard_truce.reserved)
	player.inv.add(IDs.I.WHEAT, cost * 2)
	var rank: Dictionary = Game.rivalry.save_state()
	_refresh()
	_tap("trade")
	ok("обещанный обмен во время ссоры стоит обычные два колоска, не требует ремонта и не даёт очков",
			Game.yard_truce.upset and Game.yard_truce.wait_left == 1 and Game.yard_truce.traded
			and not Game.yard_truce.reserved and player.inv.count_of(IDs.I.WHEAT) == cost
			and player.inv.count_of(IDs.I.APPLE) == apples + 1 and player.inv.count_of(IDs.I.LOG) == logs
			and Game.rivalry.save_state() == rank and not Game.yard_truce_action("trade"))
	_new_day(false)
	ok("обещание не создаёт новой сделки на рассвете, пока не поговорили",
			Game.yard_truce.upset and not Game.yard_truce.reserved and not Game.yard_truce_action("trade"))


func _cancel_promise() -> void:
	_refresh()
	_tap("peace")
	_new_day(false)
	var wheat: int = player.inv.count_of(IDs.I.WHEAT)
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	_refresh()
	_tap("reserve")
	_tap("warn")
	_tap("confirm")
	_tap("cancel_trade")
	ok("от обещания можно отказаться без потерь; новую сделку во время ссоры нельзя открыть",
			Game.yard_truce.upset and not Game.yard_truce.traded and not Game.yard_truce.reserved
			and player.inv.count_of(IDs.I.WHEAT) == wheat and player.inv.count_of(IDs.I.APPLE) == apples
			and not Game.yard_truce_action("cancel_trade") and not Game.yard_truce_action("trade")
			and not Game.yard_truce_action("reserve"))
	var trial := Game.YardTruce.new()
	trial.load_state({"enrolled": true, "traded": true, "reserved": true})
	ok("сохранение с выполненной сделкой не возвращает обещание", trial.traded and not trial.reserved)


func _repair_restores_trade() -> void:
	# После отмены обещания обмен не был использован и ещё можно починить вывеску.
	var cost: int = Game.YardTruce.WHEAT_COST
	player.inv.add(IDs.I.WHEAT, cost)
	player.inv.add(IDs.I.LOG, Game.YardTruce.REPAIR_LOGS)
	var logs: int = player.inv.count_of(IDs.I.LOG)
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	_refresh()
	_tap("repair")
	ok("платный ремонт сразу открывает только неиспользованный обмен",
			not Game.yard_truce.upset and _hit("trade").has_area() and not _hit("warn").has_area()
			and player.inv.count_of(IDs.I.LOG) == logs - Game.YardTruce.REPAIR_LOGS)
	_tap("trade")
	ok("яблоко получено за обычную плату один раз", Game.yard_truce.traded
			and player.inv.count_of(IDs.I.APPLE) == apples + 1 and not Game.yard_truce_action("trade"))


func _modes() -> void:
	var role: int = Net.role
	Net.role = Net.Role.HOST
	ok("в сети никто не видит карточку и состояние не уходит в снимок", _journal.world_truce_card().is_empty()
			and not Game.save_state().has("yard_truce_trial") and not Game.yard_truce_action("flip"))
	Net.role = role
	Game.creative = true
	ok("в мастерской нет встревания в стройку", _journal.world_truce_card().is_empty()
			and not Game.yard_truce_action("flip"))
	Game.creative = false


func _new_day(skipped: bool) -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, skipped)
