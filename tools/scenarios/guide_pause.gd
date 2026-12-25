extends ScenarioBase
## Причина паузы грядки (C3, #317). Строка из факта устройства.
## Координаты стены — только если Beams.break_points честно знает клетку.


func run() -> void:
	player.invuln = 1.0e9
	var hud: HUD = UI.hud
	ok("HUD на месте", hud != null)
	if hud == null:
		finish()
		return
	Game.help_hidden = false
	Game.time_of_day = 0.30
	hud._guide_work = null
	# Котик — на точке старта: под лианой Большого дерева (docs/home-yard.md). Строка «как лезть»
	# шаг на плашке не закрывает: над лианой своя метка.
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	# Рука пустая, прицел — на самом герое: прошлый сценарий в прогоне оставляет мышь
	# где угодно, и «ПКМ — поставить» перебивает причину паузы на плашке.
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			break
	aim(player.global_position)
	var origin: Vector2i = Game.base_mark_cell() + Vector2i(6, 0)
	_air(origin.x - 2, 0, origin.x + 8, origin.y + 3)
	# Коллектор стенда встаёт в четырёх клетках левее грядки — под край ствола Большого дерева
	# (docs/home-yard.md): стенду нужно небо и над ним.
	_air(origin.x - 5, 0, origin.x - 3, origin.y - 1)
	ok("грядка для паузы", MachineBase.place_machine("SporeBed", origin))
	var bed: SporeBed = World.machines.get(origin) as SporeBed
	if bed == null:
		finish()
		return
	# Каркас и дверь уже есть, иначе шаг ещё не про луч.
	World.set_tile(origin.x - 2, origin.y, IDs.T.ROOM_PANEL)
	World.set_tile(origin.x - 2, origin.y - 1, IDs.T.DOOR)
	Game.guide_latch = 3
	_flush()
	await _frames(hud, 3)
	ok("без луча днём: «Нет белого луча»", hud.guide_pause == "Нет белого луча",
			"«%s»" % hud.guide_pause)
	ok("плашка равна причине", hud.plate_text() == "Нет белого луча", "«%s»" % hud.plate_text())
	# Стена на пути белого. Координата — клетка стены, не догадка.
	var col_cell: Vector2i = origin + Vector2i(-4, 0)
	World.set_tile(col_cell.x, col_cell.y, IDs.T.AIR)
	ok("коллектор для стены", MachineBase.place_machine("Collector", col_cell), str(col_cell))
	var col: Collector = World.machines.get(col_cell) as Collector
	if col == null:
		finish()
		return
	col.dir = 0
	# Стена сразу за коллектором. Каркас на origin-2 не трогаем: без него шаг
	# падает ниже луча и причина паузы обнуляется.
	var wall: Vector2i = col_cell + Vector2i(1, 0)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	World.set_tile(origin.x - 2, origin.y, IDs.T.ROOM_PANEL)
	col._check_sky()
	_flush()
	var want: String = "Луч перекрыт: стена (%d, %d)" % [wall.x, wall.y]
	var saw_wall: bool = await wait_until(func() -> bool: return hud.guide_pause == want, 1.5)
	var pts: String = ""
	if World.beams != null:
		for p in World.beams.break_points:
			if str(p.get("reason", "")) == "wall" and (int(p.get("color", 0)) & 7) == 7:
				pts += str(p.get("cell")) + " "
	ok("стена из break_points", saw_wall, "«%s»" % hud.guide_pause)
	col.dir = 2
	World.set_tile(col_cell.x - 1, col_cell.y, IDs.T.STONE)
	_flush()
	ok("обрыв луча в противоположную сторону не объясняет остановку", hud._guide_white_wall(bed).x < 0)
	ok("карточка указывает на развёрнутый коллектор", await wait_until(func() -> bool:
		return (hud.card_text == "Поверни коллектор к грядке" and hud.card_at == col.global_position
				and hud.guide_plate.contains("Правая кнопка мыши")), 1.5), hud.card_text)
	var was_touch := UI.touch_on
	UI.touch_on = true
	ok("на телефоне назван поворот тапом в режиме стройки", await wait_until(func() -> bool:
		return hud.guide_plate == "«Строить» · тап по коллектору", 1.5), hud.guide_plate)
	UI.touch_on = was_touch
	World.set_tile(col_cell.x, col_cell.y - 2, IDs.T.STONE)
	ok("крыша над коллектором даёт отдельную подсказку", await wait_until(func() -> bool:
		return hud.card_text == "Открой небо над коллектором", 1.5), hud.card_text)
	World.set_tile(col_cell.x, col_cell.y - 2, IDs.T.AIR)
	col.dir = 0
	World.set_tile(wall.x, wall.y, IDs.T.AIR)
	World.set_tile(origin.x - 2, origin.y, IDs.T.AIR)
	World.set_tile(origin.x - 1, origin.y, IDs.T.ROOM_PANEL)
	col._check_sky()
	_flush()
	ok("панель вплотную к грядке преградила свет", not bed.lit
			and hud._guide_white_wall(bed) == origin + Vector2i.LEFT)
	await _recover(hud, bed, origin + Vector2i.LEFT)
	World.set_tile(origin.x - 2, origin.y, IDs.T.ROOM_PANEL)
	bed.tray = Balance.SPORE_BED_TRAY
	var saw_full: bool = await wait_until(func() -> bool:
		return hud.guide_pause == "Выход полон — забери", 1.5)
	ok("полный лоток: «Выход полон — забери»", saw_full, "«%s»" % hud.guide_pause)
	bed.tray = 0
	Game.time_of_day = Balance.NIGHT_START + 0.02
	_flush()
	var saw_night: bool = await wait_until(func() -> bool:
		return hud.guide_pause == "Ночь: свет гаснет", 1.5)
	ok("ночь: «Ночь: свет гаснет»", saw_night, "«%s»" % hud.guide_pause)
	Game.time_of_day = 0.30
	finish()


## Восстановление обычным вводом (#318): перекрывшую луч панель снимают копкой ЛКМ
## пустой рукой — белый снова на грядке, причина паузы уходит, панель в рюкзаке.
## Раньше этот шаг замеряли только по коду: стенд пробовал ЛКМ и X, а не копку.
func _recover(hud: HUD, bed: SporeBed, blocker: Vector2i) -> void:
	var was_pos: Vector2 = player.global_position
	var stand: Vector2i = blocker + Vector2i.LEFT
	# Пол и под панелью, и под грядкой: стенд вырыт на три клетки вниз, и выпавшая панель иногда
	# скатывалась туда, дальше притяжения героя.
	for dx in 4:
		World.set_tile(stand.x + dx, stand.y + 1, IDs.T.STONE)
	stand_at_cell(stand)
	player.vel = Vector2.ZERO
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			break
	var panels0: int = player.inv.count_of(IDs.I.PANEL)
	aim(World.cell_to_world(blocker))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_LEFT)
	var dug: bool = await wait_until(func() -> bool: return World.get_tile_v(blocker) == IDs.T.AIR,
			DB.tile_hard(IDs.T.ROOM_PANEL) * 1.5 + 2.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	_flush()
	var relit: bool = await wait_until(func() -> bool: return bed.lit, 2.0)
	ok("панель снята ЛКМ — белый снова на грядке", dug and relit,
			"плитка %d, lit %s" % [World.get_tile_v(blocker), str(bed.lit)])
	var cleared: bool = await wait_until(func() -> bool:
		return not hud.guide_pause.begins_with("Луч перекрыт") and hud.guide_pause != "Нет белого луча", 1.5)
	ok("причина паузы ушла вместе с перекрытием", cleared, "«%s»" % hud.guide_pause)
	var back: bool = await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.PANEL) > panels0, 3.0)
	ok("снятая панель вернулась в рюкзак", back, "%d → %d" % [panels0, player.inv.count_of(IDs.I.PANEL)])
	clear_input()
	World.set_tile(blocker.x, blocker.y, IDs.T.ROOM_PANEL)
	for dx in 4:
		World.set_tile(stand.x + dx, stand.y + 1, IDs.T.AIR)
	player.global_position = was_pos
	player.vel = Vector2.ZERO
	_flush()


func _air(x0: int, y0: int, x1: int, y1: int) -> void:
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			if World.in_bounds(x, y):
				World.set_tile(x, y, IDs.T.AIR)


func _flush() -> void:
	if World.beams != null:
		World.beams.note_machines()
		World.beams.rebuild()


func _frames(hud: HUD, n: int) -> void:
	var f0: int = hud.stat_frames
	await wait_until(func() -> bool: return hud.stat_frames >= f0 + n, 5.0)
