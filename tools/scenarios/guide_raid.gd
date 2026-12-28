extends ScenarioBase
## Плашка от предупреждения до починки (C3, #317): куда идёт тень, что помято и чем это чинят.
## Дерево не на паузе. Игрок пришёл с камнем или уже починил — строка налёта уступает подсказке:
## раньше она ещё шестнадцать секунд закрывала «починить» ровно тогда, когда он прибежал чинить.

const NEXT: String = "Почини: сундук. Возьми в лапу камень или хлам"

var _hud: HUD = null
var _chest: MachineBase = null


func run() -> void:
	player.invuln = 1.0e9
	_hud = UI.hud
	ok("HUD на месте", _hud != null)
	if _hud == null:
		finish()
		return
	UI.touch_on = false
	Game.help_hidden = true
	RaidCommon.clear_yard()
	var row: int = stand_in_corridor(1) - 1
	select_empty_slot()
	_chest = put_machine("Chest", Vector2i(World.beacon_cell.x + 12, row), 0)
	await _told()
	await _repairs()
	await _others()
	Threat._raid_clear()
	Game.raid_note = ""
	remove_machine(_chest.cell)
	clear_input()
	finish()


## Предупреждение, итог и совет — по одной строке, и каждая называет сундук.
func _told() -> void:
	_warn()
	await _frames(2)
	ok("во время налёта плашка — куда идёт тень", _hud.plate_text() == "Налёт с востока, цель — сундук",
			"«%s»" % _hud.plate_text())
	Threat.raid_apply_hit(_chest.cell)
	var noted: bool = await wait_until(func() -> bool: return Game.raid_note == NEXT, 1.5)
	ok("совет готов, пока висит итог", noted and Game.raid_phase == 3, "«%s»" % Game.raid_note)
	ok("итог — что помято", _hud.plate_text() == "Налёт с востока. Почини: сундук", "«%s»" % _hud.plate_text())
	Threat._raid_clear()
	await _frames(2)
	ok("после итога — чем чинить", _hud.plate_text() == NEXT, "«%s»" % _hud.plate_text())
	ok("дерево не на паузе и UI не блокирует", not get_tree().paused and not UI.blocking())
	await wait(8.5)
	ok("совет уступил место контексту прицела", _hud.plate_text() != NEXT, "«%s»" % _hud.plate_text())


## Хозяин у сундука: без камня его ведёт совет, с камнем — сразу «починить»; починил — тоже.
func _repairs() -> void:
	_chest.raid_restart()
	_warn()
	Threat.raid_apply_hit(_chest.cell)
	stand_at_cell(_chest.cell + Vector2i.LEFT)
	aim(_chest.global_position)
	await _frames(3)
	ok("прибежал без камня — на плашке итог", _hud.plate_text() == "Налёт с востока. Почини: сундук", "«%s»" % _hud.plate_text())
	var paw: int = player.inv.selected
	player.inv.slots[paw] = ItemStack.new(IDs.I.STONE, 8)
	await _frames(3)
	ok("камень в лапе — «починить», итога не ждёт", _hud.plate_text() == HUD.HINT_REPAIR and Game.raid_phase == 3,
			"«%s»" % _hud.plate_text())
	Threat._raid_clear()
	await _frames(3)
	ok("и совет её не закрывает", _hud.plate_text() == HUD.HINT_REPAIR and Game.raid_note == NEXT, "«%s»" % _hud.plate_text())
	hold(KEY_E)
	var fixed: bool = await wait_until(func() -> bool: return not _chest.raid_stopped and _chest.hp >= _chest.max_hp, 5.0)
	release(KEY_E)
	player.inv.slots[paw] = ItemStack.new()
	await _frames(3)
	ok("починил — о налёте больше ни слова", fixed and not _hud.plate_text().contains("Почини"),
			"прочность %.0f, «%s»" % [_chest.hp, _hud.plate_text()])


## Остальные исходы: после итога — только совет, без повтора.
func _others() -> void:
	var cases: Array = [["section", true], ["", true], ["", false]]
	for case in cases:
		_warn()
		Game.raid_damage = case[0]
		Threat._raid_finish(case[1])
		var line: String = _hud.raid_line
		await _frames(2)
		await wait_until(func() -> bool: return Game.raid_note == _hud._raid_next_line(), 1.5)
		ok("«%s» — потом только «Дальше: …»" % line, Game.raid_note.begins_with("Дальше: ") and Game.raid_note.contains("Или ")
				and not Game.raid_note.contains("Налёт"), "«%s»" % Game.raid_note)
		Threat._raid_clear()


func _warn() -> void:
	Game.raid_target = _chest.cell
	Game.raid_damage = ""
	Threat.raid_side = "востока"
	Threat.raid_broken = ""
	Game.raid_phase = 2
	_hud.raid_line = Threat._raid_warning()


func _frames(n: int) -> void:
	var f0: int = _hud.stat_frames
	await wait_until(func() -> bool: return _hud.stat_frames >= f0 + n, 5.0)
