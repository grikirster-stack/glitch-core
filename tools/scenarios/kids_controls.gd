extends ScenarioBase
## Управление «как в Minecraft и Roblox» (docs/kids-controls.md). Владелец, декабрь 2026:
## «аудитория — дети, которые рубятся в Майнкрафт и Роблокс: наше управление и механики должны
## быть для них понятными и простыми».
##  * справка «Управление» называет каждую клавишу, которую слушает игра; она есть в паузе —
##    на компьютере клавиши, на телефоне кнопки и жесты; на карточке начала игры — колесо мыши;
##  * ПКМ по сундуку открывает его — пустой лапой и с блоком в лапе (раньше «Занято»); по
##    лежанке, рычагу и двери — их действие E; далёкий сундук говорит «подойди ближе», блок в
##    него не встаёт; зеркало ПКМ по-прежнему поворачивает, пустая клетка — блок ставится;
##  * ПКМ, зажатая на терминале, читает его, как зажатая E; отпустил — чтение остановилось;
##  * E закрывает рюкзак и сундук — и тем же нажатием не открывает сундук снова; E там, где
##    трогать нечего, говорит, где рюкзак, — один раз, а не каждое нажатие;
##  * клик по ячейке хотбара берёт вещь в лапу;
##  * вещь в лапе со своим действием важнее: звёздочку ниндзя ПКМ бросает и над сундуком;
##  * дверь домика Мурграда: ПКМ и тап у двери — войти, издалека — «подойди к двери»;
##  * телефон: тап по сундуку открывает его в режиме «копать» и с блоком в режиме «строить»;
##    зеркало в «строить» тап поворачивает; тап по значку «E» над сундуком — то же, что кнопка
##    E; палец на терминале читает его; подпись кнопки E — «действие», у терминала — «держи».

## Клетки коридора у базы (от ядра вправо): герой, вещь рядом с ним (до неё E дотягивается),
## свободная клетка и вещь вдали (ПКМ достаёт, E — нет). Всё правее терминала лагеря: на его
## месте (ядро + 6) цель E — терминал, даже когда коридор сценария его стёр.
const HERO: int = 10
const NEAR: int = 12
const FREE: int = 14
const FAR: int = 15

var _bx: int = 0
var _row: int = 0
var _hud: HUD = null


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	var base: int = stand_in_corridor(3)
	_row = base - 1
	_bx = World.beacon_cell.x
	_hud = UI.hud
	await wait(0.3)
	_help()
	await _rmb_chest()
	await _rmb_others()
	await _hand_first()
	await _rmb_terminal()
	await _e_closes()
	await _void_e()
	await _drop()
	await _night_sleep()
	await _hotbar_click()
	await _house_door()
	await _pause_page()
	await _phone()
	_cleanup()
	finish()


func _cell(dx: int) -> Vector2i:
	return Vector2i(_bx + dx, _row)


func _at(dx: int) -> Vector2:
	return World.cell_to_world(_cell(dx))


## Встать в коридоре над клеткой bx + dx.
func _stand(dx: int) -> void:
	player.global_position = Vector2(float((_bx + dx) * World.TILE) + 8.0, float((_row + 1) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.25)


## Короткий щелчок правой кнопкой мыши в мировой точке at.
func _rmb(at: Vector2) -> void:
	aim(at)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)


func _last_note() -> String:
	return String(_hud.notes.back().get("text", "")) if not _hud.notes.is_empty() else ""


# ------------------------------------------------------------------ СПРАВКА

func _help() -> void:
	var desk: String = ""
	for row in ControlsHelp.DESK:
		desk += "%s | %s\n" % [String(row[0]), String(row[1])]
	var missing: Array = []
	for key in ["A", "D", "Пробел", "W", "Shift", "S", "Левая кнопка мыши", "Правая кнопка мыши", "E", "X", "1",
			"колесо", "Tab", "I", "J", "N", "K", "P", "Q", "F", "Ctrl", "T", "Enter", "G", "F5", "F9", "Esc"]:
		if not desk.contains(String(key)):
			missing.append(key)
	ok("справка «Управление» называет каждую клавишу, которую слушает игра", missing.is_empty(), str(missing))
	var touch: String = ""
	for row in ControlsHelp.TOUCH:
		touch += "%s | %s\n" % [String(row[0]), String(row[1])]
	var lost: Array = []
	for word in ["Джойстик", "прыжок", "бег", "Палец на земле", "Тап по сундуку", "Кнопка E", "копать", "строить",
			"забрать", "Два пальца", "рюкзак", "журнал", "импульс", "меню"]:
		if not touch.contains(String(word)):
			lost.append(word)
	ok("справка телефона называет джойстик, каждую кнопку и жесты", lost.is_empty(), str(lost))
	ok("справка не зовёт прятаться в вентиляцию: укрытие снято (#705)",
			not desk.contains("вентиляц") and not touch.contains("укрыти"))
	var slang: Array = []
	for row in ControlsHelp.DESK + ControlsHelp.TOUCH:
		for part in row:
			if String(part).contains("ЛКМ") or String(part).contains("ПКМ"):
				slang.append(part)
	ok("в справке нет слов «ЛКМ» и «ПКМ» — ребёнок говорит «левая кнопка мыши»", slang.is_empty(), str(slang))
	var caps: String = str(HUD.CONTROLS_CAPS)
	ok("карточка начала игры: колесо мыши — другая вещь, рюкзак — Tab", caps.contains("@W") and caps.contains("TAB")
			and HUD.CONTROLS_CAPS.size() == 2 and (HUD.CONTROLS_CAPS[1] as Array).size() == 4, caps)


# ------------------------------------------------------------------ ПКМ = E

func _rmb_chest() -> void:
	var chest: Chest = put_machine("Chest", _cell(NEAR), 0) as Chest
	if chest == null:
		return
	chest.receive_item(IDs.I.COAL, 3)
	await _stand(HERO)
	player.inv.selected = empty_slot()
	var n0: int = player.use_clicks
	aim(_at(NEAR))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var opened: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("ПКМ по сундуку пустой лапой открывает его", opened and player.use_clicks == n0 + 1,
			"окно %s, нажатий %d" % [str(UI.panel.visible), player.use_clicks - n0])
	UI.panel.close()
	await wait(0.25)
	ok("окно закрыли, а ПКМ уже отпущена — сундук сам не открылся снова", not UI.panel.visible)
	# С блоком в лапе: раньше — «Занято», теперь сундук открывается, камень цел.
	player.inv.add(IDs.I.STONE, 6)
	player.inv.selected = slot_of(IDs.I.STONE)
	var stones: int = player.inv.count_of(IDs.I.STONE)
	var notes0: int = _hud.notes.size()
	aim(_at(NEAR))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var with_block: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var busy: bool = false
	for i in range(notes0, _hud.notes.size()):
		if String(_hud.notes[i].get("text", "")) == Player.DENY_BUSY:
			busy = true
	ok("ПКМ по сундуку с камнем в лапе тоже открывает его: не «Занято», камень цел", with_block and not busy
			and player.inv.count_of(IDs.I.STONE) == stones, "камней %d → %d" % [stones, player.inv.count_of(IDs.I.STONE)])
	UI.panel.close()
	await wait(0.2)
	# Далёкий сундук: до него пять клеток — «подойди ближе», камень в его клетку не встаёт.
	var far: Chest = put_machine("Chest", _cell(FAR), 0) as Chest
	await _stand(HERO)
	await _rmb(_at(FAR))
	ok("ПКМ по далёкому сундуку: «подойди ближе», окно не открылось, камень цел", far != null and not UI.panel.visible
			and _last_note().begins_with("Подойди ближе") and player.inv.count_of(IDs.I.STONE) == stones, _last_note())
	remove_machine(_cell(FAR))
	# Пустая клетка рядом — камень по-прежнему ставится.
	await _rmb(_at(FREE))
	ok("ПКМ по пустой клетке ставит блок, как раньше", World.get_tile_v(_cell(FREE)) == IDs.T.STONE
			and player.inv.count_of(IDs.I.STONE) == stones - 1, "камней %d" % player.inv.count_of(IDs.I.STONE))
	World.set_tile(_bx + FREE, _row, IDs.T.AIR)
	remove_machine(_cell(NEAR))


func _rmb_others() -> void:
	# Зеркало поворотное: ПКМ его поворачивает, а не «использует».
	var mirror: MachineBase = put_machine("Mirror", _cell(NEAR), 0)
	await _stand(HERO)
	player.inv.selected = empty_slot()
	var uses0: int = player.use_clicks
	var dir0: int = int(mirror.dir)
	await _rmb(_at(NEAR))
	ok("ПКМ по зеркалу поворачивает его, как раньше", int(mirror.dir) != dir0 and player.use_clicks == uses0,
			"поворот %d → %d" % [dir0, int(mirror.dir)])
	remove_machine(_cell(NEAR))
	# Рычаг не поворотный: ПКМ переключает его — одно нажатие, одно переключение.
	var lever: Lever = put_machine("Lever", _cell(NEAR), 0) as Lever
	await _stand(HERO)
	var was_on: bool = lever.on
	aim(_at(NEAR))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(1.4)   # держим дольше разбора: палец на рычаге — не разбор
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("ПКМ по рычагу переключает его один раз; держать ПКМ — не разбор", lever.on != was_on
			and World.machines.get(_cell(NEAR)) == lever, "включён %s → %s" % [str(was_on), str(lever.on)])
	remove_machine(_cell(NEAR))
	# Лежанка: ПКМ — «поспать» (котик бодрый — отвечает, что спать не хочется).
	put_machine("CatBed", _cell(HERO + 1), 0)
	await _stand(HERO)
	player.fatigue = 0.0
	player.hp = player.max_hp()
	await _rmb(_at(HERO + 1))
	ok("ПКМ по лежанке — лечь спать (бодрый котик отвечает, что не хочется)", _last_note().contains("бодрый"), _last_note())
	remove_machine(_cell(HERO + 1))
	# Дверь рядом с сундуком: ПКМ по двери открывает дверь, а не сундук по соседству.
	put_machine("Chest", _cell(HERO - 1), 0)
	World.set_tile(_bx + NEAR, _row, IDs.T.DOOR)
	await _stand(HERO)
	await _rmb(_at(NEAR))
	ok("ПКМ по двери открывает дверь, хотя сундук ближе", World.get_tile_v(_cell(NEAR)) == IDs.T.DOOR_OPEN
			and not UI.panel.visible, "тайл %d, окно %s" % [World.get_tile_v(_cell(NEAR)), str(UI.panel.visible)])
	# То же клавишей E с курсором на двери: «объект под курсором» — дверь.
	aim(_at(NEAR))
	await wait(0.1)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("E с курсором на двери закрывает её, а не открывает сундук рядом", World.get_tile_v(_cell(NEAR)) == IDs.T.DOOR
			and not UI.panel.visible, "тайл %d" % World.get_tile_v(_cell(NEAR)))
	World.set_tile(_bx + NEAR, _row, IDs.T.AIR)
	remove_machine(_cell(HERO - 1))
	if UI.panel.visible:
		UI.panel.close()
	clear_input()
	await wait(0.1)


## Вещь в лапе со своим действием ПКМ важнее «использовать»: звёздочку ниндзя бросают, даже
## когда курсор на сундуке (ниндзя у сундука — частый случай: бросок не должен открывать окно).
func _hand_first() -> void:
	var chest: Chest = put_machine("Chest", _cell(NEAR), 0) as Chest
	await _stand(HERO)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.NINJA_STAR, 2)
	player.inv.selected = slot
	player.inv.changed.emit()
	var thrown0: int = player.stars_thrown
	var uses0: int = player.use_clicks
	await _rmb(_at(NEAR))
	ok("со звёздочкой в лапе ПКМ по сундуку бросает её, а не открывает сундук", chest != null
			and player.stars_thrown == thrown0 + 1 and player.use_clicks == uses0 and not UI.panel.visible,
			"брошено %d, «использовано» %d" % [player.stars_thrown - thrown0, player.use_clicks - uses0])
	player.inv.slots[slot] = ItemStack.new()
	player.inv.changed.emit()
	# Брошенная звёздочка летит дальше и втыкается: убираем её, чтобы котик не подобрал.
	await wait(0.3)
	for s in get_tree().get_nodes_in_group("shuriken"):
		s.queue_free()
	for e in ItemEntity._pins:
		if is_instance_valid(e) and not e.is_queued_for_deletion():
			e.queue_free()
	remove_machine(_cell(NEAR))
	if UI.panel.visible:
		UI.panel.close()
	clear_input()
	await wait(0.2)


## Настоящий терминал лагеря (клетка с тайлом TERMINAL), ближайший к ядру; (−1, −1) — нет.
func _terminal() -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	for t in World.terminals:
		if World.get_tile_v(t) != IDs.T.TERMINAL:
			continue
		if best.x < 0 or absi(t.x - _bx) < absi(best.x - _bx):
			best = t
	return best


func _stand_by(cell: Vector2i) -> void:
	player.global_position = Vector2(float((cell.x + 1) * World.TILE) + 8.0, float((cell.y + 1) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.3)


func _rmb_terminal() -> void:
	var t: Vector2i = _terminal()
	ok("у лагеря есть терминал", t.x >= 0, str(t))
	if t.x < 0:
		return
	await _stand_by(t)
	player.inv.selected = empty_slot()
	aim(World.cell_to_world(t))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var reading: bool = await wait_until(func() -> bool: return player.task_progress > 0.25, 1.5)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("ПКМ, зажатая на терминале, читает его, как зажатая E; отпустил — чтение остановилось", reading
			and player.task_progress <= 0.001, "прогресс после отпускания %.2f" % player.task_progress)
	clear_input()
	await _stand(HERO)


# ------------------------------------------------------------------ E И РЮКЗАК

func _key_down(code: int) -> void:
	key_event(code)


func _key_up(code: int) -> void:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.pressed = false
	Input.parse_input_event(ev)


func _e_closes() -> void:
	clear_input()
	await _stand(HERO)
	await wait(0.2)
	# Рюкзак: Tab открывает, E закрывает.
	_key_down(KEY_TAB)
	await get_tree().process_frame
	_key_up(KEY_TAB)
	await wait(0.15)
	var opened: bool = UI.panel.visible
	_key_down(KEY_E)
	await wait(0.3)
	var closed: bool = not UI.panel.visible
	_key_up(KEY_E)
	await wait(0.15)
	ok("Tab открывает рюкзак, E закрывает его", opened and closed, "открыт %s, закрыт %s" % [str(opened), str(closed)])
	# Сундук: E открывает, вторая E закрывает — и, пока клавиша ещё зажата, не открывает снова.
	var chest: Chest = put_machine("Chest", _cell(NEAR), 0) as Chest
	chest.receive_item(IDs.I.COAL, 2)
	# Курсор — на сундуке: без этого он там, где его оставил прошлый сценарий (после касаний —
	# где был последний палец), и E доставалась бы тому, что под ним.
	aim(_at(NEAR))
	await wait(0.2)
	_key_down(KEY_E)
	var chest_open: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.0)
	_key_up(KEY_E)
	await wait(0.15)
	_key_down(KEY_E)
	await wait(0.5)
	var stays_closed: bool = not UI.panel.visible
	_key_up(KEY_E)
	await wait(0.2)
	ok("E открывает сундук, вторая E закрывает его — и зажатой не открывает снова", chest_open and stays_closed
			and not UI.panel.visible, "открылся %s, закрыт %s" % [str(chest_open), str(stays_closed)])
	# После отпускания E работает как обычно.
	_key_down(KEY_E)
	var again: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.0)
	_key_up(KEY_E)
	ok("отпустил и нажал E ещё раз — сундук открылся", again)
	UI.panel.close()
	await wait(0.2)
	remove_machine(_cell(NEAR))


func _void_e() -> void:
	clear_input()
	await _stand(HERO)
	aim(_at(FREE))
	await wait(0.2)
	ok("рядом нечего трогать: цели E нет", player.interact_target().is_empty(), str(player.interact_target().get("kind", "")))
	var opens0: int = player.void_e_opens
	_key_down(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == null, 1.0)
	await wait(0.3)   # клавиша ещё зажата: рюкзак не мигает и не закрывается сам
	var stays: bool = UI.panel.visible
	_key_up(KEY_E)
	await wait(0.15)
	ok("E там, где трогать нечего, открывает рюкзак, как в Minecraft", opened and stays
			and player.void_e_opens == opens0 + 1, "открыт %s, держится %s, раз %d" % [str(opened), str(stays),
			player.void_e_opens - opens0])
	_key_down(KEY_E)
	await wait(0.3)
	var closed: bool = not UI.panel.visible
	_key_up(KEY_E)
	await wait(0.15)
	ok("вторая E закрывает рюкзак и тем же нажатием не открывает снова", closed and not UI.panel.visible
			and player.void_e_opens == opens0 + 1, "закрыт %s, раз %d" % [str(closed), player.void_e_opens - opens0])
	# Правая кнопка по пустой клетке — не клавиша E: рюкзак она не открывает.
	player.inv.selected = empty_slot()
	await _rmb(_at(FREE))
	ok("правая кнопка по пустому месту рюкзак не открывает", not UI.panel.visible and player.void_e_opens == opens0 + 1)
	if UI.panel.visible:
		UI.panel.close()
	clear_input()


# ------------------------------------------------------------------ БРОСИТЬ ВЕЩЬ

## Лежащий в мире предмет id (ближайший к точке at); null — нет такого.
func _item_on_ground(id: int, at: Vector2) -> ItemEntity:
	var best: ItemEntity = null
	for n in _all_items():
		if int(n.item_id) != id or n.is_queued_for_deletion():
			continue
		if best == null or n.global_position.distance_to(at) < best.global_position.distance_to(at):
			best = n
	return best


func _all_items() -> Array:
	var out: Array = []
	_collect_items(get_tree().root, out)
	return out


func _collect_items(node: Node, out: Array) -> void:
	if node is ItemEntity:
		out.append(node)
		return
	for c in node.get_children():
		_collect_items(c, out)


## Вещь из рюкзака бросают другу или просто на землю: клик мимо окна со стопкой в руке,
## клавиша Q над ячейкой. Брошенное летит вперёд дальше радиуса притяжения и само в лапы не
## возвращается; бросивший подберёт его, когда отойдёт и вернётся.
func _drop() -> void:
	clear_input()
	await _stand(3)
	player.facing = 1
	for e in _all_items():
		e.queue_free()
	await wait(0.1)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.COAL, 5)
	player.inv.changed.emit()
	var had: int = player.inv.count_of(IDs.I.COAL)
	UI.toggle_inventory()
	await wait(0.2)
	var panel: InventoryPanel = UI.panel
	panel._click_inv(slot, false)
	ok("стопка угля в руке окна", panel.visible and panel.held.id == IDs.I.COAL and panel.held.count == 5,
			"в руке %d" % panel.held.count)
	var outside: Vector2 = Vector2(6.0, 6.0)
	ok("точка мимо окна есть (на компьютере окно не во весь экран)", not panel._pr.has_point(outside), str(panel._pr))
	panel._click(outside, true)
	await wait(0.1)
	ok("правый клик мимо окна бросает одну штуку", panel.held.count == 4 and _item_on_ground(IDs.I.COAL, player.global_position) != null,
			"в руке %d" % panel.held.count)
	panel._click(outside, false)
	await wait(0.1)
	ok("клик мимо окна бросает всю стопку из руки", panel.held.is_empty() and player.inv.count_of(IDs.I.COAL) == had - 5,
			"угля %d → %d" % [had, player.inv.count_of(IDs.I.COAL)])
	# Клавиша Q над ячейкой — одна штука, как в Minecraft.
	player.inv.slots[slot] = ItemStack.new(IDs.I.STONE, 3)
	player.inv.changed.emit()
	panel.mouse_pos = panel._inv_slot_rect(slot).get_center()
	_key_down(KEY_Q)
	await wait(0.15)
	_key_up(KEY_Q)
	ok("Q над ячейкой бросает одну штуку", player.inv.slots[slot].count == 2 and panel.visible,
			"в ячейке %d" % player.inv.slots[slot].count)
	player.inv.slots[slot] = ItemStack.new()
	player.inv.changed.emit()
	panel.close()
	# Уголь улетел вперёд дальше притяжения и лежит, пока к нему не подойдут.
	await wait(1.2)
	var coal: ItemEntity = _item_on_ground(IDs.I.COAL, player.global_position)
	var away: float = coal.global_position.x - player.global_position.x if coal != null else 0.0
	ok("брошенное улетело вперёд дальше радиуса притяжения", coal != null and away > ItemEntity.MAGNET_DIST,
			"на %.0f px, притяжение %.0f px" % [away, ItemEntity.MAGNET_DIST])
	await wait(Balance.DROP_PICKUP_DELAY + 0.8)
	ok("и само в лапы не вернулось", player.inv.count_of(IDs.I.COAL) == had - 5 and _item_on_ground(IDs.I.COAL, player.global_position) != null,
			"угля в рюкзаке %d" % player.inv.count_of(IDs.I.COAL))
	# Подошёл, не отходя, — брошенное ждёт: бросившему оно в лапы не идёт, пока он не отошёл
	# от него дальше Balance.DROP_LEAVE_CELLS клеток (#948: выброшенное не возвращается).
	var floor_y: float = player.global_position.y
	var beside: Vector2 = Vector2(coal.global_position.x - 24.0, floor_y) if coal != null and is_instance_valid(coal) \
			else player.global_position
	player.global_position = beside
	player.vel = Vector2.ZERO
	await wait(1.0)
	ok("подошёл к брошенному сразу — оно ждёт, пока бросивший отойдёт", player.inv.count_of(IDs.I.COAL) == had - 5,
			"угля в рюкзаке %d" % player.inv.count_of(IDs.I.COAL))
	# Отошёл дальше десяти клеток и вернулся — подобрал: брошенное не пропадает.
	player.global_position = beside + Vector2(0.0, -float((Balance.DROP_LEAVE_CELLS + 3) * World.TILE))
	player.vel = Vector2.ZERO
	await wait(0.1)
	player.global_position = beside
	player.vel = Vector2.ZERO
	var back: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.COAL) == had, 3.0)
	ok("отошёл и вернулся — подобрал", back, "угля %d из %d" % [player.inv.count_of(IDs.I.COAL), had])
	player.inv.remove_id(IDs.I.COAL, player.inv.count_of(IDs.I.COAL))
	for e in _all_items():
		e.queue_free()
	clear_input()
	await _stand(HERO)


# ------------------------------------------------------------------ СОН И НОЧЬ

## Лежанка ночь не пропускает (в Minecraft — пропускает): тому, кто впервые лёг в сумерках,
## говорят об этом один раз.
func _night_sleep() -> void:
	clear_input()
	var day0: float = Game.time_of_day
	put_machine("CatBed", _cell(HERO + 1), 0)
	await _stand(HERO)
	player.inv.selected = empty_slot()
	Game.time_of_day = Balance.DUSK_START + 0.01
	# Усталость в сценариях выключена — на лежанку ложится и раненый котик (она лечит).
	player.hp = player.max_hp() - 40.0
	_hud.notes = []
	await _rmb(_at(HERO + 1))
	var slept: bool = await wait_until(func() -> bool: return player.sleeping, 1.0)
	ok("в сумерках котик лёг на лежанку — ему сказали, что ночь сон не пропускает", slept
			and note_has("Ночь не проспать"), _last_note())
	player.wake_up(false)
	await wait(0.2)
	_hud.notes = []
	player.hp = player.max_hp() - 40.0
	await _rmb(_at(HERO + 1))
	await wait_until(func() -> bool: return player.sleeping, 1.0)
	ok("второй раз про ночь не повторяют", player.sleeping and not note_has("Ночь не проспать"), _last_note())
	player.wake_up(false)
	player.hp = player.max_hp()
	Game.time_of_day = day0
	remove_machine(_cell(HERO + 1))
	clear_input()
	await wait(0.2)


func _hotbar_click() -> void:
	clear_input()
	player.inv.selected = 0
	var at: Vector2 = _hud.hotbar_slot_rect(3).get_center()
	ok("ячейка хотбара под курсором находится", UI.hotbar_slot_at(at) == 3, str(at))
	for pressed in [true, false]:
		var e: InputEventMouseButton = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = get_viewport().get_final_transform() * at
		Input.parse_input_event(e)
	await wait(0.15)
	ok("клик по ячейке хотбара берёт вещь в лапу", player.inv.selected == 3, "ячейка %d" % player.inv.selected)
	player.inv.selected = 0
	# Курсор остался на хотбаре — клавиши всё равно слышны. Раньше курсор на плашке HUD
	# глушил Q, X, E и V, а E после сундука «залипала» до тех пор, пока мышь не уйдёт.
	var chest: Chest = put_machine("Chest", _cell(NEAR), 0) as Chest
	await _stand(HERO)
	player.inv.selected = empty_slot()
	hold(KEY_E)
	var first: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.0)
	release(KEY_E)
	UI.panel.close()
	player.test_input["screen_mouse"] = at
	await wait(0.3)
	ok("курсор на хотбаре: игра видит, что он на плашке", first and player._pointer_on_hud(), str(at))
	hold(KEY_E)
	var again: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.0)
	release(KEY_E)
	ok("курсор на хотбаре: E снова открывает сундук рядом", again)
	UI.panel.close()
	await wait(0.2)
	player.emp_cd = 0.0
	hold(KEY_Q)
	await wait(0.15)
	release(KEY_Q)
	ok("курсор на хотбаре: Q — импульс срабатывает", player.emp_cd > 0.0, "перезарядка %.1f с" % player.emp_cd)
	player.emp_cd = 0.0
	player.test_input.erase("screen_mouse")
	remove_machine(_cell(NEAR))
	clear_input()


# ------------------------------------------------------------------ ДВЕРЬ ДОМИКА

## Домик Мурграда: ПКМ по двери издалека говорит «подойди», у двери — заводит внутрь, как E.
func _first_house() -> VillageHouse:
	for h in World.village_houses:
		if is_instance_valid(h):
			return h
	return null


## Камера сразу на герое: после прыжка через полкарты сглаживание ещё едет, а тапу нужна
## точка экрана.
func _settle_camera() -> void:
	if player.camera == null:
		return
	player.camera.reset_smoothing()
	player.camera.global_position = player.global_position
	player.camera.force_update_scroll()


func _house_door() -> void:
	var home: VillageHouse = _first_house()
	ok("в мире есть домик Мурграда", home != null)
	if home == null:
		return
	clear_input()
	player.inv.selected = empty_slot()
	var door: Vector2 = home.door_pos()
	# Издалека: пять клеток от двери — E не достаёт, ПКМ по двери говорит, что делать.
	player.global_position = door + Vector2(-80.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	await _rmb(door)
	ok("ПКМ по двери домика издалека: «подойди к двери», внутрь не вошёл", player.house == null
			and _last_note().begins_with("Подойди к двери"), _last_note())
	# У двери: ПКМ по ней — войти, как E.
	player.global_position = door + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var uses0: int = player.use_clicks
	aim(door)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var inside: bool = await wait_until(func() -> bool: return player.house == home, 1.5)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	ok("ПКМ по двери домика у двери — котик вошёл внутрь", inside and player.use_clicks == uses0 + 1,
			"в домике %s, «использовано» %d" % [str(player.house == home), player.use_clicks - uses0])
	# Внутри то же правило: правая кнопка по двери — выйти, как E.
	if player.house != null and player.house.interior != null:
		await _rmb(player.house.interior.door_spawn())
		await wait(0.3)
	ok("ПКМ по двери изнутри — снова снаружи", player.house == null)
	if player.house != null:
		hold(KEY_E)
		await wait(0.15)
		release(KEY_E)
		await wait(0.4)
	clear_input()
	await _stand(HERO)


# ------------------------------------------------------------------ ПАУЗА: «УПРАВЛЕНИЕ»

func _pause_page() -> void:
	var pm: PauseMenu = UI.pause
	pm.open()
	ok("в паузе есть кнопка «Управление»", pm.visible and pm.controls_button != null
			and pm.controls_button.is_visible_in_tree() and pm.controls_button.text == "Управление")
	pm.controls_button.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	ok("«Управление» на компьютере: все клавиши справки, заголовок и зачин", pm.controls_box.visible
			and not pm._items.visible and pm.control_rows.size() == ControlsHelp.DESK.size()
			and pm.title_label.text == "УПРАВЛЕНИЕ" and pm.controls_lead.text == ControlsHelp.LEAD_DESK,
			"строк %d из %d" % [pm.control_rows.size(), ControlsHelp.DESK.size()])
	var view: Vector2 = pm.root.size
	var plate: Vector2 = pm.controls_box.get_combined_minimum_size()
	ok("страница «Управление» помещается в экран", plate.x <= view.x and plate.y <= view.y - 60.0,
			"страница %s, экран %s" % [str(plate), str(view)])
	# Справку не листают: на экране компьютера видны все строки сразу. Высоту окна пауза
	# считает по шрифту до раскладки — сверяем с настоящей высотой таблицы.
	var grid_h: float = pm.controls_grid.size.y
	var window_h: float = pm.controls_scroll.size.y
	ok("на компьютере вся справка видна без прокрутки", pm.controls_two_columns()
			and grid_h > 100.0 and grid_h <= window_h + 1.0,
			"таблица %.0f px, окно %.0f px" % [grid_h, window_h])
	# Кнопка «Колесо мыши» под таблицей: вещи ↔ зум. Забег слушается сразу, строки справки
	# про колесо меняются местами. Профиль сценария свой (TestEnv) — и возвращаем как было.
	if Profile.read_wheel_zoom():
		Profile.write_wheel_zoom(false)
		pm.show_controls()
	var vz: ViewZoom = player.view_zoom
	ok("под справкой кнопка «Колесо мыши: вещи»", pm.controls_wheel.is_visible_in_tree()
			and pm.controls_wheel.text == "Колесо мыши: вещи", pm.controls_wheel.text)
	pm.controls_wheel.pressed.emit()
	await get_tree().process_frame
	var keys: String = ""
	for row in pm.control_rows:
		keys += (row[0] as Label).text + " | "
	ok("«Колесо мыши: зум»: забег слушается сразу, строки справки про колесо поменялись",
			pm.controls_wheel.text == "Колесо мыши: зум" and vz.wheel_zoom and Profile.read_wheel_zoom()
			and keys.contains(ControlsHelp.WHEEL_ITEMS_ALT) and keys.contains(ControlsHelp.WHEEL_ZOOM_ALT)
			and not keys.contains(ControlsHelp.WHEEL_ITEMS), keys)
	pm.controls_wheel.pressed.emit()
	await get_tree().process_frame
	ok("ещё раз — снова «вещи»", pm.controls_wheel.text == "Колесо мыши: вещи" and not vz.wheel_zoom
			and not Profile.read_wheel_zoom())
	pm.back()
	ok("«Назад» возвращает к пунктам паузы", pm.visible and pm._items.visible and not pm.controls_box.visible
			and pm.title_label.text != "УПРАВЛЕНИЕ")
	pm.close()
	await wait(0.1)
	ok("пауза закрыта, мир идёт", not pm.visible and not get_tree().paused)


# ------------------------------------------------------------------ ТЕЛЕФОН

func _screen(world_pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world_pos


## Короткий тап пальцем в точку экрана.
func _tap(index: int, pos: Vector2) -> void:
	touch_event(index, pos, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	touch_event(index, pos, false)


func _phone() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление есть", tc != null)
	if tc == null:
		return
	clear_input()
	tc.set_enabled(true)
	await _stand(HERO)
	var chest: Chest = put_machine("Chest", _cell(NEAR), 0) as Chest
	chest.receive_item(IDs.I.COAL, 3)
	player.inv.selected = empty_slot()
	tc.build_mode = false
	await wait(0.3)
	ok("телефон: у сундука кнопка E подписана «действие»", tc.e_caption() == "действие", tc.e_caption())
	# Тап по сундуку в режиме «копать».
	var floor0: int = World.get_tile_v(_cell(NEAR) + Vector2i(0, 1))
	var taps0: int = tc.use_taps
	await _tap(3, _screen(_at(NEAR)))
	var opened: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.5)
	ok("телефон: тап по сундуку открывает его, пол под ним не копается", opened and tc.use_taps == taps0 + 1
			and World.get_tile_v(_cell(NEAR) + Vector2i(0, 1)) == floor0 and player.mining_progress <= 0.001)
	# Окно закрывают его кнопкой «закрыть» — прицел остаётся на сундуке (плашка и «забрать»
	# говорят о нём). Раньше этот же палец ложился на мир новым тапом и прицел сбрасывал.
	await wait(0.4)   # только что открытое окно первые кадры тапов не слушает (UI.open_guard)
	await _tap(12, UI.panel.get_global_transform_with_canvas() * UI.panel._close_rect().get_center())
	await wait(0.3)
	ok("телефон: сундук закрыли кнопкой «закрыть» — окно закрыто, прицел остался на сундуке",
			not UI.panel.visible and tc._use_cell == _cell(NEAR) and tc._world_finger < 0,
			"окно %s, прицел %s, сундук %s" % [str(UI.panel.visible), str(tc._use_cell), str(_cell(NEAR))])
	if UI.panel.visible:
		UI.panel.close()
		await wait(0.3)
	# Тап по значку «E» над сундуком — то же, что кнопка E.
	var frame: Rect2 = _hud.mark_live_rect()
	ok("телефон: рамка и значок «E» стоят над сундуком", _hud.mark_visible() and _hud.mark_on_world(_at(NEAR)), str(frame))
	var badge: Vector2 = Vector2(frame.get_center().x, frame.position.y - 6.0 - 11.0)
	await _tap(4, badge)
	var by_badge: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.5)
	ok("телефон: тап по значку «E» над сундуком открывает его", by_badge, str(badge))
	UI.panel.close()
	await wait(0.3)
	# Режим «строить», камень в лапе: тап по сундуку всё равно открывает его.
	player.inv.selected = slot_of(IDs.I.STONE)
	tc.build_mode = true
	var stones: int = player.inv.count_of(IDs.I.STONE)
	await _tap(5, _screen(_at(NEAR)))
	var in_build: bool = await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == chest, 1.5)
	ok("телефон, «строить» с камнем: тап по сундуку открывает его, камень цел", in_build
			and player.inv.count_of(IDs.I.STONE) == stones, "камней %d → %d" % [stones, player.inv.count_of(IDs.I.STONE)])
	UI.panel.close()
	await wait(0.3)
	remove_machine(_cell(NEAR))
	# Зеркало в режиме «строить» тап поворачивает.
	var mirror: MachineBase = put_machine("Mirror", _cell(NEAR), 0)
	await wait(0.2)
	var dir0: int = int(mirror.dir)
	var uses0: int = tc.use_taps
	await _tap(6, _screen(_at(NEAR)))
	await wait(0.4)
	ok("телефон, «строить»: тап по зеркалу поворачивает его, как раньше", int(mirror.dir) != dir0 and tc.use_taps == uses0,
			"поворот %d → %d" % [dir0, int(mirror.dir)])
	remove_machine(_cell(NEAR))
	tc.build_mode = false
	player.inv.selected = empty_slot()
	# Зеркало в режиме «копать» тап тоже поворачивает: подсказка главы 2 «Тапни зеркало — оно
	# повернётся» режима не называет (#1418). Раздваивает его кнопка E.
	var turned: MachineBase = put_machine("Mirror", _cell(NEAR), 0)
	await wait(0.2)
	var dir1: int = int(turned.dir)
	await _tap(6, _screen(_at(NEAR)))
	await wait(0.4)
	ok("телефон, «копать»: тап по зеркалу поворачивает его на шаг", not tc.build_mode
			and int(turned.dir) == (dir1 + 1) % turned.turn_steps, "поворот %d → %d" % [dir1, int(turned.dir)])
	var dir2: int = int(turned.dir)
	touch_event(6, _screen(_at(NEAR)), true)
	await wait(0.8)
	var held: int = int(turned.dir)
	touch_event(6, _screen(_at(NEAR)), false)
	await wait(0.4)
	ok("телефон, «копать»: палец держат на зеркале — не крутится, отпустили — один шаг; зеркало на месте",
			held == dir2 and int(turned.dir) == (dir2 + 1) % turned.turn_steps and World.machines.get(_cell(NEAR)) == turned,
			"держали %d → %d, отпустили → %d" % [dir2, held, int(turned.dir)])
	var dir3: int = int(turned.dir)
	var tapped_half: bool = (turned as Mirror).half
	await _tap(6, tc.btn_center["e"])
	await wait(0.4)
	ok("телефон: тапы зеркало не раздваивают, раздваивает кнопка E — и не крутит его", not tapped_half
			and (turned as Mirror).half and int(turned.dir) == dir3, "половина %s → %s, поворот %d → %d" % [
			str(tapped_half), str((turned as Mirror).half), dir3, int(turned.dir)])
	remove_machine(_cell(NEAR))
	# Терминал: подпись «держи», палец на нём читает.
	var t: Vector2i = _terminal()
	if t.x >= 0:
		await _stand_by(t)
		await wait(0.3)
		ok("телефон: у терминала кнопка E подписана «держи»", tc.e_caption() == "держи", "%s · %s" % [tc.e_caption(), _hud.hint_text])
		var at: Vector2 = _screen(World.cell_to_world(t))
		touch_event(7, at, true)
		var reading: bool = await wait_until(func() -> bool: return player.task_progress > 0.25, 1.5)
		touch_event(7, at, false)
		await wait(0.3)
		ok("телефон: палец на терминале читает его; отпустил — чтение остановилось", reading
				and player.task_progress <= 0.001, "прогресс после отпускания %.2f" % player.task_progress)
	# Дверь домика Мурграда: тап по ней заводит внутрь, как кнопка E.
	var home: VillageHouse = _first_house()
	if home != null:
		var door: Vector2 = home.door_pos()
		player.global_position = door + Vector2(0.0, 5.0)
		player.vel = Vector2.ZERO
		_settle_camera()
		await wait(0.4)
		_settle_camera()
		await _tap(8, _screen(door))
		var inside: bool = await wait_until(func() -> bool: return player.house == home, 1.5)
		ok("телефон: тап по двери домика — котик вошёл внутрь", inside, "в домике %s" % str(player.house == home))
		await wait(0.4)   # нажатие E от тапа ещё длится три кадра: новое — после него
		# Внутри тап по двери выводит наружу — то же, что кнопка E.
		if player.house != null and player.house.interior != null:
			_settle_camera()
			await wait(0.2)
			await _tap(9, _screen(player.house.interior.door_spawn()))
			await wait(0.5)
		ok("телефон: тап по двери изнутри — снова снаружи", player.house == null)
		if player.house != null:
			hold(KEY_E)
			await wait(0.15)
			release(KEY_E)
			await wait(0.4)
		clear_input()
		await _stand(HERO)
		_settle_camera()
	# Тап по «закрыть» в шапке рюкзака закрывает его — и этот же палец не ложится ни на мир, ни
	# на кнопку слоя под окном. Клик, эмулированный из касания, движок раздаёт раньше самого
	# касания: окно закрывалось от клика, а касание попадало уже в игру — кольцо радиуса,
	# сброшенный прицел; там, где под «закрыть» лежит кнопка «рюкзак», окно открывалось снова.
	UI.toggle_inventory()
	await wait(0.5)
	var close_at: Vector2 = UI.panel.get_global_transform_with_canvas() * UI.panel._close_rect().get_center()
	touch_event(10, close_at, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	ok("телефон: тап «закрыть» закрывает рюкзак, палец не достаётся ни миру, ни кнопке под окном",
			not UI.panel.visible and tc._world_finger < 0 and tc._fingers.is_empty(),
			"окно %s, палец на мире %d, пальцы слоя %s" % [str(UI.panel.visible), tc._world_finger, str(tc._fingers)])
	touch_event(10, close_at, false)
	await wait(0.3)
	ok("телефон: палец поднят — рюкзак закрыт, отпущенного тапа по миру нет", not UI.panel.visible
			and tc._world_ghost == 0 and tc.aim_cell == TouchControls.NO_CELL,
			"окно %s, тап %d, клетка %s" % [str(UI.panel.visible), tc._world_ghost, str(tc.aim_cell)])
	if UI.panel.visible:
		UI.panel.close()
		await wait(0.2)
	# Короткий тап по небу: пока он отрабатывает, кольцо радиуса на экране, отработал — слой
	# перерисован без кольца. Раньше ключ перерисовки не знал об отпущенном тапе, и кольцо
	# оставалось до следующего нажатия.
	var sky: Vector2 = _screen(player.global_position + Vector2(0.0, -150.0))
	touch_event(11, sky, true)
	await get_tree().process_frame
	var down: bool = tc._world_finger == 11
	touch_event(11, sky, false)
	await get_tree().process_frame
	await wait_until(func() -> bool: return tc._world_ghost == 0, 1.0)
	tc._fill_key()
	var idle_key: int = int(tc._key[12])
	# Сколько кадров тап отрабатывает, зависит от темпа кадров — ключ проверяем на его состоянии.
	tc._world_ghost = 2
	tc._fill_key()
	var tap_key: int = int(tc._key[12])
	tc._world_ghost = 0
	tc._fill_key()
	ok("телефон: отпущенный тап по небу есть в ключе перерисовки, отработал — ушёл из него (кольцо не остаётся)",
			down and tc._world_finger < 0 and idle_key == 0 and tap_key != 0 and int(tc._key[12]) == 0,
			"палец лёг %s, ключ без тапа %d, с тапом %d, после %d" % [str(down), idle_key, tap_key, int(tc._key[12])])
	# Страница «Управление» на телефоне — кнопки и жесты.
	var pm: PauseMenu = UI.pause
	pm.open()
	pm.show_controls()
	await get_tree().process_frame
	ok("«Управление» на телефоне: кнопки и жесты, кнопки «Колесо мыши» нет", pm.controls_box.visible
			and pm.control_rows.size() == ControlsHelp.TOUCH.size() and pm.controls_lead.text == ControlsHelp.LEAD_TOUCH
			and not pm.controls_wheel.visible, "строк %d" % pm.control_rows.size())
	pm.close()
	tc.set_enabled(false)
	clear_input()
	await wait(0.2)


func _cleanup() -> void:
	for dx in range(1, 18):
		remove_machine(_cell(dx))
		World.set_tile(_bx + dx, _row, IDs.T.AIR)
	player.inv.remove_id(IDs.I.STONE, player.inv.count_of(IDs.I.STONE))
	if UI.panel.visible:
		UI.panel.close()
	clear_input()
