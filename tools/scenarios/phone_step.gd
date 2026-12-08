extends ScenarioBase
## Телефон: котик сам запрыгивает на ступеньку (docs/kids-controls.md). В Minecraft на
## телефоне герой, упёршись в блок, запрыгивает на него сам; у нас для каждой кочки нужна
## была кнопка «прыжок» или джойстик вверх.
##  * идёт на ступеньку в клетку высотой — запрыгивает сам, низким прыжком, и идёт дальше;
##  * лесенку из трёх ступенек проходит без кнопки «прыжок»;
##  * стенку в две клетки сам не берёт (её берут кнопкой); под низким потолком не прыгает;
##  * на снежную горку и на полублок шагает, как раньше, без прыжка: это тоже «твёрдые
##    клетки», и по клеткам котик прыгал бы перед каждой;
##  * налево — так же, как направо; в мире, где правила не дают запрыгнуть и на клетку,
##    на месте не скачет;
##  * сразу за ступенькой лава или обрыв глубже безопасного падения — сам не прыгает
##    (бортик у лавы останавливает котика, как на компьютере), кнопкой — прыгает; за
##    ступенькой яма в три клетки — прыгает;
##  * пока палец копает блок перед носом — не прыгает;
##  * свой прыжок остаётся высоким, и у ступеньки тоже;
##  * «Ступеньки: кнопкой» на странице «Управление» выключает; кнопка видна только на
##    телефоне, пишет профиль, идущая игра слушается сразу; строка справки про ступеньку
##    при «кнопкой» называет кнопку «прыжок», а не обещает, что котик запрыгнет сам;
##  * на компьютере автопрыжка нет.

## Клетки коридора у базы (от ядра вправо): герой и первая клетка преграды.
const HERO: int = 9
const STEP: int = 12

var _bx: int = 0
var _row: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	var base: int = stand_in_corridor(3)
	_row = base - 1
	_bx = World.beacon_cell.x
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление есть", tc != null)
	if tc == null:
		finish()
		return
	var step0: bool = Profile.read_auto_step()
	Profile.write_auto_step(true)
	player.auto_step = true
	tc.set_enabled(true)
	tc.build_mode = false
	player.inv.selected = empty_slot()
	await _single_step()
	await _stairs()
	await _too_high()
	await _low_ceiling()
	await _snow_shapes()
	await _leftwards()
	await _weak_jump()
	await _danger_behind()
	await _digging()
	await _own_jump()
	await _setting(tc)
	await _desktop(tc)
	Profile.write_auto_step(step0)
	player.auto_step = step0
	_clear()
	clear_input()
	finish()


func _cell(dx: int, up: int = 0) -> Vector2i:
	return Vector2i(_bx + dx, _row - up)


## Расчистить коридор и воздух над ним: от героя до конца площадки базы, пять клеток вверх.
func _clear() -> void:
	for dx in range(HERO - 2, 18):
		for up in range(0, 6):
			remove_machine(_cell(dx, up))
			World.set_tile(_bx + dx, _row - up, IDs.T.AIR)


func _stone(dx: int, up: int = 0) -> void:
	World.set_tile(_bx + dx, _row - up, IDs.T.STONE)


func _stand(dx: int) -> void:
	clear_input()
	player.global_position = Vector2(float((_bx + dx) * World.TILE) + 8.0, float((_row + 1) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.3)


func _hero_cell() -> Vector2i:
	return World.world_to_cell(player.global_position)


## Идти вправо до secs игровых секунд (или пока arrived не скажет «дошёл»); вернуть, на
## сколько px герой поднимался выше старта. Котик пробегает клетку за десятую долю секунды,
## так что без «дошёл» он убежал бы с площадки базы на дикий склон.
func _walk_right(secs: float, arrived: Callable = Callable()) -> float:
	return await _walk(KEY_D, secs, arrived)


func _walk(key: int, secs: float, arrived: Callable = Callable()) -> float:
	var y0: float = player.global_position.y
	var top: float = y0
	hold(key)
	var t0: float = now()
	while now() - t0 < secs:
		top = minf(top, player.global_position.y)
		if arrived.is_valid() and arrived.call():
			break
		await get_tree().physics_frame
	release(key)
	await wait(0.25)
	return y0 - top


## Герой стоит на земле в ряду на up клеток выше коридора, не левее клетки dx.
func _on_top(dx: int, up: int) -> bool:
	var c: Vector2i = _hero_cell()
	return player.on_ground and c.y == _row - up and c.x >= _bx + dx


func _single_step() -> void:
	_clear()
	for dx in range(STEP, 18):
		_stone(dx)
	await _stand(HERO)
	ok("телефон: герой за сенсорным экраном", player.uses_touch())
	var hops0: int = player.auto_steps
	var rise: float = await _walk_right(1.5, func() -> bool: return _on_top(STEP + 2, 1))
	var c: Vector2i = _hero_cell()
	ok("упёрся в ступеньку в клетку — запрыгнул сам и идёт дальше", player.auto_steps == hops0 + 1 and _on_top(STEP + 2, 1),
			"прыжков %d, клетка %s, ступенька с %d" % [player.auto_steps - hops0, str(c), _bx + STEP])
	ok("прыжок на ступеньку низкий: выше клетки, ниже двух", rise > float(World.TILE) and rise < float(World.TILE) * 2.0,
			"подъём %.1f px" % rise)


func _stairs() -> void:
	_clear()
	for k in 3:
		for up in range(0, k + 1):
			_stone(STEP + k, up)
	for dx in range(STEP + 3, 18):
		for up in range(0, 3):
			_stone(dx, up)
	await _stand(HERO)
	var hops0: int = player.auto_steps
	await _walk_right(3.0, func() -> bool: return _on_top(STEP + 3, 3))
	var c: Vector2i = _hero_cell()
	ok("лесенку из трёх ступенек котик проходит без кнопки «прыжок»", player.auto_steps == hops0 + 3
			and _on_top(STEP + 3, 3), "прыжков %d, клетка %s, верх лесенки — ряд %d" % [
			player.auto_steps - hops0, str(c), _row - 3])


func _too_high() -> void:
	_clear()
	for dx in range(STEP, STEP + 3):
		_stone(dx, 0)
		_stone(dx, 1)
	await _stand(HERO)
	var hops0: int = player.auto_steps
	await _walk_right(1.0)
	var c: Vector2i = _hero_cell()
	ok("стенку в две клетки сам не берёт: стоит перед ней", player.auto_steps == hops0 and c.y == _row
			and c.x == _bx + STEP - 1 and player.touching_wall(1), "прыжков %d, клетка %s" % [
			player.auto_steps - hops0, str(c)])


func _low_ceiling() -> void:
	_clear()
	_stone(STEP)
	_stone(STEP + 1)
	_stone(STEP, 2)        # над ступенькой — потолок: встать в рост негде
	await _stand(HERO)
	var hops0: int = player.auto_steps
	await _walk_right(1.0)
	ok("над ступенькой потолок — не прыгает", player.auto_steps == hops0 and _hero_cell().y == _row,
			"прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])
	_clear()
	_stone(STEP)
	_stone(STEP + 1)
	_stone(STEP - 1, 2)    # над головой героя у ступеньки — потолок: подпрыгнуть некуда
	await _stand(HERO)
	hops0 = player.auto_steps
	await _walk_right(1.0)
	ok("над головой потолок — не прыгает", player.auto_steps == hops0 and _hero_cell().y == _row,
			"прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])


## Снежная горка и полублок для луча и мобов — целые клетки, но герой ходит по их
## настоящей поверхности и на полклетки шагает сам (World.move_hero). Прыгать тут незачем.
func _snow_shapes() -> void:
	_clear()
	World.set_tile(_bx + STEP, _row, IDs.T.SNOW_HALF)
	for dx in range(STEP + 1, 18):
		_stone(dx)
	await _stand(HERO)
	var hops0: int = player.auto_steps
	await _walk_right(1.5, func() -> bool: return _on_top(STEP + 2, 1))
	ok("полублок и клетка за ним — две ступеньки по полклетки: шагает сам, без прыжка",
			player.auto_steps == hops0 and _on_top(STEP + 2, 1), "прыжков %d, клетка %s" % [
			player.auto_steps - hops0, str(_hero_cell())])
	_clear()
	World.set_tile(_bx + STEP, _row, IDs.T.SNOW_RAMP_R)
	for dx in range(STEP + 1, 18):
		_stone(dx)
	await _stand(HERO)
	hops0 = player.auto_steps
	await _walk_right(1.5, func() -> bool: return _on_top(STEP + 2, 1))
	ok("на снежную горку въезжает шагом, без прыжка", player.auto_steps == hops0 and _on_top(STEP + 2, 1),
			"прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])
	# Клетка с полублоком сверху — полторы клетки: низкий прыжок туда не достаёт, и котик не скачет.
	_clear()
	for dx in range(STEP, 18):
		_stone(dx)
	World.set_tile(_bx + STEP, _row - 1, IDs.T.SNOW_HALF)
	await _stand(HERO)
	hops0 = player.auto_steps
	await _walk_right(1.0)
	ok("полторы клетки (блок и полублок на нём) сам не берёт", player.auto_steps == hops0 and _hero_cell().y == _row,
			"прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])


func _leftwards() -> void:
	_clear()
	for dx in range(HERO - 2, STEP):
		_stone(dx)
	await _stand(STEP + 3)
	var hops0: int = player.auto_steps
	var left_top: Callable = func() -> bool:
		var c: Vector2i = _hero_cell()
		return player.on_ground and c.y == _row - 1 and c.x <= _bx + STEP - 3
	await _walk(KEY_A, 1.5, left_top)
	ok("налево — так же: запрыгнул на ступеньку сам", player.auto_steps == hops0 + 1 and left_top.call(),
			"прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])


## Правила мира сервера: прыжок вдвое слабее, гравитация вдвое тяжелее — на клетку не
## запрыгнуть и кнопкой. Котик у ступеньки стоит, а не скачет на месте (и не шумит).
func _weak_jump() -> void:
	_clear()
	for dx in range(STEP, 18):
		_stone(dx)
	await _stand(HERO)
	var pack0: Dictionary = WorldPack.data
	var weak: Dictionary = WorldPack.defaults()
	weak["rules"]["jump"] = 0.5
	weak["rules"]["gravity"] = 2.0
	WorldPack.data = weak
	var hops0: int = player.auto_steps
	var rise: float = await _walk_right(1.0)
	WorldPack.data = pack0
	ok("мир со слабым прыжком: у ступеньки стоит, на месте не скачет", player.auto_steps == hops0 and rise < 1.0
			and _hero_cell().y == _row, "прыжков %d, подъём %.1f px" % [player.auto_steps - hops0, rise])
	await wait(0.2)


## Сразу за ступенькой опасно — лава или глубокий обрыв: сам котик туда не запрыгивает.
## Палец ведёт джойстик, и отпустить его ребёнок не успеет; кнопкой «прыжок» — пожалуйста.
func _danger_behind() -> void:
	var floor_row: int = _row + 1
	var pit_x: int = _bx + STEP + 1
	var depth: int = int(Balance.FALL_SAFE_TILES) + 2
	var kept: Array = []
	for k in depth + 1:
		kept.append(World.get_tile(pit_x, floor_row + k))
	var kept_far: int = World.get_tile(pit_x + 1, floor_row)
	# Бортик в клетку, за ним — лава в полу: сразу за бортиком и через клетку от него. Прыжок
	# несёт котика на две клетки от края ступеньки — узкий бортик он перелетел бы.
	var hops0: int = 0
	for far in [0, 1]:
		_clear()
		_stone(STEP)
		World.set_tile(pit_x + int(far), floor_row, IDs.T.LAVA)
		await _stand(HERO)
		hops0 = player.auto_steps
		await _walk_right(1.0)
		ok("лава %s — сам не запрыгивает: бортик останавливает" % ["сразу за ступенькой", "через клетку за ступенькой"][far],
				player.auto_steps == hops0 and _hero_cell() == _cell(STEP - 1) and player.touching_wall(1),
				"прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])
		World.set_tile(pit_x + int(far), floor_row, int(kept[0]) if far == 0 else kept_far)
	World.set_tile(pit_x, floor_row, IDs.T.LAVA)
	hold(KEY_D)
	hold(KEY_SPACE)
	await wait(0.1)
	var jumped: bool = not player.on_ground
	release(KEY_SPACE)
	release(KEY_D)
	ok("кнопкой «прыжок» у того же бортика — прыгает", jumped and player.auto_steps == hops0)
	# За бортиком обрыв глубже безопасного падения.
	World.set_tile(pit_x, floor_row, IDs.T.AIR)
	for k in range(1, depth):
		World.set_tile(pit_x, floor_row + k, IDs.T.AIR)
	await _stand(HERO)
	hops0 = player.auto_steps
	await _walk_right(1.0)
	ok("за ступенькой обрыв в %d клеток — сам не запрыгивает" % depth, player.auto_steps == hops0
			and _hero_cell() == _cell(STEP - 1), "прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])
	# Яма в три клетки — не обрыв: запрыгивает, как на любую ступеньку.
	for k in range(3, depth):
		World.set_tile(pit_x, floor_row + k, IDs.T.STONE)
	await _stand(HERO)
	hops0 = player.auto_steps
	await _walk_right(1.0, func() -> bool: return player.auto_steps > hops0 and _hero_cell().x >= _bx + STEP)
	ok("за ступенькой яма в три клетки — запрыгивает", player.auto_steps == hops0 + 1 and _hero_cell().x >= _bx + STEP,
			"прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])
	for k in depth + 1:
		World.set_tile(pit_x, floor_row + k, int(kept[k]))
	await _stand(HERO)


func _digging() -> void:
	_clear()
	World.set_tile(_bx + STEP, _row, IDs.T.IRON_ORE)   # копается дольше, чем герой до неё дойдёт
	_stone(STEP + 1)
	await _stand(HERO)
	var hops0: int = player.auto_steps
	aim(World.cell_to_world(_cell(STEP)))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	var mining: bool = player.mining_progress > 0.0
	hold(KEY_D)
	var at_wall: bool = await wait_until(func() -> bool: return player.touching_wall(1), 1.0)
	await wait(0.4)
	var hops: int = player.auto_steps - hops0
	release(KEY_D)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.2)
	ok("палец копает блок перед носом — котик на него не запрыгивает", mining and at_wall and hops == 0
			and _hero_cell().y == _row, "копает %s, упёрся %s, прыжков %d" % [str(mining), str(at_wall), hops])
	player.inv.remove_id(IDs.I.IRON_ORE, player.inv.count_of(IDs.I.IRON_ORE))


func _own_jump() -> void:
	_clear()
	await _stand(HERO)
	var y0: float = player.global_position.y
	var top: float = y0
	var hops0: int = player.auto_steps
	hold(KEY_SPACE)
	var t0: float = now()
	while now() - t0 < 0.7:
		top = minf(top, player.global_position.y)
		await get_tree().physics_frame
	release(KEY_SPACE)
	await wait(0.4)
	ok("свой прыжок — прежний, высокий: выше двух клеток", y0 - top > float(World.TILE) * 2.0
			and player.auto_steps == hops0, "подъём %.1f px" % (y0 - top))
	# У ступеньки свой прыжок тоже высокий: нажатие уже в буфере — низкий «сам» не подменяет его.
	_stone(STEP)
	_stone(STEP + 1)
	await _stand(STEP - 1)
	y0 = player.global_position.y
	top = y0
	hops0 = player.auto_steps
	hold(KEY_D)
	hold(KEY_SPACE)
	t0 = now()
	while now() - t0 < 0.5:
		top = minf(top, player.global_position.y)
		await get_tree().physics_frame
	release(KEY_SPACE)
	release(KEY_D)
	await wait(0.5)
	ok("прыжок кнопкой у ступеньки — высокий, «сам» его не подменяет", y0 - top > float(World.TILE) * 2.0
			and player.auto_steps == hops0, "подъём %.1f px, прыжков «сам» %d" % [y0 - top, player.auto_steps - hops0])


func _setting(tc: TouchControls) -> void:
	var pm: PauseMenu = UI.pause
	pm.open()
	pm.show_controls()
	await get_tree().process_frame
	ok("телефон: на странице «Управление» кнопка «Ступеньки: сам», кнопки колеса нет",
			pm.controls_step.is_visible_in_tree() and pm.controls_step.text == "Ступеньки: сам"
			and not pm.controls_wheel.visible, pm.controls_step.text)
	ok("справка телефона: «Ступенька на пути — котик запрыгнет сам»", _step_row(pm) == ControlsHelp.STEP_AUTO
			and pm.control_rows.size() == ControlsHelp.TOUCH.size(), "«%s», строк %d" % [_step_row(pm), pm.control_rows.size()])
	pm.controls_step.pressed.emit()
	await get_tree().process_frame
	ok("«Ступеньки: кнопкой»: профиль записан, идущая игра слушается сразу",
			pm.controls_step.text == "Ступеньки: кнопкой" and not player.auto_step and not Profile.read_auto_step(),
			pm.controls_step.text)
	ok("справка говорит правду и теперь: на ступеньку — кнопкой «прыжок»", _step_row(pm) == ControlsHelp.STEP_BUTTON
			and pm.control_rows.size() == ControlsHelp.TOUCH.size(), "«%s»" % _step_row(pm))
	pm.close()
	await wait(0.2)
	_clear()
	for dx in range(STEP, STEP + 3):
		_stone(dx)
	await _stand(HERO)
	var hops0: int = player.auto_steps
	await _walk_right(1.0)
	ok("«Ступеньки: кнопкой» — в ступеньку упирается и стоит", player.auto_steps == hops0 and _hero_cell().y == _row
			and player.touching_wall(1), "прыжков %d, клетка %s" % [player.auto_steps - hops0, str(_hero_cell())])
	pm.open()
	pm.show_controls()
	await get_tree().process_frame
	pm.controls_step.pressed.emit()
	await get_tree().process_frame
	ok("ещё раз — снова «сам», и справка тоже", pm.controls_step.text == "Ступеньки: сам" and player.auto_step
			and Profile.read_auto_step() and _step_row(pm) == ControlsHelp.STEP_AUTO, pm.controls_step.text)
	pm.close()
	await wait(0.2)
	ok("после смены настроек сенсорный слой на месте", tc.enabled)


## Что страница «Управление» пишет в строке про ступеньку ("" — строки нет).
func _step_row(pm: PauseMenu) -> String:
	for row in pm.control_rows:
		if (row[0] as Label).text == ControlsHelp.STEP_KEY:
			return (row[1] as Label).text
	return ""


func _desktop(tc: TouchControls) -> void:
	tc.set_enabled(false)
	clear_input()
	await wait(0.2)
	_clear()
	for dx in range(STEP, STEP + 3):
		_stone(dx)
	await _stand(HERO)
	var hops0: int = player.auto_steps
	await _walk_right(1.0)
	ok("на компьютере автопрыжка нет: ступеньку берут пробелом", not player.uses_touch()
			and player.auto_steps == hops0 and _hero_cell().y == _row, "прыжков %d, клетка %s" % [
			player.auto_steps - hops0, str(_hero_cell())])
	var pm: PauseMenu = UI.pause
	pm.open()
	pm.show_controls()
	await get_tree().process_frame
	ok("на компьютере кнопки «Ступеньки» нет — там «Колесо мыши»", not pm.controls_step.visible
			and pm.controls_wheel.is_visible_in_tree())
	pm.close()
	await wait(0.2)
