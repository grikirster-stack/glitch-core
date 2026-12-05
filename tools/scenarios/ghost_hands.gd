extends ScenarioBase
## Призрак схемы и сундук под настоящими руками (отзыв: «чертежи работают как-то
## странно», «сундук не получалось забрать обратно»). До этого сценария блоки в призрак
## ставил код проверки, а не игрок, — рука и палец не проверялись вовсе.
##
## ПК (ПКМ шва героя), «Автодверь»:
##  * в лапе камень, ПКМ по призраку огонька — встаёт огонёк, камень цел;
##  * второй ПКМ по готовому огоньку его не крутит (носик остаётся как на схеме);
##  * зажатая ПКМ с камнем, протянутая через клетку призрака, камень в неё не кладёт;
##  * блок лежит в рюкзаке, а не в быстрых ячейках, — берётся сам;
##  * блока нет — «Сюда нужен блок…», камень не встаёт; клетка занята чужим — говорит чем;
##  * призрак дальше руки — «Далеко», ничего не встаёт; собрана — подсказка про уголь.
## Место призрака: у склона и у чужих построек он ищет свободное рядом; недостроенная
## схема притягивает его обратно.
## Телефон (касания через Input.parse_input_event), «Мелодия»:
##  * режим «копать», пустая лапа: тап по призраку ставит нужный блок;
##  * второй тап по блоку не меняет его (нота, время, носик);
##  * тап по дальнему призраку ничего не ставит — раньше блок вставал по лучу у котика;
##  * вся схема собрана пальцем: ноты, задержки, мигалка — как на схеме; ночью — «уголь».
## Сундук на телефоне: тап по сундуку с вещами говорит, почему его не забрать, и не копает
## землю под ним; пустой сундук над раздатчиком плашка «Забрать» снимает именно его;
## лежанку плашка забирает и вплотную (раньше — только «поспать»).

var tc: TouchControls = null
var _o: Vector2i = Vector2i.ZERO
var _down: Dictionary = {}


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	GhostPlan.stop()
	tc = get_tree().get_first_node_in_group("touch_controls")
	ok("TouchControls на месте", tc != null)
	if tc == null:
		finish()
		return
	_o = Vector2i(World.W / 2 - 70, 14)
	_arena()
	await wait(0.2)
	await _pc_autodoor()
	await _anchor()
	await _touch_melody()
	await _touch_chest()
	GhostPlan.stop()
	tc.build_mode = false
	tc.set_enabled(false)
	clear_input()
	finish()


## Площадка в небе: пол в ряду _o.y + 1, над ним пусто до самого верха (огоньку видно небо).
func _arena() -> void:
	for y in range(0, _o.y + 4):
		for x in range(_o.x - 10, _o.x + 70):
			if World.machines.has(Vector2i(x, y)):
				remove_machine(Vector2i(x, y))
			World.set_tile(x, y, IDs.T.STONE if y == _o.y + 1 else IDs.T.AIR)


# ------------------------------------------------------------------ ПК

func _pc_autodoor() -> void:
	var a: Vector2i = _o + Vector2i(2, 0)
	var ember_c: Vector2i = a
	var button_c: Vector2i = a + Vector2i(2, 0)
	var door_lo: Vector2i = a + Vector2i(5, 0)
	var door_hi: Vector2i = a + Vector2i(5, -1)
	stand_at_cell(a + Vector2i(3, 0))
	_bag([[IDs.I.STONE, 6], [IDs.I.EMBER, 1], [IDs.I.BUTTON, 1]])
	var deep: int = player.inv.hotbar_size + 1
	player.inv.slots[deep] = ItemStack.new(IDs.I.LIGHT_DOOR, 1)
	player.inv.selected = 0
	await wait(0.4)
	var g: GhostPlan = GhostPlan.start(SchemeBook.PAGES[0], a)
	ok("призрак «Автодверь» стоит, рюкзак собран", g.pending() == 4 and player.inv.is_open(deep)
			and player.inv.selected_stack().id == IDs.I.STONE)
	await wait(0.3)
	ok("ПК: курсор на призраке — подсказка говорит, что встанет", await _hint_is(ember_c,
			HUD.HINT_GHOST % DB.item_name(IDs.I.EMBER)), "«%s»" % UI.hud.hint_text)

	# В лапе камень — в призрак огонька встаёт огонёк.
	await _rmb(ember_c)
	var em: Ember = World.machines.get(ember_c) as Ember
	ok("ПК: ПКМ по призраку с камнем в лапе ставит огонёк, камень цел", em != null
			and World.get_tile_v(ember_c) == IDs.T.AIR and player.inv.count_of(IDs.I.STONE) == 6,
			"клетка %s, камня %d" % [str(World.machines.get(ember_c)), player.inv.count_of(IDs.I.STONE)])
	if em == null:
		return
	ok("огонёк настроился по схеме: носик вправо, красный", await wait_until(func() -> bool:
		return em.dir == 0 and em.color == Beams.R and g.pending() == 3, 1.0), "dir %d" % em.dir)

	# Второе нажатие по готовому блоку его не крутит.
	UI.hud.notes = []
	await _rmb(ember_c)
	ok("ПК: второй ПКМ по готовому огоньку не поворачивает его", em.dir == 0
			and note_has("уже стоит как на схеме"), "dir %d, «%s»" % [em.dir, _last_note()])

	# Зажатая ПКМ с камнем через клетку призрака.
	player.inv.selected = 0
	var beside: Vector2i = a + Vector2i(1, 0)
	aim(World.cell_to_world(beside))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	aim(World.cell_to_world(button_c))
	await wait(0.4)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	ok("ПК: протяжка ПКМ с камнем кладёт камень рядом, но не в клетку призрака",
			World.get_tile_v(beside) == IDs.T.STONE and World.get_tile_v(button_c) == IDs.T.AIR
			and not World.machines.has(button_c), "рядом %d, призрак %d" % [World.get_tile_v(beside),
			World.get_tile_v(button_c)])
	World.set_tile(beside.x, beside.y, IDs.T.AIR)

	await _rmb(button_c)
	ok("ПК: в призрак кнопки с камнем в лапе встаёт кнопка", World.machines.get(button_c) is BeamButton
			or _kind(button_c) == "Button", _kind(button_c))

	# Дверь лежит в рюкзаке, а не в быстрых ячейках.
	player.inv.selected = 0
	await _rmb(door_lo)
	ok("ПК: блок из глубины рюкзака берётся сам и встаёт", World.get_tile_v(door_lo) == IDs.T.LIGHT_DOOR
			and player.inv.count_of(IDs.I.LIGHT_DOOR) == 0, "плитка %d" % World.get_tile_v(door_lo))

	# Двери больше нет.
	player.inv.selected = _slot(IDs.I.STONE)
	UI.hud.notes = []
	var stones: int = player.inv.count_of(IDs.I.STONE)
	await _rmb(door_hi)
	ok("ПК: нужного блока нет — камень в призрак не встаёт, герой говорит, чего не хватает",
			World.get_tile_v(door_hi) == IDs.T.AIR and player.inv.count_of(IDs.I.STONE) == stones
			and note_has("Сюда нужен блок «%s»" % DB.item_name(IDs.I.LIGHT_DOOR)), "«%s»" % _last_note())

	# Клетка занята чужой постройкой.
	var mirror: MachineBase = put_machine("Mirror", door_hi, 0)
	await wait(0.2)
	UI.hud.notes = []
	await _rmb(door_hi)
	ok("ПК: клетка призрака занята зеркалом — оно не крутится, герой говорит, что мешает",
			mirror != null and mirror.dir == 0 and note_has("Клетка занята"), "«%s»" % _last_note())
	remove_machine(door_hi)

	# Далеко.
	player.inv.add(IDs.I.LIGHT_DOOR, 1)
	stand_at_cell(a + Vector2i(-7, 0))
	await wait(0.4)
	UI.hud.notes = []
	await _rmb(door_hi)
	ok("ПК: призрак дальше руки — «Далеко», блок не встаёт", World.get_tile_v(door_hi) == IDs.T.AIR
			and note_has(Player.DENY_FAR), "«%s»" % _last_note())

	# Достроить: схема собрана, огонёк под небом — подсказка про уголь на ночь.
	stand_at_cell(a + Vector2i(3, 0))
	await wait(0.4)
	UI.hud.notes = []
	var done0: int = GhostPlan.completed
	await _rmb(door_hi)
	ok("ПК: последний блок — «Схема собрана»", await wait_until(func() -> bool:
		return GhostPlan.completed == done0 + 1, 1.5) and note_has("Схема «Автодверь» собрана"), "«%s»" % _last_note())
	ok("огонёк без угля под солнцем — совет дать уголь на ночь", await wait_until(func() -> bool:
		return note_has("горит от солнца"), 2.0), "«%s»" % _last_note())
	await wait_until(func() -> bool: return GhostPlan.active == null or not is_instance_valid(GhostPlan.active), 3.0)
	for c in [ember_c, button_c]:
		remove_machine(c)
	for c in [door_lo, door_hi]:
		World.set_tile(c.x, c.y, IDs.T.AIR)


# ------------------------------------------------------------------ МЕСТО ПРИЗРАКА

func _anchor() -> void:
	var page: Dictionary = SchemeBook.PAGES[0]   # «Автодверь»: 6 × 2
	var stand: Vector2i = _o + Vector2i(14, 0)
	stand_at_cell(stand)
	player.facing = 1
	await wait(0.4)
	var feet: Vector2i = World.world_to_cell(player.global_position + Vector2(0.0, Player.SIZE.y * 0.5 - 2.0))
	ok("ровный пол: призрак в двух клетках перед котиком, на его полу",
			GhostPlan.anchor_for(player, page) == feet + Vector2i(2, 0), str(GhostPlan.anchor_for(player, page)))
	# Ступенька: пол впереди на клетку выше.
	for x in range(feet.x + 3, feet.x + 12):
		World.set_tile(x, feet.y, IDs.T.STONE)
	var up: Vector2i = GhostPlan.anchor_for(player, page)
	ok("склон: призрак не встаёт в породу", GhostPlan.fit(page, up).x == 0
			and GhostPlan.fit(page, feet + Vector2i(2, 0)).x > 0, "%s, мешает %d" % [str(up), GhostPlan.fit(page, up).x])
	for x in range(feet.x + 3, feet.x + 12):
		World.set_tile(x, feet.y, IDs.T.AIR)
	# Чужие постройки на месте призрака (так было у базы: больше половины клеток «заняты»).
	var busy: Array = [feet + Vector2i(2, 0), feet + Vector2i(4, 0), feet + Vector2i(7, -1)]
	for c in busy:
		put_machine("Mirror", c, 0)
	var aside: Vector2i = GhostPlan.anchor_for(player, page)
	ok("чужие постройки: призрак встаёт рядом, на свободное место", GhostPlan.fit(page, aside).x == 0
			and aside != feet + Vector2i(2, 0), "%s" % str(aside))
	for c in busy:
		remove_machine(c)
	# Недостроенная схема чуть в стороне: призрак возвращается на неё.
	var old: Vector2i = feet + Vector2i(5, 0)
	put_machine("Ember", old, 2)
	put_machine("Button", old + Vector2i(2, 0), 0)
	var back: Vector2i = GhostPlan.anchor_for(player, page)
	ok("недостроенная схема рядом: призрак ложится на неё — стройку можно продолжить", back == old, str(back))
	remove_machine(old)
	remove_machine(old + Vector2i(2, 0))


# ------------------------------------------------------------------ ТЕЛЕФОН: ПРИЗРАК

func _touch_melody() -> void:
	clear_input()
	tc.set_enabled(true)
	var stand: Vector2i = _o + Vector2i(24, 0)
	stand_at_cell(stand)
	player.facing = 1
	_bag([[IDs.I.NONE, 0], [IDs.I.EMBER, 1], [IDs.I.BLINKER, 1], [IDs.I.PIANO, 4], [IDs.I.DELAY, 3]])
	player.inv.selected = 0
	Game.time_of_day = 0.92   # ночь: огонёк без угля не горит
	await wait(0.4)
	var page: int = -1
	for i in SchemeBook.PAGES.size():
		if String(SchemeBook.PAGES[i]["title"]) == "Мелодия":
			page = i
	UI.toggle_schemes(page)
	await wait(0.1)
	UI.schemes.press("build")
	var g: GhostPlan = GhostPlan.active
	ok("тач: «Построить по схеме» — призрак «Мелодии» перед котиком", g != null and is_instance_valid(g)
			and g.cells.size() == 9 and g.blocked() == 0 and not UI.schemes.visible)
	if g == null:
		return
	var a: Vector2i = g.cells[0]["c"]
	tc.build_mode = false
	_settle_camera()
	await wait(0.3)
	ok("тач: режим «копать», лапа пустая", not tc.build_mode and player.inv.selected_stack().is_empty())

	# Тап по призраку огонька.
	await _tap_cell(a)
	var em: Ember = null
	var got: bool = await wait_until(func() -> bool: return World.machines.get(a) is Ember, 1.0)
	em = World.machines.get(a) as Ember
	ok("тач: тап по призраку в режиме «копать» ставит нужный блок", got, _kind(a))
	if em == null:
		return
	await wait(0.3)
	ok("тач: огонёк настроен — носик вправо, синий", em.dir == 0 and em.color == Beams.B, "dir %d цвет %d" % [em.dir, em.color])

	# Второй тап по тому же блоку.
	await _tap_cell(a)
	await wait(0.3)
	ok("тач: второй тап по готовому блоку его не крутит", em.dir == 0, "dir %d" % em.dir)

	# Дальний призрак: раньше блок вставал по лучу рядом с котиком.
	var far: Vector2i = _far_ghost_cell(g)
	ok("тач: есть призрак дальше руки, не под кнопками", far.x >= 0, str(far))
	if far.x >= 0:
		var before: int = World.machines.size()
		UI.hud.notes = []
		await _tap_cell(far)
		await wait(0.4)
		ok("тач: тап по дальнему призраку ничего не ставит и говорит «Далеко»", World.machines.size() == before
				and note_has(Player.DENY_FAR), "построек %d → %d, «%s»" % [before, World.machines.size(), _last_note()])
		# То же с нужным блоком в лапе и в режиме «строить»: раньше блок вставал по лучу —
		# в последнюю свободную клетку у котика, а не туда, где нарисован призрак.
		await _tap(1, UI.hud.hotbar_slot_rect(_slot(int(_entry(g, far)["item"]))).get_center())
		await wait(0.15)
		ok("тач: нужный блок в лапе, режим «строить»", tc.build_mode
				and player.inv.selected_stack().id == int(_entry(g, far)["item"]))
		await _tap_cell(far)
		await wait(0.4)
		ok("тач: с блоком в лапе тап по дальнему призраку не ставит его рядом с котиком",
				World.machines.size() == before, "построек %d → %d" % [before, World.machines.size()])
		for c in World.machines.keys():
			if g.cells.all(func(e) -> bool: return (e["c"] as Vector2i) != (c as Vector2i)) \
					and (c as Vector2i).y == a.y and absi((c as Vector2i).x - a.x) < 12:
				remove_machine(c)
		_bag([[IDs.I.NONE, 0], [IDs.I.NONE, 0], [IDs.I.BLINKER, 1], [IDs.I.PIANO, 4], [IDs.I.DELAY, 3]])
		player.inv.selected = 0
		tc.build_mode = false

	# Собрать всю схему пальцем: подойти к клетке и тапнуть.
	var done0: int = GhostPlan.completed
	UI.hud.notes = []
	for e in g.cells:
		if bool(e["done"]):
			continue
		var c: Vector2i = e["c"]
		stand_at_cell(c + Vector2i(-2, 0))
		_settle_camera()
		await wait(0.3)
		await _tap_cell(c)
		var put: bool = await wait_until(func() -> bool: return _kind(c) == String(e["kind"]), 1.0)
		if not put:
			ok("тач: блок %s встал в %s" % [String(e["kind"]), str(c)], false, "«%s», в лапе %d" % [_last_note(),
					player.inv.selected_stack().id])
			return
	ok("тач: схема собрана пальцем", await wait_until(func() -> bool:
		return GhostPlan.completed == done0 + 1, 1.5), "осталось %d" % g.pending())
	var notes: Array = []
	var delays: Array = []
	for x in [3, 5, 7, 9]:
		notes.append(int(World.machines[a + Vector2i(x, 0)].dir))
	for x in [4, 6, 8]:
		delays.append(int(World.machines[a + Vector2i(x, 0)].dir))
	var bl: MachineBase = World.machines.get(a + Vector2i(1, 0))
	ok("тач: ноты ДО, МИ, СОЛЬ, ДО, задержки по 0,5 с, мигалка 2 с — как на схеме",
			notes == [0, 2, 4, 7] and delays == [3, 3, 3] and bl.dir == 3, "%s %s %d" % [str(notes), str(delays), bl.dir])
	ok("ночь, огонёк без угля — герою говорят дать уголь", await wait_until(func() -> bool:
		return note_has("Огонёк не горит"), 2.0), "«%s»" % _last_note())
	ok("после сборки режим вернулся к «копать»: лапа пустая", not tc.build_mode
			and player.inv.selected_stack().is_empty(), "build %s, в лапе %d" % [tc.build_mode,
			player.inv.selected_stack().id])
	await wait_until(func() -> bool: return GhostPlan.active == null or not is_instance_valid(GhostPlan.active), 3.0)
	for x in range(0, 10):
		remove_machine(a + Vector2i(x, 0))
	Game.time_of_day = 0.3


# ------------------------------------------------------------------ ТЕЛЕФОН: СУНДУК

func _touch_chest() -> void:
	var stand: Vector2i = _o + Vector2i(46, 0)
	var chest_c: Vector2i = stand + Vector2i(2, 0)
	var under: Vector2i = chest_c + Vector2i(0, 1)
	stand_at_cell(stand)
	_bag([[IDs.I.NONE, 0]])
	player.inv.selected = 0
	tc.build_mode = false
	var chest: Chest = put_machine("Chest", chest_c, 0) as Chest
	chest.receive_item(IDs.I.COAL, 3)
	_settle_camera()
	await wait(0.4)
	var hud: HUD = UI.hud
	ok("тач: у сундука с вещами плашки «Забрать» нет", not hud._plate_text().begins_with("Забрать"),
			"«%s»" % hud._plate_text())
	UI.hud.notes = []
	# Палец держит сундук полсекунды: раньше за это время копалась земля под ним.
	var screen: Vector2 = _screen(World.cell_to_world(chest_c))
	_touch(1, screen, true)
	await wait(0.5)
	var dug: float = player.mining_progress
	var dug_cell: Vector2i = player.mining_cell
	_touch(1, screen, false)
	await wait(0.3)
	ok("тач: тап по сундуку с вещами говорит, почему его не забрать", note_has("не пуст")
			and note_has("кнопкой E"), "«%s»" % _last_note())
	ok("тач: палец на сундуке не копает землю под ним", World.get_tile_v(under) == IDs.T.STONE
			and dug == 0.0, "копка %.2f в %s" % [dug, str(dug_cell)])

	# Пустой сундук над раздатчиком: плашка забирает сундук, по которому тапнули.
	for s in chest.slots:
		s.take(s.count)
	remove_machine(chest_c)
	var top: Vector2i = stand + Vector2i(1, -1)
	var disp: Vector2i = stand + Vector2i(1, 0)
	put_machine("Dispenser", disp, 0)
	put_machine("Chest", top, 0)
	_settle_camera()
	await wait(0.4)
	await _tap_cell(top)
	await wait(0.4)
	ok("тач: тап по пустому сундуку — плашка «Забрать сундук»", hud._plate_text() == HUD.TOUCH_CHEST_PICKUP,
			"«%s»" % hud._plate_text())
	var plate: Rect2 = hud.layout_screen_rect("hint")
	await _tap(3, plate.get_center())
	var taken: bool = await wait_until(func() -> bool: return not World.machines.has(top), 1.5)
	ok("тач: плашка забрала сундук, а не раздатчик под ним", taken and World.machines.has(disp)
			and player.inv.count_of(IDs.I.CHEST) == 1, "сундук %s, раздатчик %s" % [World.machines.has(top),
			World.machines.has(disp)])
	remove_machine(disp)
	remove_machine(top)

	# Лежанка вплотную: плашка — «Забрать», а не только «поспать».
	_bag([[IDs.I.NONE, 0]])
	player.inv.selected = 0
	var bed_c: Vector2i = stand + Vector2i(1, 0)
	put_machine("CatBed", bed_c, 0)
	_settle_camera()
	await _tap_cell(bed_c)
	await wait(0.4)
	ok("тач: у лежанки вплотную плашка «Забрать лежанку»", hud._plate_text() == HUD.TOUCH_BED_PICKUP
			and hud.pickup_plate_at(plate.get_center()), "«%s»" % hud._plate_text())
	await _tap(3, hud.layout_screen_rect("hint").get_center())
	ok("тач: плашка забрала лежанку", await wait_until(func() -> bool:
		return not World.machines.has(bed_c) and player.inv.count_of(IDs.I.CAT_BED) == 1, 1.5))
	remove_machine(bed_c)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Рюкзак с нуля: пары [предмет, сколько] по ячейкам хотбара с первой; NONE — пустая.
func _bag(items: Array) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	for i in items.size():
		if int(items[i][0]) != IDs.I.NONE:
			player.inv.slots[i] = ItemStack.new(int(items[i][0]), int(items[i][1]))
	player.inv.changed.emit()


func _slot(id: int) -> int:
	for i in player.inv.slots.size():
		if player.inv.slots[i].id == id and not player.inv.slots[i].is_empty():
			return i
	return 0


## Запись клетки призрака.
func _entry(g: GhostPlan, c: Vector2i) -> Dictionary:
	for e in g.cells:
		if (e["c"] as Vector2i) == c:
			return e
	return {}


func _kind(c: Vector2i) -> String:
	var m = World.machines.get(c)
	return String(m.kind) if m != null and is_instance_valid(m) else ""


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))


func _rmb(cell: Vector2i) -> void:
	aim(World.cell_to_world(cell))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)


## Курсор на клетке — подсказка внизу стала такой.
func _hint_is(cell: Vector2i, text: String) -> bool:
	aim(World.cell_to_world(cell))
	return await wait_until(func() -> bool: return UI.hud.hint_text == text, 1.0)


## Клетка призрака дальше руки, по которой можно тапнуть: на экране, не под HUD и кнопками.
func _far_ghost_cell(g: GhostPlan) -> Vector2i:
	var size: Vector2 = get_viewport().get_visible_rect().size
	var best: Vector2i = Vector2i(-1, -1)
	for e in g.cells:
		var c: Vector2i = e["c"]
		if bool(e["done"]) or World.cell_to_world(c).distance_to(player.global_position) <= Player.REACH + 16.0:
			continue
		var s: Vector2 = _screen(World.cell_to_world(c))
		if s.x < 8.0 or s.y < 8.0 or s.x > size.x - 8.0 or s.y > size.y - 8.0:
			continue
		if UI.hud.covers_screen(s) or tc.control_at(s) != "":
			continue
		best = c
		break
	return best


func _screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func _settle_camera() -> void:
	if player.camera == null:
		return
	player.camera.reset_smoothing()
	player.camera.global_position = player.global_position
	player.camera.force_update_scroll()


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = index
	e.position = get_viewport().get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)
	if pressed:
		_down[index] = pos
	else:
		_down.erase(index)


func _tap(index: int, pos: Vector2) -> void:
	_touch(index, pos, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_touch(index, pos, false)
	await get_tree().physics_frame


## Короткий тап по клетке мира.
func _tap_cell(c: Vector2i) -> void:
	await _tap(2, _screen(World.cell_to_world(c)))
	await get_tree().physics_frame
