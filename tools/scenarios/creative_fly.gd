extends ScenarioBase
## Мастерская, этап М2 (docs/adr/0011-workshop.md): полёт, быстрая копка, постройка без
## расхода, кнопка времени и карта без тумана.
##  * полёт: прыжок дважды подряд — котик взлетел и висит; W и S — выше и ниже, A и D — вбок,
##    с бегом вдвое быстрее; сквозь потолок не проходит; сел, держа «вниз», — полёт кончился;
##    дважды прыжок в воздухе — упал и цел; два медленных прыжка полёт не включают; в обычной
##    игре полёта нет;
##  * быстрая копка: клик — клетка сразу и только одна, зажатая кнопка — не чаще десяти клеток
##    в секунду; добычи и счёта добычи нет; фундамент Мурграда копается, коренная порода — нет;
##    дерево рубится мигом;
##  * постройка: блок и постройка из лапы встают, стопка не убывает; в обычной игре — убывает;
##  * часы: идёт само → утро → день → ночь → идёт само; на утре, дне и ночи время стоит, смена
##    не считается; горелка светит и остановленной ночью; рассвет мастерской — без «тени стали
##    хитрее»; клавиша T; кнопка у строки суток на мониторе, кнопки «полёт» и «время» на
##    телефоне — на местах G и чата, ни на что не ложатся; справка «Управление» про них знает;
##  * тумана войны в мастерской нет; сохранение помнит положение часов.

const SLOT: String = "creative_fly_test"
const LANDSCAPE: Vector2 = Vector2(1280, 720)
const PORTRAIT: Vector2 = Vector2(1280, 2844)

var _bx: int = 0
var _floor: int = 0   ## ряд пола базы
var _px: int = 0      ## колонка, где стоит герой
var _hud: HUD = null


func run() -> void:
	player.invuln = 0.0
	clear_input()
	_hud = UI.hud
	_bx = World.beacon_cell.x
	_floor = stand_in_corridor(8)
	_px = _bx + 9
	# Небо над правой половиной базы — чистое: 16 клеток в ширину, 24 вверх.
	clear_box(Vector2i(_bx + 2, _floor - 25), 16, 25)
	for x in range(_bx + 1, _bx + 19):
		World.set_tile(x, _floor, IDs.T.STEEL)
	await wait(0.3)
	await _no_flight_outside()
	Game.creative = true
	await wait(0.1)
	await _fly()
	await _dig()
	await _chop()
	await _place()
	await _clock()
	await _buttons()
	await _fog()
	await _save_load()
	Game.creative = false
	clear_input()
	finish()


func _home() -> void:
	clear_input()
	player.set_flying(false)
	player.global_position = Vector2(float(_px * World.TILE) + 8.0, float(_floor * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.3)


## Прыжок дважды подряд: нажал, отпустил, нажал — внутри окна Balance.FLY_DOUBLE_TAP.
func _double_tap(gap: float = 0.08) -> void:
	hold(KEY_SPACE)
	await wait(0.05)
	release(KEY_SPACE)
	await wait(gap)
	hold(KEY_SPACE)
	await wait(0.05)
	release(KEY_SPACE)
	await wait(0.05)


# ------------------------------------------------------------------ ПОЛЁТ

func _no_flight_outside() -> void:
	await _double_tap()
	player.set_flying(true)
	ok("в обычной игре полёта нет: ни прыжком дважды, ни по команде", not player.flying and not Game.creative)
	await wait_until(func() -> bool: return player.on_ground, 3.0)


func _fly() -> void:
	await _home()
	UI.hud.clear_notes()
	player._fly_told = false   # сценарий до нас мог уже взлетать: подсказка — раз на героя
	await _double_tap()
	ok("мастерская: прыжок дважды подряд — котик летит", player.flying and not player.on_ground)
	ok("первый взлёт говорит, чем править", note_has("Полёт!"))
	await wait(0.7)
	var y0: float = player.global_position.y
	await wait(0.6)
	ok("отпустил всё — висит на месте", player.flying and absf(player.global_position.y - y0) < 0.5
			and player.vel.length() < 1.0, "сдвиг %.2f px, скорость %.1f" % [player.global_position.y - y0, player.vel.length()])
	# Вверх и вниз.
	hold(KEY_W)
	await wait(0.6)
	var up_v: float = player.vel.y
	var rise: float = y0 - player.global_position.y
	release(KEY_W)
	await wait(0.4)
	ok("W — вверх со скоростью полёта", is_equal_approx(up_v, -Balance.FLY_SPEED) and rise > Balance.FLY_SPEED * 0.45,
			"скорость %.0f, поднялся на %.0f px" % [up_v, rise])
	hold(KEY_S)
	await wait(0.25)
	var down_v: float = player.vel.y
	release(KEY_S)
	await wait(0.3)
	ok("S — вниз, отпустил — снова висит", is_equal_approx(down_v, Balance.FLY_SPEED) and player.flying
			and player.vel.length() < 1.0, "скорость %.0f" % down_v)
	# Вбок, с бегом — вдвое быстрее.
	hold(KEY_D)
	await wait(0.3)
	var side_v: float = player.vel.x
	release(KEY_D)
	await wait(0.3)
	hold_all([KEY_A, KEY_SHIFT])
	await wait(0.4)
	var fast_v: float = player.vel.x
	release_all()
	await wait(0.4)
	ok("D — вбок, с бегом — вдвое быстрее; по диагонали не быстрее, чем прямо", is_equal_approx(side_v, Balance.FLY_SPEED)
			and is_equal_approx(fast_v, -Balance.FLY_SPEED * Balance.FLY_FAST_K) and player.facing == -1,
			"вбок %.0f, с бегом %.0f" % [side_v, fast_v])
	hold_all([KEY_D, KEY_W])
	await wait(0.3)
	var diag: float = player.vel.length()
	release_all()
	await wait(0.3)
	ok("по диагонали скорость та же", absf(diag - Balance.FLY_SPEED) < 1.0, "%.1f" % diag)
	# Потолок: сквозь блоки не летают.
	var cell: Vector2i = World.world_to_cell(player.global_position)
	var roof: int = cell.y - 4
	for x in range(cell.x - 2, cell.x + 3):
		World.set_tile(x, roof, IDs.T.STONE)
	hold(KEY_W)
	await wait(0.8)
	var top: float = player.global_position.y - Player.SIZE.y * 0.5
	release(KEY_W)
	ok("в потолок упёрся и остановился, полёт не кончился", top >= float((roof + 1) * World.TILE) - 0.5
			and top < float((roof + 1) * World.TILE) + 2.0 and player.flying and is_zero_approx(player.vel.y),
			"макушка %.1f, низ потолка %d" % [top, (roof + 1) * World.TILE])
	for x in range(cell.x - 2, cell.x + 3):
		World.set_tile(x, roof, IDs.T.AIR)
	# Посадка: держишь «вниз» до земли — дальше пешком.
	hold(KEY_S)
	var landed: bool = await wait_until(func() -> bool: return not player.flying, 6.0)
	release(KEY_S)
	await wait(0.2)
	ok("сел на землю, держа «вниз», — полёт кончился, котик стоит", landed and player.on_ground
			and absf(player.global_position.y - (float(_floor * World.TILE) - 11.0)) < 1.0,
			"y %.1f" % player.global_position.y)
	# Сложил лапки в воздухе: упал и цел.
	await _home()
	await _double_tap()
	hold(KEY_W)
	await wait(1.0)
	release(KEY_W)
	await wait(0.3)
	var high: float = (float(_floor * World.TILE) - 11.0 - player.global_position.y) / float(World.TILE)
	var hp0: float = player.hp
	await _double_tap()
	var fell: bool = not player.flying
	var down: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	ok("дважды прыжок в воздухе — лапки сложены, упал с высоты и цел", fell and down and high > 12.0
			and is_equal_approx(player.hp, hp0) and not player.dead, "высота %.1f клеток, здоровье %.0f" % [high, player.hp])
	# Два неспешных прыжка — это два прыжка.
	await _home()
	await _double_tap(Balance.FLY_DOUBLE_TAP + 0.25)
	ok("два прыжка с паузой дольше окна полёт не включают", not player.flying)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	# Режим выключили в полёте — полёт кончился.
	await _double_tap()
	var was: bool = player.flying
	Game.creative = false
	await wait(0.1)
	var off: bool = not player.flying
	Game.creative = true
	ok("вышел из мастерской в полёте — полёт кончился", was and off)
	await _home()


# ------------------------------------------------------------------ БЫСТРАЯ КОПКА

func _items_around() -> int:
	var n: int = 0
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and not c.is_queued_for_deletion():
				n += 1
	return n


func _dig() -> void:
	await _home()
	var row: int = _floor - 1
	# Пять камней в ряд перед котиком.
	for k in range(1, 6):
		World.set_tile(_px + k, row, IDs.T.STONE)
	var lying: int = _items_around()
	var mined: int = Game.stats_mined
	aim(World.cell_to_world(Vector2i(_px + 1, row)))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.05)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	ok("клик — клетка сломана сразу, и только одна", World.get_tile(_px + 1, row) == IDs.T.AIR
			and World.get_tile(_px + 2, row) == IDs.T.STONE)
	# Зажатая кнопка: курсор на дальнем камне, ломаются ближние по лучу.
	aim(World.cell_to_world(Vector2i(_px + 5, row)))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.27)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	var gone: int = 0
	for k in range(2, 6):
		if World.get_tile(_px + k, row) == IDs.T.AIR:
			gone += 1
	ok("зажатая кнопка: три клетки за четверть секунды, а не по клетке за кадр", gone == 3, "сломано %d" % gone)
	ok("добычи нет: под ногами ничего не лежит, счёт добычи не вырос", _items_around() == lying
			and Game.stats_mined == mined, "предметов %d → %d" % [lying, _items_around()])
	for k in range(1, 6):
		World.set_tile(_px + k, row, IDs.T.AIR)
	# Что копается: фундамент под защитой — да, коренная порода — нет.
	var guarded: Vector2i = Vector2i(-1, -1)
	for r in World.protected_rects:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var c: Vector2i = Vector2i(x, y)
				var tid: int = World.get_tile_v(c)
				if guarded.x < 0 and tid != IDs.T.AIR and not DB.is_liquid(tid) and DB.tile_hard(tid) <= 100.0:
					guarded = c
	World.set_tile(_px - 3, row - 3, IDs.T.BEDROCK)
	var in_shop: bool = guarded.x >= 0 and Player.can_dig(guarded)
	var rock: bool = Player.can_dig(Vector2i(_px - 3, row - 3))
	Game.creative = false
	var in_game: bool = guarded.x >= 0 and Player.can_dig(guarded)
	Game.creative = true
	World.set_tile(_px - 3, row - 3, IDs.T.AIR)
	ok("фундамент под защитой в мастерской копается, в обычной игре — нет; коренная порода — нигде",
			in_shop and not in_game and not rock, "клетка %s" % str(guarded))


## Дерево в мастерской рубится мигом: в игре тот же ствол держит секунды.
func _chop() -> void:
	var tree: Plant = null
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive and (p as Plant).grown() and not (p as Plant).no_chop \
				and float(Plant.info((p as Plant).kind).get("chop", 1.0)) >= 1.0:
			tree = p
			break
	if tree == null:
		ok("дерево для рубки нашлось", false)
		return
	var at: Vector2 = tree.hit_rect().get_center()
	player.global_position = at + Vector2(-24.0, 0.0)
	player.vel = Vector2.ZERO
	player.set_flying(true)   # висим у ствола: рельеф под деревом сценарию не важен
	var need: float = float(Plant.info(tree.kind).get("chop", 1.0))
	aim(at)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	var cut: bool = await wait_until(func() -> bool: return not is_instance_valid(tree) or not tree.alive, 0.6)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("дерево рубится мигом", cut, "в игре — %.1f с" % need)
	await _home()


# ------------------------------------------------------------------ ПОСТРОЙКА

func _rmb(cell: Vector2i) -> void:
	aim(World.cell_to_world(cell))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)


func _place() -> void:
	await _home()
	var row: int = _floor - 1
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.slots[0] = ItemStack.new(IDs.I.STONE, 5)
	player.inv.slots[1] = ItemStack.new(IDs.I.CHEST, 2)
	player.inv.selected = 0
	await _rmb(Vector2i(_px + 2, row))
	await _rmb(Vector2i(_px + 3, row))
	ok("блок из лапы встал, а стопка не убыла", World.get_tile(_px + 2, row) == IDs.T.STONE
			and World.get_tile(_px + 3, row) == IDs.T.STONE and player.inv.count_of(IDs.I.STONE) == 5,
			"камня %d" % player.inv.count_of(IDs.I.STONE))
	player.inv.selected = 1
	await _rmb(Vector2i(_px - 2, row))
	ok("постройка из лапы встала, стопка не убыла", World.machines.get(Vector2i(_px - 2, row)) is Chest
			and player.inv.count_of(IDs.I.CHEST) == 2, "сундуков %d" % player.inv.count_of(IDs.I.CHEST))
	Game.creative = false
	player.inv.selected = 0
	await _rmb(Vector2i(_px + 2, row - 1))
	var spent: bool = World.get_tile(_px + 2, row - 1) == IDs.T.STONE and player.inv.count_of(IDs.I.STONE) == 4
	Game.creative = true
	ok("в обычной игре блок из лапы тратится", spent, "камня %d" % player.inv.count_of(IDs.I.STONE))
	remove_machine(Vector2i(_px - 2, row))
	for c in [Vector2i(_px + 2, row), Vector2i(_px + 3, row), Vector2i(_px + 2, row - 1)]:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()


# ------------------------------------------------------------------ ЧАСЫ

func _clock() -> void:
	await _home()
	Game.set_clock(Creative.CLOCK_RUN)
	Game.time_of_day = 0.3
	var day0: int = Game.day_number
	var said: String = Tr.shown(Game.cycle_clock())
	ok("кнопка времени: утро — часы встали", Game.clock_mode == Creative.CLOCK_MORNING and Game.clock_stopped()
			and Game.phase_name() == "УТРО" and said.contains("утро") and said.contains("стоят"), said)
	var t0: float = Game.time_of_day
	await wait(1.0)
	ok("часы стоят: время суток не идёт, строка суток говорит «стоит»", is_equal_approx(Game.time_of_day, t0)
			and _hud.day_label() == "Мастерская — УТРО · стоит", "%s; %.4f → %.4f" % [_hud.day_label(), t0, Game.time_of_day])
	Game.cycle_clock()
	var day_ok: bool = Game.clock_mode == Creative.CLOCK_DAY and Game.phase_name() == "ДЕНЬ"
	said = Tr.shown(Game.cycle_clock())
	ok("дальше день и ночь; смена при этом не считается", day_ok and Game.clock_mode == Creative.CLOCK_NIGHT
			and Game.is_night() and Game.phase_name() == "НОЧЬ" and Game.day_number == day0 and said.contains("ночь"),
			"смена %d → %d" % [day0, Game.day_number])
	# Луч ночью: горелка светит, часы стоят, темнота не уходит.
	var burner_cell: Vector2i = Vector2i(_bx + 3, _floor - 1)
	var stage0: int = Game.objective_stage
	var seen0: int = _hud.colors_seen
	_hud.colors_seen = 0          # красный «ещё не найден»: плашке было бы что праздновать
	_hud.disc_t = 0.0
	_hud.clear_notes()
	var burner: Burner = put_burner(burner_cell, IDs.I.COAL, 0)
	var lit: bool = await wait_until(func() -> bool: return beam_lane(burner_cell, Vector2i(1, 0), 1, 8, Beams.R), 4.0)
	ok("остановленной ночью горелка светит: луч на восемь клеток, ночь на месте", burner != null and lit and Game.is_night()
			and is_equal_approx(Game.time_of_day, Creative.CLOCK_TIMES[Creative.CLOCK_NIGHT]),
			beam_dump(burner_cell, Vector2i(1, 0), 8))
	# Горелка стоит и светит красным: в игре это «Цель 2/6» и плашка «Новый цвет».
	Game.update_objective()
	await wait(1.2)
	ok("целей в мастерской нет: поставил горелку — «Цель 2/6» не объявлена", Game.objective_stage == stage0
			and not note_has("Цель "), "этап %d → %d" % [stage0, Game.objective_stage])
	ok("«Новый цвет» в мастерской не празднуют: найденные цвета — в профиле, а его она не трогает",
			_hud.colors_seen == 0 and _hud.disc_t <= 0.0, "цвета %d, плашка %.1f с" % [_hud.colors_seen, _hud.disc_t])
	# Третья ночь с постройкой у базы: в игре это налёт. В мастерской ночи тихие все.
	var day_keep: int = Game.day_number
	_arm_night(3)
	Threat.tick(0.05)
	var quiet: bool = Game.raid_phase == 0
	Game.creative = false
	_arm_night(3)
	Threat.tick(0.05)
	var warned: bool = Game.raid_phase == 1
	Threat._raid_clear()
	Threat.active = false
	Game.raid_phase = 0
	Game.raid_active = false
	Game.day_number = day_keep
	Game.creative = true
	Game.set_clock(Creative.CLOCK_NIGHT)
	ok("третья ночь в мастерской — без налёта (в обычной игре та же ночь его объявляет)", quiet and warned,
			"мастерская тихо: %s, игра предупредила: %s" % [str(quiet), str(warned)])
	# Та же горелка в обычной игре: цель объявлена, цвет найден — молчит именно мастерская.
	Game.creative = false
	Game.update_objective()
	await wait(1.2)
	var in_game: bool = Game.objective_stage > stage0 and note_has("Цель ") and (_hud.colors_seen & (1 << Beams.R)) != 0
	Game.objective_stage = stage0
	_hud.colors_seen = seen0
	Profile.write_colors_seen(seen0)
	_hud.disc_t = 0.0
	Game.creative = true
	Game.set_clock(Creative.CLOCK_NIGHT)
	ok("в обычной игре та же горелка объявляет цель и открывает цвет", in_game,
			"этап %d, цвета %d" % [Game.objective_stage, _hud.colors_seen])
	remove_machine(burner_cell)
	said = Tr.shown(Game.cycle_clock())
	var t1: float = Game.time_of_day
	await wait(1.0)
	ok("ещё раз — время пошло само", Game.clock_mode == Creative.CLOCK_RUN and not Game.clock_stopped()
			and Game.time_of_day > t1 and said.contains("само") and _hud.day_label() == "Мастерская — НОЧЬ",
			"%s; %.4f → %.4f" % [said, t1, Game.time_of_day])
	# Рассвет мастерской: смена идёт, но теней нет — и слов про них тоже.
	_hud.clear_notes()
	Game.time_of_day = Balance.NIGHT_END - 0.005
	Game.advance_clock(0.01)
	ok("рассвет в мастерской — «Утро в мастерской», без «тени стали хитрее»", note_has("Утро в мастерской")
			and not note_has("Тени стали хитрее") and Game.day_number == day0 + 1)
	# Клавиша T — та же кнопка.
	Game.set_clock(Creative.CLOCK_RUN)
	_hud.clear_notes()
	key_event(KEY_T)
	await wait(0.2)
	ok("клавиша T переводит часы и говорит об этом", Game.clock_mode == Creative.CLOCK_MORNING and note_has("Время: утро"))
	# Вне мастерской часов нет.
	Game.creative = false
	var reset: bool = Game.clock_mode == Creative.CLOCK_RUN
	Game.time_of_day = 0.3
	var none: String = Tr.shown(Game.cycle_clock())
	key_event(KEY_T)
	await wait(0.2)
	var untouched: bool = none == "" and Game.clock_mode == Creative.CLOCK_RUN and Game.time_of_day > 0.29 and Game.time_of_day < 0.32
	Game.creative = true
	ok("в обычной игре кнопки времени нет: выход из мастерской пускает часы, T молчит", reset and untouched)


## Ночь night идёт, налёта ещё не было (как в сценарии raid_quiet_nights).
func _arm_night(night: int) -> void:
	Game.day_number = night
	Game.time_of_day = 0.70
	Game.raid_phase = 0
	Game.raid_active = false
	Game.raid_damage = ""
	Threat.active = true
	Threat.night_day = night
	Threat.roster.clear()
	Threat.pending.clear()


# ------------------------------------------------------------------ КНОПКИ

func _circle_of(tc: TouchControls, id: String, k: float) -> Dictionary:
	return {"c": (tc.btn_center[id] as Vector2) * k, "r": float(tc.btn_radius[id]) * TouchControls.BTN_GRAB * k}


func _buttons() -> void:
	# Монитор: квадрат слева от строки суток.
	Game.set_clock(Creative.CLOCK_NIGHT)
	var L: Dictionary = _hud._compute_layout()
	var clock: Rect2 = L.get("clock", Rect2())
	var day: Rect2 = L.get("day", Rect2())
	var clear: bool = clock.has_area()
	for key in HUD.LAYOUT_RECTS:
		if L.has(key) and (L[key] as Rect2).intersects(clock):
			clear = false
	_hud._lay = {}
	ok("монитор: кнопка времени — слева от строки суток, ни на что не ложится, клик по ней мир не копает",
			clear and clock.end.x <= day.position.x and absf(clock.position.y - day.position.y) < 1.0
			and _hud.covers_screen(clock.get_center() * UI.ui_scale) and _hud._clock_btn.visible,
			"кнопка %s, сутки %s" % [str(clock), str(day)])
	_hud._clock_btn.pressed.emit()
	ok("кнопка времени на экране переводит часы", Game.clock_mode == Creative.CLOCK_RUN)
	Game.creative = false
	var plain: Dictionary = _hud._compute_layout()
	Game.creative = true
	_hud._lay = {}
	ok("в обычной игре кнопки времени на экране нет", not plain.has("clock") and not _hud._clock_btn.visible)
	_hud._compute_layout()
	# Справка «Управление»: полёт и время — на месте строк про сеть и тени, строк столько же.
	var desk: String = str(ControlsHelp.rows(false, false, true, true))
	var touch: String = str(ControlsHelp.rows(true, false, true, true))
	ok("справка «Управление» в мастерской называет полёт и время, строк столько же",
			desk.contains("Пробел дважды") and desk.contains("время") and not desk.contains("чат")
			and touch.contains("«полёт»") and touch.contains("«время»")
			and ControlsHelp.rows(false, false, true, true).size() == ControlsHelp.DESK.size()
			and ControlsHelp.rows(true, false, true, true).size() == ControlsHelp.TOUCH.size()
			and ControlsHelp.rows(false) == ControlsHelp.DESK and ControlsHelp.rows(true) == ControlsHelp.TOUCH)
	# Телефон: круглые кнопки «полёт» и «время» в ряду «импульса».
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("сенсорное управление создано", false)
		return
	var touch0: bool = UI.touch_on
	tc.set_enabled(true)
	UI.touch_on = true
	var fails: Array = []
	for canvas in [LANDSCAPE, PORTRAIT]:
		tc._layout_creative = true
		tc._layout(canvas)
		for id in ["fly", "clock"]:
			if not tc.btn_center.has(id):
				fails.append("%s: нет кнопки «%s»" % [str(canvas), id])
				continue
			var mine: Dictionary = _circle_of(tc, id, 1.0)
			var c: Vector2 = mine["c"]
			var r: float = float(tc.btn_radius[id])
			if c.x - r < 0.0 or c.y - r < 0.0 or c.x + r > canvas.x or c.y + r > canvas.y:
				fails.append("%s: «%s» за краем экрана" % [str(canvas), id])
			for other in tc.btn_center:
				# G и чат бывают только в сети: в мастерской на их местах и стоят эти кнопки.
				if other == id or other == "g" or other == "chat":
					continue
				var theirs: Dictionary = _circle_of(tc, other, 1.0)
				if c.distance_to(theirs["c"]) < float(mine["r"]) + float(theirs["r"]) - 0.5:
					fails.append("%s: «%s» ложится на «%s»" % [str(canvas), id, other])
			if c.distance_to(tc.stick_center) < float(mine["r"]) + tc.stick_radius * TouchControls.STICK_GRAB:
				fails.append("%s: «%s» ложится на джойстик" % [str(canvas), id])
	ok("телефон лёжа и стоя: «полёт» и «время» на экране, не ложатся на другие кнопки и джойстик", fails.is_empty(),
			"; ".join(PackedStringArray(fails.slice(0, 4))))
	tc._relayout()
	await wait(0.1)
	var shown: bool = tc._shown("fly", false) and tc._shown("clock", false) and tc.control_at(tc.btn_center["fly"]) == "fly"
	# Блоки HUD эти кнопки обходят, как обходят G и чат в сети.
	_hud._lay = {}
	var hud_lay: Dictionary = _hud._compute_layout()
	var k: float = 1.0 / UI.ui_scale
	var circles: Array = [_circle_of(tc, "fly", k), _circle_of(tc, "clock", k)]
	var under: Array = []
	for key in HUD.LAYOUT_RECTS:
		if hud_lay.has(key) and _hud._hits_grab(hud_lay[key], circles):
			under.append(key)
	ok("кнопки мастерской видны, под пальцем — они; блоки экрана под них не лезут", shown and under.is_empty(), str(under))
	await _home()
	tc._press("fly")
	await wait(0.1)
	var up: bool = player.flying
	tc._press("fly")
	await wait(0.1)
	ok("кнопка «полёт»: тап — взлетел, ещё тап — сложил лапки", up and not player.flying)
	Game.set_clock(Creative.CLOCK_RUN)
	_hud.clear_notes()
	tc._press("clock")
	ok("кнопка «время»: тап переводит часы и говорит об этом", Game.clock_mode == Creative.CLOCK_MORNING
			and note_has("Время: утро"))
	Game.set_clock(Creative.CLOCK_RUN)
	Game.creative = false
	tc._relayout()
	var gone: bool = not tc.btn_center.has("fly") and not tc.btn_center.has("clock") and not tc._shown("fly", false)
	Game.creative = true
	ok("в обычной игре этих кнопок нет и в раскладке", gone)
	tc.set_enabled(false)
	UI.touch_on = touch0
	_hud._lay = {}
	await wait_until(func() -> bool: return player.on_ground, 3.0)


# ------------------------------------------------------------------ ТУМАН

func _fog() -> void:
	var fog: FogLayer = null
	for c in get_tree().current_scene.get_children():
		if c is FogLayer:
			fog = c
	if fog == null:
		ok("слой тумана найден", false)
		return
	await wait(0.2)
	var hidden: bool = not fog.visible
	Game.creative = false
	await wait(0.2)
	var back: bool = fog.visible
	Game.creative = true
	await wait(0.2)
	ok("в мастерской тумана войны нет, в обычной игре он на месте", hidden and back and not fog.visible)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _save_load() -> void:
	await _home()
	Game.set_clock(Creative.CLOCK_NIGHT)
	player.set_flying(true)
	ok("мастерская с остановленной ночью сохранена", Save.save_game(SLOT), Save.last_error)
	Game.set_clock(Creative.CLOCK_RUN)
	Game.time_of_day = 0.3
	var loaded: bool = Save.load_game(SLOT)
	await wait(0.3)
	ok("загрузка: часы стоят на ночи, как стояли", loaded and Game.creative and Game.clock_mode == Creative.CLOCK_NIGHT
			and Game.is_night() and _hud.day_label().ends_with("· стоит"), _hud.day_label())
	Game.set_clock(Creative.CLOCK_RUN)
	Game.time_of_day = 0.3
	Save.remove(SLOT)
	await _home()
