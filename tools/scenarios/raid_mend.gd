extends ScenarioBase
## Помятое тенями названо по имени, и о нём напоминают, пока не починят (ADR-006 § 4). В записях
## ребёнка (декабрь 2026) девятнадцать налётов из двадцати кончились поломкой, а что сломано, игра не
## говорила: лагерный сундук простоял помятым двадцать три дня — и всё это время тени не приходили.
##  * предупреждение и итог называют постройку; цель унесли — помята соседка, метка на карте у неё;
##  * доска хозяйства зовёт разделом «После налёта», карточка «Сейчас» — раз в день, не больше трёх;
##    починили — молчат, новая вмятина считается заново;
##  * горелка, коллектор, пресс и грядка сами говорят, чем их чинить, — на ПК и на телефоне;
##  * над помятой висит облачко «камень и молоток» — вместо своей таблички, а клавиша «E» над ним;
##  * правая кнопка мыши с камнем в лапе чинит, а не крутит, по облачку — тоже; щелчки очередью лишнего
##    не делают;
##  * другу по сети имя приходит с итогом и остаётся, когда постройку уже убрали;
##  * запись прогона (PlaytestLog) помнит, что помято и чинил ли это игрок;
##  * строки влезают в плашку ПК у построек всех видов на шести языках.

const CARD: String = "Почини после налёта"
const SECTION: String = "ПОСЛЕ НАЛЁТА"
## Ширина текста в плашке ПК — как в hint_fit.
const PLATE_W: float = 584.0
const NO_STONE: String = "Чинят камнем или хламом, а в рюкзаке их нет. Накопай камня!"
const IN_PAW: String = "«%s» из рюкзака — в лапе. Нажми ещё раз"
## Дольше секунды Player.MEND_KEEP, с: щелчки снова значат своё.
const MEND_PAUSE: float = 1.1

var _hud: HUD = null
var _home: Vector2i = Vector2i.ZERO
var _chest: MachineBase = null


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_hud = UI.hud
	var touch: bool = UI.touch_on
	UI.touch_on = false
	RaidCommon.clear_yard()
	_home = Vector2i(World.beacon_cell.x + 12, stand_in_corridor(1) - 1)
	select_empty_slot()
	_chest = put_machine("Chest", _home, 0)
	ok("сундук у метки базы — единственная цель", _chest != null and Threat._raid_goals() == [_home], str(Threat._raid_goals()))
	_named()
	_moved()
	_board()
	_card()
	_plates()
	await _cloud()
	await _click()
	await _click_cloud()
	_friend()
	await _record()
	_fits()
	Threat._raid_clear()
	Game.raid_note = ""
	FarmGoal.reset()
	remove_machine(_home)
	UI.touch_on = touch
	clear_input()
	finish()


func _named() -> void:
	var warned: String = _raid()
	ok("предупреждение — к чему идёт тень", warned.ends_with(", цель — сундук"), "«%s»" % warned)
	ok("итог — что помято, метка на карте у него же", RaidCommon.plate().ends_with(". Почини: сундук")
			and _chest.raid_stopped and _hud.raid_cell == _home, "«%s», %s" % [RaidCommon.plate(), str(_hud.raid_cell)])


## Сундук унесли перед самым ударом — достаётся соседке.
func _moved() -> void:
	_chest.raid_restart()
	var spare: MachineBase = put_machine("Burner", _home + Vector2i(3, 0), 0)
	_raid(true)
	ok("цель унесли — помята горелка, о ней строка и метка", spare.raid_stopped and _hud.raid_cell == spare.cell
			and _hud.raid_line.ends_with(". Почини: горелка"), "«%s», %s" % [_hud.raid_line, str(_hud.raid_cell)])
	remove_machine(spare.cell)
	_chest = put_machine("Chest", _home, 0)


func _board() -> void:
	_raid()
	Threat._raid_clear()
	var board: Dictionary = FarmBoard.build(player)
	var first: Dictionary = board["sections"][0]
	var row: Dictionary = first["rows"][0]
	ok("доска: раздел «После налёта» — первым", first["title"] == SECTION and (first["rows"] as Array).size() == 1
			and row["name"] == "Сундук" and row["text"] == "помяли тени: почини камнем" and row["cell"] == _home, str(first))
	var calls: Array = board["calls"].filter(func(c: Dictionary) -> bool: return c["cell"] == _home)
	ok("и зовёт к нему стрелкой", calls.size() == 1 and String(calls[0]["key"]).ends_with(LightBud.WHY_DENT), str(calls))
	_chest.raid_restart()
	ok("починили — раздела нет", FarmBoard.build(player)["sections"][0]["title"] != SECTION and FarmBoard.dented(player).is_empty())


func _card() -> void:
	_chest.raid_stop()
	FarmGoal.reset()
	ok("пришёл в мир — минуту не торопит", FarmGoal.early(player).is_empty())
	ok("потом карточка зовёт чинить", _called(), str(FarmGoal.early(player)))
	_hud._compute_tracker()
	ok("на ней — что помято, чем чинят и дорога", _hud.card_text == CARD and _hud.tracker_title == "Налёт теней"
			and _hud.tracker_detail == "Сундук · Возьми в лапу камень или хлам" and _hud.card_icon == IDs.I.CHEST
			and World.world_to_cell(_hud.card_at) == _home, "%s · %s · %s · %s" % [_hud.card_text, _hud.tracker_title,
			_hud.tracker_detail, str(_hud.card_at)])
	# Помято двое: починил ближнюю — минута заново, и карточка ведёт к следующей.
	var spare: MachineBase = put_machine("Burner", _home + Vector2i(3, 0), 0)
	spare.raid_stop()
	Game.game_time += FarmGoal.EARLY_SEC + 1.0
	FarmGoal.early(player)
	Game.day_number += 1
	ok("назавтра зовёт к ближней к дому", _called() and _leads() == _home, str(_leads()))
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	_chest.raid_restart()
	ok("починил — ведёт к следующей", _leads() == spare.cell, str(_leads()))
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	ok("и минута на неё своя", _leads() == spare.cell, str(_leads()))
	Game.game_time += 10.0
	ok("не чинит — карточка о своём", FarmGoal.early(player).is_empty())
	ok("в тот же день больше не зовёт", not _called())
	var days: int = 0
	for _i in 5:
		Game.day_number += 1
		days += int(_called())
		Game.game_time += FarmGoal.EARLY_SEC + 1.0
		FarmGoal.early(player)
	ok("звала %d раза — и хватит" % FarmGoal.MEND_TIMES, days + 2 == FarmGoal.MEND_TIMES, str(days + 2))
	remove_machine(spare.cell)
	ok("починено всё — звать не с чем", not _called())
	Game.day_number += 1
	_chest.raid_stop()
	ok("новая вмятина — счёт заново", _called())
	_chest.raid_restart()
	ok("починили посреди зова — карточка гаснет сразу", FarmGoal.early(player).is_empty())


## Помятые, они стоят, а плашка раньше звала включить их или забрать.
func _plates() -> void:
	remove_machine(_home)
	var paw: int = player.inv.selected
	for kind: String in ["Burner", "Collector", "Press", "SporeBed"]:
		var m: MachineBase = put_machine(kind, _home, 0)
		m.raid_stop()
		stand_at_cell(_home + Vector2i.LEFT)
		aim(m.global_position)
		var line: String = _hud._hint_for(player.global_position)
		UI.touch_on = true
		var phone: String = _hud._hint_for(player.global_position)
		UI.touch_on = false
		player.inv.slots[paw] = ItemStack.new(IDs.I.STONE, 2)
		var armed: String = _hud._hint_for(player.global_position)
		player.inv.slots[paw] = ItemStack.new()
		m.raid_restart()
		var healthy: String = _hud._hint_for(player.global_position)
		ok("%s: помята — чем чинить, с камнем — «починить», цела — своё" % kind, line == HUD.HINT_DENTED
				and phone.ends_with(HUD.HINT_DENTED) and armed == HUD.HINT_REPAIR and not healthy.contains("Помято"),
				"«%s» · «%s» · «%s» · «%s»" % [line, phone, armed, healthy])
		remove_machine(_home)
	_chest = put_machine("Chest", _home, 0)


## Облачко видно издали, без слов и без карточки: его рисует сама постройка, пока её не починят.
func _cloud() -> void:
	_chest.raid_stop()
	await wait(MachineBase.PLATES_EVERY + 0.2)
	var hung: bool = _chest._plate_shown and _chest._plate_mends
	stand_at_cell(_home + Vector2i.LEFT)
	aim(_chest.global_position)
	_hud._hint_for(player.global_position)
	ok("помятый сундук — под облачком, клавиша «E» над ним", hung and _chest.plate_now() == MachineBase.MEND_PLATE
			and _hud._hint_lift == _chest.mend_lift() and _chest.mend_lift() >= 22.0,
			"%s, клавиша выше на %.0f" % [str(hung), _hud._hint_lift])
	_chest.raid_restart()
	await wait(MachineBase.PLATES_EVERY + 0.2)
	_hud._hint_for(player.global_position)
	ok("починили — облачка нет, клавиша на месте", not _chest._plate_shown and not _chest.plate_now().has_area()
			and _hud._hint_lift == 0.0, "клавиша выше на %.0f" % _hud._hint_lift)
	remove_machine(_home)
	var box: OrderBox = put_machine("OrderBox", _home, 0) as OrderBox
	box.want_id[0] = IDs.I.COAL
	box.want_n[0] = 30
	var count: Rect2 = box.plate_now()
	box.raid_stop()
	await wait(MachineBase.PLATES_EVERY + 0.2)
	ok("помятый ящик заказа — облачко вместо счёта", count.has_area() and box._plate_mends
			and box.plate_now() == MachineBase.MEND_PLATE, "%s → %s" % [str(count), str(box.plate_now())])
	box.raid_restart()
	await wait(MachineBase.PLATES_EVERY + 0.2)
	ok("починили — счёт снова на месте", box._plate_shown and not box._plate_mends and box.plate_now() == count, str(box.plate_now()))
	remove_machine(_home)
	var icon: MachineBase = MachineBase.create("Chest")
	icon.set_meta("icon", true)
	icon.raid_stopped = true
	ok("на значке в рюкзаке облачка нет", not icon.plate_now().has_area())
	icon.free()
	_chest = put_machine("Chest", _home, 0)


## Раньше сундук отвечал щелчку камнем «Занято», а горелка крутилась. Дети щёлкают очередью: починил —
## секунду щелчки туда же ни сундук не откроют, ни горелку не повернут.
func _click() -> void:
	var at: Vector2 = _chest.global_position
	stand_at_cell(_home + Vector2i.LEFT)
	_take(IDs.I.STONE, 20)
	_chest.raid_stop()
	await _rmb(at)
	ok("щелчок камнем по помятому сундуку — один камень, и он починен", not _chest.raid_stopped and _chest.hp == 40.0
			and _stones() == 19 and not UI.panel.visible, _state(_chest))
	await _rmb(at, 2.0)
	ok("держишь — чинит дальше, а целый сундук сам не открывается", _chest.hp == _chest.max_hp and _stones() == 16
			and not UI.panel.visible, _state(_chest))
	await wait(MEND_PAUSE)
	await _rmb(at)
	ok("потом щелчок открывает его, как всегда", UI.panel.visible and UI.panel.chest == _chest and _stones() == 16)
	UI.panel.close()
	await wait(0.3)
	remove_machine(_home)
	var burner: MachineBase = put_machine("Burner", _home, 0)
	burner.raid_stop()
	for _i in 11:
		await _rmb(at, 0.05, 0.1)
	ok("горелку щелчки очередью чинят до конца и не крутят", burner.hp == burner.max_hp and burner.dir == 0
			and _stones() == 12, _state(burner))
	await wait(MEND_PAUSE)
	await _rmb(at)
	ok("потом щелчок крутит её, как всегда", burner.dir != 0 and _stones() == 12, _state(burner))
	var turned: int = burner.dir
	burner.hp = 70.0
	await _rmb(at)
	ok("надкушенную чинят так же", burner.hp == 90.0 and burner.dir == turned and _stones() == 11, _state(burner))
	await wait(MEND_PAUSE)
	stand_at_cell(_home + Vector2i.LEFT * 4)
	await _rmb(at)
	ok("издали её крутят", burner.hp == 90.0 and burner.dir != turned and _stones() == 11, _state(burner))
	burner.raid_stop()
	turned = burner.dir
	await _rmb(at)
	ok("а помятую — нет: зовёт подойти", burner.raid_stopped and burner.dir == turned and _stones() == 11
			and note_has("Подойди ближе: горелка"), "%s, %s" % [_state(burner), str(note_texts())])
	remove_machine(_home)
	_chest = put_machine("Chest", _home, 0)
	_take(IDs.I.NONE, 0)
	clear_input()


## Облачко зовёт показать на него — значит, по нему и чинят, что бы ни было в лапе. Кроме блока: его
## ставят.
func _click_cloud() -> void:
	var above: Vector2i = _home + Vector2i.UP
	var at: Vector2 = _chest.global_position + MachineBase.MEND_PLATE.get_center()
	stand_at_cell(_home + Vector2i.LEFT)
	_take(IDs.I.STONE, 10)
	_chest.raid_stop()
	for _i in 11:
		await _rmb(at, 0.05, 0.1)
	ok("щелчки по облачку чинят до конца, камень на его место не встаёт", _chest.hp == _chest.max_hp and _stones() == 6
			and World.get_tile_v(above) == IDs.T.AIR and World.get_tile_v(above + Vector2i.UP) == IDs.T.AIR, _state(_chest))
	await wait(MEND_PAUSE)
	# Лапа пуста, камень в рюкзаке: котик берёт его сам.
	_take(IDs.I.NONE, 0)
	player.inv.slots[player.inv.hotbar_size] = ItemStack.new(IDs.I.STONE, 3)
	_chest.raid_stop()
	await _rmb(at)
	ok("пустой лапой по облачку — котик сам берёт камень и чинит", _chest.hp == 40.0 and _stones() == 2
			and player.inv.selected_stack().id == IDs.I.STONE, _state(_chest))
	await wait(MEND_PAUSE)
	_take(IDs.I.NONE, 0)
	_chest.raid_stop()
	UI.hud.clear_notes()
	await _rmb(at)
	ok("камней нет — говорит, чем чинить", _chest.raid_stopped and note_has(NO_STONE), str(note_texts()))
	_take(IDs.I.CLAY, 2)
	await _rmb(at)
	ok("блок в лапе ставят и туда, где облачко", _chest.raid_stopped and player.inv.count_of(IDs.I.CLAY) == 1, _state(_chest))
	World.set_tile(above.x, above.y, IDs.T.AIR)
	World.set_tile(above.x, above.y - 1, IDs.T.AIR)
	_take(IDs.I.NONE, 0)
	_chest.raid_restart()
	clear_input()


## Пакет GLOBAL несёт «сломана постройка» и клетку, а вид друг берёт у постройки — пока она на месте.
func _friend() -> void:
	_raid()
	var bits: int = Threat.raid_net_bits()
	Threat.raid_broken = ""
	Threat.raid_net_apply(bits)
	var heard: String = _hud.raid_line
	remove_machine(_home)
	Threat.raid_net_apply(bits)
	ok("друг по сети читает имя — и после того, как сундук убрали", heard.ends_with(". Почини: сундук")
			and _hud.raid_line == heard, "«%s» → «%s»" % [heard, _hud.raid_line])
	Threat._raid_clear()
	_chest = put_machine("Chest", _home, 0)


func _record() -> void:
	var log: PlaytestLog = playtest_log()
	scene.add_child(log)
	await wait(0.2)
	_raid()
	await wait(0.2)
	Threat._raid_clear()
	_chest.raid_restart()
	await wait(0.2)
	_raid()
	await wait(0.2)
	Threat._raid_clear()
	remove_machine(_home)
	await wait(0.2)
	var path: String = log.path
	log.queue_free()
	await wait(0.2)
	var text: String = FileAccess.get_file_as_string(path)
	DirAccess.remove_absolute(path)
	ok("запись: что помято, что починено и что убрано", text.count("— помято: Сундук") == 2
			and text.count("— починено после налёта: Сундук") == 1 and text.count("— помятое налётом убрано: Сундук") == 1,
			text.right(600))
	_chest = put_machine("Chest", _home, 0)


## Строки налёта — в одну строку плашки ПК, как бы ни звали постройку и откуда бы ни пришла тень.
func _fits() -> void:
	var previous: String = Tr.language()
	var target: Vector2i = Game.raid_target
	var cut: PackedStringArray = []
	var said: PackedStringArray = []
	var seen: int = 0
	Game.raid_target = Vector2i(-1, -1)
	for language in Tr.languages():
		Tr.set_language(language, false)
		var lines: PackedStringArray = [Tr.s(HUD.HINT_DENTED), Tr.s(HUD.MEND_WITH), Tr.s(Threat.RAID_GNAW_LINE)]
		for side: String in Threat.RAID_SIDES + [""]:
			Threat.raid_side = side
			for damage: String in ["section", ""]:
				Game.raid_damage = damage
				lines.append(Threat._raid_result_line(true))
				lines.append(Threat._raid_result_line(false))
				lines.append(_hud._raid_next_line())
			Game.raid_damage = "device"
			for kind: String in HintCatalog.KINDS:
				Threat.raid_broken = kind
				lines.append(Threat._raid_line(side, kind))
				lines.append(Threat._raid_result_line(false))
				lines.append(_hud._raid_next_line())
			Threat.raid_broken = ""
			lines.append(Threat._raid_line(side, ""))
			lines.append(Threat._raid_result_line(false))
		for told: String in [NO_STONE, _in_paw(IDs.I.STONE), _in_paw(IDs.I.SCRAP)]:
			var shown: String = Tr.shown(told)
			if not fits_feed(shown) or (language != Tr.SOURCE and has_cyrillic(shown)):
				said.append("%s: «%s»" % [language, shown])
		seen += lines.size()
		for line in lines:
			if language != Tr.SOURCE and has_cyrillic(line):
				cut.append("%s: русские буквы «%s»" % [language, line])
			elif _hud._fit_text(line, UI.FONT["body"], PLATE_W) != line:
				cut.append("%s: «%s» — %d px" % [language, line, int(_hud._tw(line, UI.FONT["body"]))])
	Tr.set_language(previous, false)
	Game.raid_target = target
	Game.raid_damage = ""
	Threat.raid_side = ""
	ok("строки налёта (%d) влезают в плашку ПК на всех языках" % seen, cut.is_empty() and seen > 5000,
			"%d: %s" % [cut.size(), " | ".join(cut.slice(0, 12))])
	ok("ответы щелчку влезают в ленту на всех языках", said.is_empty(), " | ".join(said))


## Правая кнопка мыши в точке at: зажата held секунд, потом пауза.
func _rmb(at: Vector2, held: float = 0.05, pause: float = 0.4) -> void:
	aim(at)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(held)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(pause)


## Рюкзак пуст, в лапе — только n штук id (IDs.I.NONE — ничего).
func _take(id: int, n: int) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.selected = 0
	if id != IDs.I.NONE:
		player.inv.slots[0] = ItemStack.new(id, n)
	player.inv.changed.emit()


func _in_paw(id: int) -> String:
	return Tr.pack(IN_PAW, [Tr.word(DB.item_name(id))])


func _stones() -> int:
	return player.inv.count_of(IDs.I.STONE)


func _state(m: MachineBase) -> String:
	return "прочность %.0f, помята %s, носик %d, камней %d, окно %s" % [m.hp, str(m.raid_stopped), m.dir, _stones(),
			str(UI.panel.visible)]


## Налёт без теней: предупреждение — и сразу удар. gone — сундук перед ударом унесли. Отдаёт строку
## предупреждения.
func _raid(gone: bool = false) -> String:
	Threat._raid_clear()
	Threat._raid_begin_warn()
	var warned: String = RaidCommon.plate()
	Game.raid_phase = 2
	if gone:
		remove_machine(_home)
	Threat.raid_apply_hit(Game.raid_target)
	return warned


## Минута на траве — и карточка зовёт чинить.
func _called() -> bool:
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	return String(FarmGoal.early(player).get("text", "")) == CARD


func _leads() -> Vector2i:
	return World.world_to_cell(FarmGoal.early(player).get("at", Vector2.INF))
