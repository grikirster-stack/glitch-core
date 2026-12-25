extends ScenarioBase
## Мастерская: рамка — залить чем угодно, очистить всё, «Наброски» (#1659). Владелец: «в выбранной
## области заполнить любым объектом; удалить всё; скопировать область и прихранить в наброски —
## автор нарисовал домик и хочет его расклонировать: копирует в книжку, называет, потом
## вытаскивает и ставит где угодно на карте».
##  * «Залить» семечком — роща: деревья не теснее трёх клеток, сколько посажено — строкой;
##  * «Очистить» снимает все слои разом: постройку, блок, воду, обшивку, дерево;
##  * в палитре есть вкладка «Наброски»; пустая — подсказка, как туда попасть;
##  * домик (брёвна, стекло, трава, фон, сундук с углём, огонёк носиком вправо) и яблоня рядом:
##    рамка мышью, «В наброски» на плашке — набросок в альбоме, окно спрашивает имя
##    («Набросок 1» уже выделено), вкладка палитры — «Наброски»; имя «Домик» записано;
##  * набросок из палитры — кисть, инструмент сам стал кистью; клик по карте — домик встал ровно
##    как был (серединой нижнего ряда в клетку курсора): блоки, фон, сундук с тем же углём,
##    огонёк носиком вправо, яблоня; что стояло там раньше (камень, рычаг), — ушло;
##  * Ctrl+Z — как было до вставки: камень и рычаг на месте, сундука нет;
##  * ставить можно ещё раз — второй домик; «⇆» — зеркально: стена слева стала справа, огонёк
##    носиком влево, яблоня — с другой стороны;
##  * альбом переживает перезапуск: файл перечитан — имя, размер и клетки те же;
##  * Ctrl+V — последний набросок у курсора; палец: ведёт набросок и ставит, когда убран;
##  * «Имя» — новое имя; «Удалить» — с двух нажатий, кисть и ячейка быстрого ряда пустеют;
##  * пустую рамку в наброски не берут — и говорят почему;
##  * канатка: две опоры кистью — канат натянулся сам; гондола кистью по опоре — шаг отмены; ластик по опоре
##    снимает её с канатом и гондолой, Ctrl+Z возвращает всё; ластик по кабинке снимает гондолу;
##    набросок берёт канат и гондолу, вставка натягивает канат между новыми опорами и вешает
##    гондолу у той же станции (зеркально — у другой), отмена снимает их; альбом помнит канатку;
##  * густая грядка (колоски вплотную, яблони через клетку — так сажают лапами) садится кистью и
##    копируется наброском целиком: правило у редактора и у лап одно (World.seed_denial).

const WORKSHOP: int = 3
const LMB: int = MOUSE_BUTTON_LEFT
const RMB: int = MOUSE_BUTTON_RIGHT
## Домик: 6 × 5, справа ещё три столбца травы под яблоню — рамка 9 × 5.
const HOUSE: Vector2i = Vector2i(9, 5)

var ed: MapEditor = null
var panel: EditorPanel = null
var org: Vector2i = Vector2i.ZERO
var _slot0: String = ""
var _title0: String = ""
var _kept: Dictionary = {}


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	_slot0 = Save.slot
	_title0 = Save.title
	ed = scene.get("map_editor")
	if (ed == null or not is_instance_valid(ed)) and MapEditor.instance != null and is_instance_valid(MapEditor.instance):
		ed = MapEditor.instance
	var made: bool = false
	var instance0: MapEditor = MapEditor.instance
	if ed == null or not is_instance_valid(ed):
		ed = MapEditor.new()
		scene.add_child(ed)
		made = true
		await wait(0.1)
	ok("узел редактора есть", ed != null and is_instance_valid(ed))
	if ed == null:
		finish()
		return
	Save.delete_world(Creative.slot(WORKSHOP))
	Sketches.clear()
	_kept = {"strokes": ed.strokes, "painted": ed.painted, "quick": ed.quick.duplicate(true), "quick_sel": ed.quick_sel,
			"tool": ed.tool, "sizes": ed.sizes.duplicate(), "undo": ed._undo.duplicate(true), "redo": ed._redo.duplicate(true)}
	Game.creative = true
	Save.slot = Creative.slot(WORKSHOP)
	Save.title = Creative.title(WORKSHOP)
	stand_in_corridor(4)
	await wait(0.3)
	ed.open()
	await wait(0.3)
	panel = UI.editor
	_ground()
	await _fill_and_clear()
	_empty_tab()
	await _copy_house()
	await _place_house()
	await _again_and_flip()
	_reload()
	await _paste_and_finger()
	await _rename_and_delete()
	await _empty_frame()
	await _cable()
	await _dense_bed()
	ed.test_input = {}
	if panel.naming():
		panel.cancel_name()
	ed.area_drop()
	ed.close()
	Sketches.clear()
	ed.sketch_flip = false
	ed.strokes = int(_kept["strokes"])
	ed.painted = int(_kept["painted"])
	ed.quick = _kept["quick"]
	ed.quick_sel = int(_kept["quick_sel"])
	ed.tool = int(_kept["tool"])
	ed.sizes.assign(_kept["sizes"])
	ed._undo = _kept["undo"]
	ed._redo = _kept["redo"]
	if made:
		ed.get_parent().remove_child(ed)
		ed.queue_free()
		MapEditor.instance = instance0 if instance0 != null and is_instance_valid(instance0) else null
	Game.creative = false
	Save.slot = _slot0
	Save.title = _title0
	Save.delete_world(Creative.slot(WORKSHOP))
	clear_input()
	finish()


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Грядка, какую ребёнок сажает лапами: четыре колоска подряд и две яблони через клетку.
func _dense_bed() -> void:
	_ground()
	var src: Rect2i = Rect2i(org.x + 2, org.y + 2, 9, 5)
	var ground: int = src.end.y - 1
	for x in range(src.position.x, src.end.x):
		World.set_tile(x, ground, IDs.T.GRASS)
	var put_by_brush: int = 0
	for spot in [[0, IDs.I.WHEAT], [1, IDs.I.WHEAT], [2, IDs.I.WHEAT], [3, IDs.I.WHEAT],
			[5, IDs.I.SEED_APPLE], [7, IDs.I.SEED_APPLE]]:
		if ed.plant(Vector2i(src.position.x + int(spot[0]), ground - 1), int(spot[1])):
			put_by_brush += 1
	ok("кистью — как лапами: колоски вплотную, яблони через клетку", put_by_brush == 6 and _plants_in(src) == 6,
			"посажено %d · %s" % [put_by_brush, str(note_texts())])
	ok("яблоня вплотную к яблоне — отказ с той же причиной, что у лап",
			not ed.plant(Vector2i(src.position.x + 6, ground - 1), IDs.I.SEED_APPLE)
			and note_has("Дереву тесно"), str(note_texts()))
	var id: int = Sketches.add(Sketches.capture(src))
	ed.pick(EditorPalette.sketch(id))
	var dst: Vector2i = Vector2i(org.x + 20, org.y + 2)
	UI.hud.clear_notes()
	ed.place_sketch(dst + Vector2i(src.size.x / 2, src.size.y - 1))
	await _frames(2)
	ok("набросок грядки встал целиком: шесть растений из шести", _plants_in(Rect2i(dst, src.size)) == 6
			and not note_has("Не все растения встали"), "встало %d · %s" % [_plants_in(Rect2i(dst, src.size)), str(note_texts())])
	Sketches.remove(id)


## Площадка 60 × 22 воздуха вдали от лагеря и Мурграда, камера над ней.
func _ground() -> void:
	var x0: int = clampi(World.beacon_cell.x + 70, 24, World.W - 90)
	var vc: Vector2i = World.village_cell
	if vc.x >= 0 and absi(x0 + 30 - vc.x) < World.VILLAGE_HALF + 34:
		x0 = clampi(World.beacon_cell.x - 140, 24, World.W - 90)
	org = Vector2i(x0, maxi(12, World.surface[x0] - 26))
	var box: Rect2i = Rect2i(org - Vector2i(4, 4), Vector2i(64, 22))
	for m in World.machines.keys():
		if box.has_point(m):
			remove_machine(m)
	clear_box(box.position, box.size.x, box.size.y)
	for p in World.plants:
		if is_instance_valid(p) and box.grow(6).has_point(World.world_to_cell((p as Plant).global_position)):
			(p as Plant).alive = false
	ed.set_tool(MapEditor.Tool.AREA)
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START
	_view(org + Vector2i(10, 6))


func _view(c: Vector2i) -> void:
	ed.zoom_target = MapEditor.ZOOM_START
	ed.zoom = MapEditor.ZOOM_START
	ed.jump_to(World.cell_to_world(c))


func _frames(n: int = 3) -> void:
	for _i in n:
		await get_tree().physics_frame


func _aim(c: Vector2i, lmb: bool = false, rmb: bool = false) -> void:
	ed.test_input = {"mouse": World.cell_to_world(c), "buttons": {LMB: lmb, RMB: rmb}}


## Протянуть рамку мышью от клетки a до клетки b.
func _drag(a: Vector2i, b: Vector2i) -> void:
	_aim(a)
	await _frames(2)
	_aim(a, true)
	await _frames(2)
	_aim(b, true)
	await _frames(2)
	_aim(b)
	await _frames(3)


## Клик левой кнопкой по клетке c.
func _click(c: Vector2i) -> void:
	_aim(c)
	await _frames(2)
	_aim(c, true)
	await _frames(2)
	_aim(c)
	await _frames(3)


## Нажать кнопку панели мышью: указатель — в её середину, клик.
func _tap_button(id: String) -> bool:
	panel.queue_redraw()
	await _frames(1)
	var r: Rect2 = panel.button_screen_rect(id)
	if not r.has_area():
		return false
	var at: Vector2 = r.get_center()
	ed.test_input = {"mouse": ed.screen_to_world(at), "screen": at, "buttons": {LMB: false}}
	await _frames(2)
	ed.test_input = {"mouse": ed.screen_to_world(at), "screen": at, "buttons": {LMB: true}}
	await _frames(2)
	ed.test_input = {"mouse": ed.screen_to_world(at), "screen": at, "buttons": {LMB: false}}
	await _frames(2)
	return true


func _press_key(code: int, ctrl: bool = false) -> void:
	var k: InputEventKey = InputEventKey.new()
	k.keycode = code
	k.pressed = true
	k.ctrl_pressed = ctrl
	ed._input(k)


func _finger(index: int, pos: Vector2, down: bool) -> void:
	var st: InputEventScreenTouch = InputEventScreenTouch.new()
	st.index = index
	st.position = pos
	st.pressed = down
	ed._input(st)


func _finger_move(index: int, pos: Vector2) -> void:
	var sd: InputEventScreenDrag = InputEventScreenDrag.new()
	sd.index = index
	sd.position = pos
	ed._input(sd)


func _at(c: Vector2i) -> Vector2:
	return ed.world_to_screen(World.cell_to_world(c))


func _count(r: Rect2i, tid: int) -> int:
	var n: int = 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if World.get_tile(x, y) == tid:
				n += 1
	return n


## Живые растения, чья клетка земли — в рамке r.
func _plants_in(r: Rect2i) -> int:
	var n: int = 0
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive and r.has_point(World.world_to_cell((p as Plant).global_position)):
			n += 1
	return n


## Домик в рамке с левым верхним углом at: стены и пол из брёвен, крыша из стекла, пол — трава
## (под яблоню), фон внутри, сундук с пятью углями, огонёк носиком вправо, яблоня справа.
func _build_house(at: Vector2i) -> void:
	for x in HOUSE.x:
		World.set_tile(at.x + x, at.y + 4, IDs.T.GRASS)
		World.set_tile(at.x + x, at.y + 5, IDs.T.DIRT)
	for x in 6:
		World.set_tile(at.x + x, at.y, IDs.T.GLASS)
	for y in range(1, 4):
		World.set_tile(at.x, at.y + y, IDs.T.LOG)
		World.set_tile(at.x + 5, at.y + y, IDs.T.LOG)
		for x in range(1, 5):
			World.set_sheath(at + Vector2i(x, y), World.SHEATH_BACK)
	var chest: Chest = put_machine("Chest", at + Vector2i(2, 3), 0) as Chest
	chest.slots[0] = ItemStack.new(IDs.I.COAL, 5)
	put_machine("Ember", at + Vector2i(4, 3), 0)
	World.add_planted("apple", at.x + 7, at.y + 4, Plant.BORN_GROWN)


## Клетки рамки r — те же, что у домика с углом at (зеркально — mirror): блоки и фон.
func _same_cells(at: Vector2i, r: Rect2i, mirror: bool = false) -> bool:
	for y in HOUSE.y:
		for x in HOUSE.x:
			var src: Vector2i = at + Vector2i(x, y)
			var dst: Vector2i = r.position + Vector2i(HOUSE.x - 1 - x if mirror else x, y)
			if World.get_tile_v(src) != World.get_tile_v(dst) or World.sheath_at(src) != World.sheath_at(dst):
				return false
	return true


func _chest_coal(c: Vector2i) -> int:
	var m = World.machines.get(c)
	if not (m is Chest):
		return -1
	var n: int = 0
	for s in (m as Chest).slots:
		if s != null and s.id == IDs.I.COAL:
			n += s.count
	return n


func _ember_dir(c: Vector2i) -> int:
	var m = World.machines.get(c)
	return int(m.dir) if m != null and String(m.kind) == "Ember" else -1


# ------------------------------------------------------------------ ПРОВЕРКИ

func _fill_and_clear() -> void:
	# Семечком — роща на траве: деревья не теснее трёх клеток.
	var a: Vector2i = org + Vector2i(30, 2)
	for x in 12:
		World.set_tile(a.x + x, a.y + 5, IDs.T.GRASS)
	ed.set_tool(MapEditor.Tool.AREA)
	ed.pick(EditorPalette.item(IDs.I.SEED_APPLE))
	await _drag(a, a + Vector2i(11, 4))
	var r: Rect2i = ed.selection
	var lit: bool = not panel._is_off("area_fill")
	await _tap_button("area_fill")
	var trees: int = _plants_in(Rect2i(a.x, a.y + 5, 12, 1))
	ok("«Залить» семечком — роща: деревья через три клетки, не теснее", lit and trees == 4 and note_has("Посажено"),
			"рамка %s, деревьев %d" % [str(r), trees])
	# Всё разом: постройка, блок, вода, обшивка, дерево. Воду наливаем в том же кадре, что чистим, —
	# иначе она растечётся из рамки.
	put_machine("Lever", a + Vector2i(1, 4), 0)
	World.set_tile(a.x + 5, a.y + 4, IDs.T.STONE)
	World.set_sheath(a + Vector2i(6, 3), World.SHEATH_BACK)
	World.set_fluid(a + Vector2i(9, 4), 5)
	var wet0: int = World.fluid_level(a + Vector2i(9, 4))
	ed.area_clear()
	ok("«Очистить» — все слои разом: постройка, блок, вода, обшивка, деревья", wet0 == 5
			and not World.machines.has(a + Vector2i(1, 4)) and World.get_tile_v(a + Vector2i(5, 4)) == IDs.T.AIR
			and World.sheath_at(a + Vector2i(6, 3)) == World.SHEATH_NONE and World.fluid_level(a + Vector2i(9, 4)) == 0
			and _plants_in(Rect2i(a.x, a.y + 5, 12, 1)) == 0,
			"деревьев %d, вода %d" % [_plants_in(Rect2i(a.x, a.y + 5, 12, 1)), World.fluid_level(a + Vector2i(9, 4))])
	ed.area_drop()


func _empty_tab() -> void:
	var tabs: Array = EditorPalette.tabs()
	var last: Dictionary = tabs[tabs.size() - 1]
	ok("в палитре последней — вкладка «Наброски»; альбом пуст — кистей в ней нет",
			String(last["id"]) == EditorPalette.TAB_SKETCHES and String(last["name"]) == "Наброски"
			and EditorPalette.brushes(EditorPalette.TAB_SKETCHES).is_empty() and EditorPalette.icon_of(last["icon"]) != null)


func _copy_house() -> void:
	var at: Vector2i = org + Vector2i(2, 2)
	_build_house(at)
	ed.set_tool(MapEditor.Tool.AREA)
	await _drag(at, at + HOUSE - Vector2i.ONE)
	panel.queue_redraw()
	await _frames(2)
	var bar: bool = panel.button_screen_rect("area_copy").has_area()
	await _tap_button("area_copy")
	var s: Dictionary = Sketches.last()
	ok("«В наброски» на плашке — рамка в альбоме: 9 × 5, сундук и огонёк, яблоня; окно спрашивает имя",
			bar and Sketches.all().size() == 1 and int(s.get("w", 0)) == HOUSE.x and int(s.get("h", 0)) == HOUSE.y
			and (s.get("machines", []) as Array).size() == 2 and (s.get("plants", []) as Array).size() == 1
			and panel.naming() and UI.blocking() and UI.typing() and panel.tab == EditorPalette.TAB_SKETCHES,
			"набросков %d, %s × %s" % [Sketches.all().size(), str(s.get("w")), str(s.get("h"))])
	ok("в строке имени — «Набросок 1», выделено целиком", panel._name_box.line.text == "Набросок 1"
			and panel._name_box.line.has_selection() and panel._name_box.line.get_selected_text() == "Набросок 1",
			panel._name_box.line.text)
	panel.submit_name("Домик")
	await _frames(2)
	ok("имя записано: «Домик»; окно закрыто, мир снова слушает мышь; в палитре — кисть наброска",
			String(Sketches.last()["title"]) == "Домик" and not panel.naming() and not UI.blocking()
			and note_has("Домик") and EditorPalette.brushes(EditorPalette.TAB_SKETCHES).size() == 1,
			String(Sketches.last()["title"]))
	# Окно открыто — мир не рисуется и клавиши инструментов молчат.
	ed.area_copy()
	await _frames(1)
	var tool0: int = ed.tool
	_press_key(KEY_B)
	var silent: bool = panel.naming() and ed.tool == tool0
	panel.cancel_name()
	ok("пока пишут имя, клавиши редактора молчат; Esc — имя «Набросок 2» осталось", silent and not panel.naming()
			and String(Sketches.last()["title"]) == "Набросок 2", String(Sketches.last()["title"]))
	Sketches.remove(int(Sketches.last()["id"]))


func _place_house() -> void:
	var s: Dictionary = Sketches.last()
	var b: Dictionary = EditorPalette.sketch(int(s["id"]))
	panel.pick(b)
	ok("набросок из палитры — кисть; инструмент сам стал кистью", EditorPalette.same(ed.brush(), b)
			and ed.tool == MapEditor.Tool.BRUSH and EditorPalette.name_of(b) == "Набросок «Домик»")
	# Там, куда встанет домик, — камень и рычаг: их сменит набросок.
	var at: Vector2i = org + Vector2i(2, 2)
	var dst: Vector2i = org + Vector2i(14, 2)
	var put: Vector2i = dst + Vector2i(HOUSE.x / 2, HOUSE.y - 1)
	World.set_tile(dst.x + 6, dst.y + 1, IDs.T.STONE)
	put_machine("Lever", dst + Vector2i(1, 1), 0)
	var r: Rect2i = MapEditor.sketch_rect(ed.sketch_now(), put)
	var u0: int = ed._undo.size()
	await _click(put)
	ok("клик — домик встал серединой нижнего ряда в клетку курсора: блоки и фон те же",
			r == Rect2i(dst, HOUSE) and _same_cells(at, r), "рамка %s" % str(r))
	ok("сундук — с тем же углём, огонёк — носиком вправо, яблоня — на своём месте; камень и рычаг ушли",
			_chest_coal(dst + Vector2i(2, 3)) == 5 and _ember_dir(dst + Vector2i(4, 3)) == 0
			and _plants_in(Rect2i(dst.x + 7, dst.y + 4, 1, 1)) == 1 and not World.machines.has(dst + Vector2i(1, 1))
			and World.get_tile_v(dst + Vector2i(6, 1)) == IDs.T.AIR,
			"угля %d, огонёк %d" % [_chest_coal(dst + Vector2i(2, 3)), _ember_dir(dst + Vector2i(4, 3))])
	_press_key(KEY_Z, true)
	await _frames(2)
	var lever = World.machines.get(dst + Vector2i(1, 1))
	ok("Ctrl+Z — как было до вставки: камень и рычаг на месте, домика нет; вставка — один шаг отмены",
			ed._undo.size() == u0 and World.get_tile_v(dst + Vector2i(6, 1)) == IDs.T.STONE
			and lever != null and String(lever.kind) == "Lever" and not World.machines.has(dst + Vector2i(2, 3))
			and _count(Rect2i(dst, HOUSE), IDs.T.LOG) == 0 and _plants_in(Rect2i(dst, HOUSE)) == 0)
	# Домик здесь поставим заново ниже — на пустое место.
	remove_machine(dst + Vector2i(1, 1))
	World.set_tile(dst.x + 6, dst.y + 1, IDs.T.AIR)


func _again_and_flip() -> void:
	var at: Vector2i = org + Vector2i(2, 2)
	var one: Vector2i = org + Vector2i(14, 2)
	var two: Vector2i = org + Vector2i(26, 10)
	await _click(one + Vector2i(HOUSE.x / 2, HOUSE.y - 1))
	await _click(two + Vector2i(HOUSE.x / 2, HOUSE.y - 1))
	ok("ставить можно ещё раз: два домика, оба как нарисован", _same_cells(at, Rect2i(one, HOUSE))
			and _same_cells(at, Rect2i(two, HOUSE)) and _chest_coal(one + Vector2i(2, 3)) == 5
			and _chest_coal(two + Vector2i(2, 3)) == 5)
	var lit: bool = await _tap_button("sk_flip")
	var three: Vector2i = org + Vector2i(40, 10)
	await _click(three + Vector2i(HOUSE.x / 2, HOUSE.y - 1))
	ok("«⇆» — зеркально: стена слева стала справа, огонёк носиком влево, яблоня — с другой стороны",
			lit and ed.sketch_flip and _same_cells(at, Rect2i(three, HOUSE), true)
			and _chest_coal(three + Vector2i(HOUSE.x - 1 - 2, 3)) == 5 and _ember_dir(three + Vector2i(HOUSE.x - 1 - 4, 3)) == 2
			and _plants_in(Rect2i(three.x + HOUSE.x - 1 - 7, three.y + 4, 1, 1)) == 1,
			"огонёк %d" % _ember_dir(three + Vector2i(HOUSE.x - 1 - 4, 3)))
	_press_key(KEY_F)
	ok("F — снова как нарисован", not ed.sketch_flip)


func _reload() -> void:
	var before: Dictionary = Sketches.last()
	Sketches._cache_path = ""   # как после перезапуска: альбом читается из файла заново
	var after: Dictionary = Sketches.last()
	ok("альбом переживает перезапуск: имя, размер, клетки, постройки и деревья те же",
			not after.is_empty() and String(after["title"]) == "Домик" and int(after["w"]) == HOUSE.x
			and (after["tiles"] as PackedByteArray) == (before["tiles"] as PackedByteArray)
			and (after["sheath"] as PackedByteArray) == (before["sheath"] as PackedByteArray)
			and (after["machines"] as Array).size() == 2 and (after["plants"] as Array).size() == 1
			and FileAccess.file_exists(Sketches.path()))


func _paste_and_finger() -> void:
	ed.pick(EditorPalette.tile(IDs.T.STONE))
	ed.set_tool(MapEditor.Tool.AREA)
	_press_key(KEY_V, true)
	ok("Ctrl+V — последний набросок у курсора, кистью", EditorPalette.is_sketch(ed.brush())
			and ed.tool == MapEditor.Tool.BRUSH and int(ed.brush()["id"]) == int(Sketches.last()["id"]))
	# Палец ведёт набросок, а ставит — когда убран (сенсорное управление включено, как на телефоне).
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	var touch0: bool = tc.enabled if tc != null else false
	if tc != null:
		tc.set_enabled(true)
	var spot: Vector2i = org + Vector2i(48, 2)
	var put: Vector2i = spot + Vector2i(HOUSE.x / 2, HOUSE.y - 1)
	ed.test_input = {}   # указатель — пальцы, а не мышь сценария
	_view(put)
	await _frames(2)
	var p0: Vector2 = _at(put + Vector2i(-6, 0))
	_finger(0, p0, true)
	await _frames(5)
	var moving: bool = _count(Rect2i(spot, HOUSE), IDs.T.LOG) == 0
	for i in range(1, 7):
		_finger_move(0, _at(put + Vector2i(-6 + i, 0)))
		await _frames(1)
	var held: bool = _count(Rect2i(spot, HOUSE), IDs.T.LOG) == 0
	_finger(0, _at(put), false)
	await _frames(4)
	ok("палец: набросок едет за пальцем и встаёт, когда палец убран", tc != null and moving and held
			and _same_cells(org + Vector2i(2, 2), Rect2i(spot, HOUSE)), "брёвен в рамке %d" % _count(Rect2i(spot, HOUSE), IDs.T.LOG))
	if tc != null:
		tc.set_enabled(touch0)
	_view(org + Vector2i(10, 6))
	await _frames(2)


func _rename_and_delete() -> void:
	var id: int = int(Sketches.last()["id"])
	ed.pick(EditorPalette.sketch(id))
	panel.open_tab(EditorPalette.TAB_SKETCHES)
	panel._lay_sig = 0
	panel.queue_redraw()
	await _frames(2)
	var shown: bool = panel.button_screen_rect("sk_rename").has_area() and panel.button_screen_rect("sk_delete").has_area()
	await _tap_button("sk_rename")
	var asked: bool = panel.naming() and panel._name_box.line.text == "Домик"
	panel.submit_name("  Домик   с   садом  ")
	ok("у выбранного наброска — «Имя» и «Удалить»; «Имя» — новое имя, без лишних пробелов", shown and asked
			and String(Sketches.find(id)["title"]) == "Домик с садом", String(Sketches.find(id).get("title", "")))
	await _tap_button("sk_delete")
	var first: bool = not Sketches.find(id).is_empty() and note_has("ещё раз")
	await _tap_button("sk_delete")
	ok("«Удалить» — с двух нажатий: набросок ушёл из альбома, кисть и ячейка быстрого ряда пустые",
			first and Sketches.find(id).is_empty() and ed.brush().is_empty()
			and EditorPalette.brushes(EditorPalette.TAB_SKETCHES).is_empty())


func _empty_frame() -> void:
	ed.set_tool(MapEditor.Tool.AREA)
	var a: Vector2i = org + Vector2i(2, 14)
	await _drag(a, a + Vector2i(3, 2))
	ed.last_deny = ""
	var id: int = ed.area_copy()
	ok("пустую рамку в наброски не берут — и говорят почему", id == 0 and Sketches.all().is_empty()
			and ed.last_deny.contains("пусто") and not panel.naming(), ed.last_deny)


## Канатка (ADR-011, «Наброски»): канаты и гондола переживают отмену и едут в наброске. Опоры —
## на каменном полу под площадкой домиков, вставка — правее, над ней.
func _cable() -> void:
	var cw: Cableway = World.cableway
	var floor_y: int = org.y + 16
	for x in range(org.x + 2, org.x + 25):
		World.set_tile(x, floor_y, IDs.T.STONE)
	var p1: Vector2i = Vector2i(org.x + 4, floor_y - 1)
	var p2: Vector2i = Vector2i(org.x + 12, floor_y - 1)
	ed.sketch_flip = false
	ed.set_tool(MapEditor.Tool.BRUSH)
	ed.pick(EditorPalette.item(IDs.I.PYLON))
	await _click(p1)
	await _click(p2)
	ok("две опоры кистью — канат натянулся сам (трос в мастерской из воздуха)",
			World.machines.has(p1) and World.machines.has(p2) and cw.linked(p1).has(p2), str(cw.linked(p2)))
	# Кисть-гондола по самой опоре вешает гондолу (а не зовёт её, как «Рука»).
	ed.pick(EditorPalette.item(IDs.I.GONDOLA))
	var u0: int = ed._undo.size()
	await _click(p1)
	var hung: bool = not cw.cabin_on_line(p1).is_empty()
	ed.undo()
	var gone: bool = cw.cabin_on_line(p1).is_empty()
	ed.redo()
	ok("гондола кистью по опоре повешена и это шаг отмены: Ctrl+Z снимает её, повтор вешает снова", hung and gone
			and ed._undo.size() == u0 + 1 and not cw.cabin_on_line(p1).is_empty(),
			"повесили %s, сняли %s, шагов %d → %d" % [str(hung), str(gone), u0, ed._undo.size()])
	# Ластик по опоре снимает её вместе с канатом и гондолой — отмена возвращает всё.
	ed.set_tool(MapEditor.Tool.ERASER)
	var size0: int = ed.sizes[MapEditor.Tool.ERASER]
	ed.sizes[MapEditor.Tool.ERASER] = 1
	await _click(p2)
	var erased: bool = not World.machines.has(p2) and not cw.linked(p1).has(p2) and cw.cabin_on_line(p1).is_empty()
	ed.undo()
	ok("ластик по опоре снял канат и гондолу; Ctrl+Z вернул опору с канатом и гондолой", erased
			and World.machines.has(p2) and cw.linked(p1).has(p2) and not cw.cabin_on_line(p1).is_empty(),
			"стёрто %s, канаты %s" % [str(erased), str(cw.linked(p1))])
	await _click(p1 + Vector2i(0, -1))
	var cab_gone: bool = cw.cabin_on_line(p1).is_empty() and World.machines.has(p1) and cw.linked(p1).has(p2)
	ed.undo()
	ok("ластик по кабинке снимает гондолу, опоры и канат целы; отмена возвращает её", cab_gone
			and not cw.cabin_on_line(p1).is_empty())
	ed.sizes[MapEditor.Tool.ERASER] = size0
	# Набросок: рамка с опорами, полом и гондолой.
	var src: Rect2i = Rect2i(org.x + 3, floor_y - 3, 11, 4)
	ed.set_tool(MapEditor.Tool.AREA)
	await _drag(src.position, src.end - Vector2i.ONE)
	var id: int = ed.area_copy()
	if panel.naming():
		panel.cancel_name()
	var s: Dictionary = Sketches.find(id)
	ok("набросок берёт канат между опорами и гондолу на нём", id > 0 and ed.selection == src
			and (s.get("ropes", []) as Array).size() == 1 and (s.get("cabins", []) as Array).size() == 1,
			"рамка %s, канаты %s, гондолы %s" % [str(ed.selection), str(s.get("ropes")), str(s.get("cabins"))])
	ed.area_drop()
	ed.pick(EditorPalette.sketch(id))
	var dst: Vector2i = Vector2i(org.x + 13, org.y + 9)
	var put: Vector2i = dst + Vector2i(src.size.x / 2, src.size.y - 1)
	var q1: Vector2i = dst + (p1 - src.position)
	var q2: Vector2i = dst + (p2 - src.position)
	var u1: int = ed._undo.size()
	await _click(put)
	var cab: Dictionary = cw.cabin_on_line(q1)
	ok("вставка: канат между новыми опорами, гондола у той же станции; старая канатка цела",
			cw.linked(q1).has(q2) and not cab.is_empty() and cw.cabin_stop(cab) == q1 and cw.linked(p1).has(p2)
			and ed._undo.size() == u1 + 1, "канаты %s" % str(cw.linked(q1)))
	ed.undo()
	ok("Ctrl+Z — вставки нет: ни опор, ни каната, ни гондолы; старая канатка на месте",
			not World.machines.has(q1) and not World.machines.has(q2) and cw.linked(q1).is_empty()
			and cw.linked(p1).has(p2) and not cw.cabin_on_line(p1).is_empty())
	ed.sketch_flip = true
	await _click(put)
	var cab2: Dictionary = cw.cabin_on_line(q1)
	ok("«⇆» — зеркально: канат между опорами, гондола — у другой станции", cw.linked(q1).has(q2)
			and not cab2.is_empty() and cw.cabin_stop(cab2) == q2,
			str(cw.cabin_stop(cab2)) if not cab2.is_empty() else "гондолы нет")
	ed.sketch_flip = false
	Sketches._cache_path = ""   # как после перезапуска
	var again: Dictionary = Sketches.find(id)
	ok("альбом из файла помнит канат и гондолу", not again.is_empty()
			and (again.get("ropes", []) as Array) == (s.get("ropes", []) as Array)
			and (again.get("cabins", []) as Array) == (s.get("cabins", []) as Array))
	Sketches.remove(id)
