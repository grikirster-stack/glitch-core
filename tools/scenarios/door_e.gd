extends ScenarioBase
## E у двери рядом с постройкой (docs/video_farm_motion.md, «Что нашла съёмка»: «дверь рядом с
## постройками не открыть клавишей E: постройка в 2,5 клетки перехватывает нажатие»). Цель E —
## то, на что показали; иначе — ближайшее к герою, и дверь в этом споре наравне с постройками.
##
## Проверки на площадке базы: котик вплотную к закрытой двери, сундук за две клетки с другой
## стороны — цель E дверь, подсказка HUD «открыть дверь», E открывает её; котик в проёме
## открытой двери, сундук за две клетки — цель сундук (дверь с котиком в проёме не закрыть), E
## открывает сундук; котик у сундука, дверь дальше — цель сундук; в проёме, а построек рядом нет — цель
## дверь, подсказка «закрыть дверь», E говорит «Пересекается с героем», дверь открыта.

var _notices: Array = []


func run() -> void:
	player.invuln = 1.0e9
	var floor_y: int = stand_in_corridor(2)
	await wait(0.3)
	var row: int = floor_y - 1
	var x0: int = _free_x(row)
	ok("на площадке базы есть место без построек и терминалов", x0 >= 0, str(x0))
	if x0 < 0:
		finish()
		return
	# Дверь в две клетки высотой (котик выше клетки), сундук — через две клетки левее неё.
	var door: Vector2i = Vector2i(x0 + 6, row)
	var chest_cell: Vector2i = Vector2i(x0 + 3, row)
	for y in range(row - 3, row + 1):
		for x in range(x0, x0 + 10):
			World.set_tile(x, y, IDs.T.AIR)
	World.set_tile(door.x, row, IDs.T.DOOR)
	World.set_tile(door.x, row - 1, IDs.T.DOOR)
	ok("сундук поставлен за две клетки от двери", MachineBase.place_machine("Chest", chest_cell))
	var ch: Chest = World.machines.get(chest_cell) as Chest
	if ch == null:
		finish()
		return
	ch.receive_item(IDs.I.STONE, 2)
	player.inv.selected = empty_slot()
	Game.notification.connect(_on_note)

	# 1. Котик вплотную к закрытой двери, сундук — в радиусе E с другой стороны.
	await _stand(Vector2i(door.x - 1, row))
	var p: Vector2 = player.global_position
	var dd: float = World.cell_to_world(door).distance_to(p)
	var cd: float = ch.global_position.distance_to(p)
	ok("котик в радиусе E и двери, и сундука (к двери ближе)",
			dd < Player.E_MACHINE and cd < Player.E_MACHINE and dd < cd, "до двери %.0f px, до сундука %.0f px" % [dd, cd])
	var tg: Dictionary = player.interact_target()
	ok("цель E — дверь, а не сундук в двух клетках", tg.get("kind", "") == Player.ET_DOOR and tg.get("cell") == door, str(tg))
	ok("подсказка HUD — «открыть дверь»", UI.hud.hint_text == HUD.HINT_DOOR_OPEN, "«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("E открыла дверь, сундук не открылся", World.get_tile_v(door) == IDs.T.DOOR_OPEN and not UI.panel.visible,
			"клетка %d, окно %s" % [World.get_tile_v(door), str(UI.panel.visible)])

	# 2. Котик в проёме открытой двери, сундук за две клетки по другую сторону (первый — в трёх,
	# E до него не дотягивается): дверь с котиком в проёме не закрыть — E сундуку.
	World.set_tile(door.x, row - 1, IDs.T.DOOR_OPEN)
	var right_cell: Vector2i = door + Vector2i(2, 0)
	ok("второй сундук — за две клетки по другую сторону двери", MachineBase.place_machine("Chest", right_cell))
	var ch2: Chest = World.machines.get(right_cell) as Chest
	await _stand(door)
	tg = player.interact_target()
	ok("котик в проёме открытой двери — цель E сундук", ch2 != null and tg.get("kind", "") == Player.ET_CHEST
			and tg.get("node") == ch2, str(tg))
	await _press_e()
	ok("E открыла сундук, а не «Пересекается с героем»", UI.panel.visible and UI.panel.chest == ch2
			and not _noted(Player.DENY_HERO) and World.get_tile_v(door) == IDs.T.DOOR_OPEN, str(_notices))
	if UI.panel.visible:
		UI.panel.close()
	await wait(0.2)

	# 3. Котик у самого сундука, дверь дальше — ближе сундук.
	World.set_tile(door.x, row, IDs.T.DOOR)
	World.set_tile(door.x, row - 1, IDs.T.DOOR)
	await _stand(Vector2i(chest_cell.x + 1, row))
	tg = player.interact_target()
	ok("котик у сундука, дверь дальше — цель E сундук", tg.get("kind", "") == Player.ET_CHEST, str(tg))

	# 4. Построек рядом нет, котик в проёме: дверь — запасная цель, закрыть её нельзя.
	drop_machine(ch)
	if ch2 != null:
		drop_machine(ch2)
	World.set_tile(door.x, row, IDs.T.DOOR_OPEN)
	World.set_tile(door.x, row - 1, IDs.T.DOOR_OPEN)
	await _stand(door)
	tg = player.interact_target()
	ok("построек нет — цель E дверь, подсказка «закрыть дверь»", tg.get("kind", "") == Player.ET_DOOR
			and UI.hud.hint_text == HUD.HINT_DOOR_CLOSE, "%s «%s»" % [str(tg), UI.hud.hint_text])
	_notices.clear()
	await _press_e()
	ok("E в проёме: «Пересекается с героем», дверь открыта", _noted(Player.DENY_HERO)
			and World.get_tile_v(door) == IDs.T.DOOR_OPEN, str(_notices))
	World.set_tile(door.x, row, IDs.T.AIR)
	World.set_tile(door.x, row - 1, IDs.T.AIR)
	finish()


## Первый столбец площадки базы, где десять клеток на ровном полу без построек и терминалов,
## а ближайший терминал не дотягивается до мест, где встанет котик (терминалы базы — в шести
## клетках по обе стороны от ядра).
func _free_x(row: int) -> int:
	var bx: int = World.beacon_cell.x
	for x in range(bx + 2, bx + 12):
		var clear: bool = true
		for dx in range(-1, 11):
			var c: Vector2i = Vector2i(x + dx, row)
			for dy in range(-3, 1):
				if World.machines.has(c + Vector2i(0, dy)) or World.terminals.has(c + Vector2i(0, dy)):
					clear = false
			if dx >= 0 and dx < 10 and not World.is_solid_cell(Vector2i(x + dx, row + 1)):
				clear = false
		if clear and (Game.core_cell.x < 0 or absi(Game.core_cell.x - (x + 5)) > 9):
			return x
	return -1


func _stand(cell: Vector2i) -> void:
	stand_at_cell(cell)
	# Курсор далеко вверху — ни на чём: цель выбирается по близости.
	aim(player.global_position + Vector2(0, -300))
	await wait(0.3)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.3)


func _noted(part: String) -> bool:
	for n in _notices:
		if String(n).contains(Tr.s(part)):
			return true
	return false


func _on_note(text: String, _color: Color) -> void:
	_notices.append(text)
