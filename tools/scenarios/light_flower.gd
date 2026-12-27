extends ScenarioBase
## Цветок света (ADR-018 § 4, docs/light-flower.md): росток растёт только под лучом и берёт
## его цвет.
##  * росток сажают на траву или землю — и нигде больше; у него есть хозяин;
##  * без луча он не растёт и не вянет; тонкий луч огонька не считается;
##  * красный луч горелки: восемь минут света — красный цветок, и угля сгорело ровно на них;
##  * луч погас на середине — рост стоит и продолжается с того же места;
##  * цвет цветка — тот, под которым он вырос больше; смесь двух цветов растёт двенадцать
##    минут, белый — шестнадцать; коллектор днём даёт белый, смеситель — жёлтый;
##  * первый цветок мира раскрывается вдвое быстрее;
##  * E — три лепестка его цвета, цветок снова бутон; сняли раскрывшийся — лепестки на земле;
##  * зов: «темно» и «раскрылся» — строки «?» доски хозяйства; хозяин подошёл — цветок не зовёт;
##  * помял налёт — росток и под лучом стоит, плашка и доска говорят, чем чинить; починили — растёт дальше;
##    помятый огонёк говорит, почему не горит;
##  * сохранение и загрузка, пакет сети; рецепт, раздел крафта, лепестки не продаются.

## Ряд стенда в небе: над ним пусто, под ним — полка травы.
const ROW: int = 30

var _x0: int = 0
var _hud: HUD = null


func run() -> void:
	player.invuln = 1.0e9
	_hud = UI.hud
	Game.time_of_day = 0.30
	_x0 = World.W / 2 + 40
	_stand()
	await wait(0.2)
	await _planting()
	await _needs_strong_beam()
	await _red_flower()
	_colors()
	await _sources()
	_first_bloom()
	await _calls()
	await _dent()
	await _save_load()
	await _dropped_petals()
	_data()
	_clear_stand()
	finish()


## Полка травы в небе: на ней стоит герой, на ней растут ростки.
func _stand() -> void:
	_drop_machines()   # сундук мира в этом же небе кормил горелку своим углём (сид 1412)
	clear_cells(Vector2i(_x0 - 6, ROW - 14), Vector2i(_x0 + 46, ROW + 3))
	for x in range(_x0 - 6, _x0 + 47):
		World.set_tile(x, ROW + 1, IDs.T.GRASS)
		World.set_tile(x, ROW + 2, IDs.T.DIRT)
	stand_at_cell(Vector2i(_x0, ROW))


func _clear_stand() -> void:
	_drop_machines()
	clear_cells(Vector2i(_x0 - 6, ROW - 14), Vector2i(_x0 + 46, ROW + 3))


## Снять все постройки с места стенда.
func _drop_machines() -> void:
	for c in World.machines.keys():
		var cell: Vector2i = c
		if cell.x >= _x0 - 6 and cell.x <= _x0 + 46 and cell.y >= ROW - 14 and cell.y <= ROW + 3:
			remove_machine(cell)


func _day() -> void:
	Game.time_of_day = 0.30


func _flush() -> void:
	World.beams.note_machines()
	World.beams.rebuild()


## Росток в клетке стенда со сдвигом dx: свой, герой — хозяин.
func _bud(dx: int) -> LightBud:
	var bud: LightBud = put_machine("LightBud", Vector2i(_x0 + dx, ROW), 0) as LightBud
	if bud != null:
		bud.stamp(player)
	return bud


## Прошло sec секунд игры; день не кончается.
func _pass(sec: float) -> void:
	var left: float = sec
	while left > 0.0:
		_day()
		var step: float = minf(left, 10.0)
		await wait(step)
		left -= step


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)


# ------------------------------------------------------------------ ПОСАДКА

func _planting() -> void:
	var stone: Vector2i = Vector2i(_x0 + 2, ROW)
	var grass: Vector2i = Vector2i(_x0 + 3, ROW)
	World.set_tile(stone.x, stone.y + 1, IDs.T.STONE)
	player.inv.add(IDs.I.LIGHT_BUD, 1)
	player.inv.selected = slot_of(IDs.I.LIGHT_BUD)
	_hud.notes.clear()
	aim(World.cell_to_world(stone))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	ok("на камень росток не сажается, и игроку сказано почему", not World.machines.has(stone)
			and player.inv.count_of(IDs.I.LIGHT_BUD) == 1 and note_has("на траву или землю"))
	# Под потолком тоже нельзя: раскрывшийся цветок выше клетки.
	World.set_tile(grass.x, grass.y - 1, IDs.T.STONE)
	ok("под блоком росток не сажается: цветку нужно место", LightBud.soil_denial(grass).contains("пустая клетка")
			and LightBud.soil_denial(grass + Vector2i(1, 0)) == "")
	World.set_tile(grass.x, grass.y - 1, IDs.T.AIR)
	aim(World.cell_to_world(grass))
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	var bud: LightBud = World.machines.get(grass) as LightBud
	ok("на траву росток сажается: предмет потрачен, игроку сказано про луч", bud != null
			and player.inv.count_of(IDs.I.LIGHT_BUD) == 0 and note_has("Направь на росток луч"))
	if bud == null:
		return
	ok("у ростка есть хозяин — герой, что его посадил", bud.owner_uid >= 0 and bud.mine(player))
	ok("только что посаженный росток: рост ноль, стадия «росток», подсказка — ждёт луч", bud.grow == 0.0
			and bud.stage() == LightBud.STAGE_SPROUT and bud.logic_hint() == "Росток света ждёт луч", bud.logic_hint())
	select_empty_slot()
	stand_at_cell(grass + Vector2i(-1, 0))
	aim(World.cell_to_world(grass))
	await wait(0.4)
	ok("плашка над хотбаром говорит, что росток ждёт луч", _hud.hint_text.begins_with("Росток света ждёт луч"), "«%s»" % _hud.hint_text)
	_hud.notes.clear()
	await _tap_e()
	ok("E по ростку объясняет, чего он ждёт", note_has("растёт только под лучом") and World.machines.get(grass) == bud)
	World.set_tile(stone.x, stone.y + 1, IDs.T.GRASS)
	remove_machine(grass)
	stand_at_cell(Vector2i(_x0, ROW))


# ------------------------------------------------------------------ ТЕМНОТА И ТОНКИЙ ЛУЧ

func _needs_strong_beam() -> void:
	var bud: LightBud = _bud(6)
	await wait(1.5)
	ok("без луча росток не растёт", bud.grow == 0.0 and bud.lit == 0 and not bud.dark())
	# Огонёк днём светит от солнца, но его луч — тонкий: логике он годится, ростку — нет.
	var ember: Ember = put_machine("Ember", Vector2i(_x0 + 4, ROW), 0) as Ember
	ember._check_sky()
	await wait(1.0)
	_flush()
	await wait(1.0)
	ok("тонкий луч огонька доходит до ростка, но его не растит", ember.lit()
			and World.beams.color_at(bud.cell + Vector2i(-1, 0)) == Beams.R and bud.lit == 0 and bud.grow == 0.0,
			"огонёк горит %s, цвет перед ростком %d, рост %.4f" % [ember.lit(), World.beams.color_at(bud.cell + Vector2i(-1, 0)), bud.grow])
	remove_machine(ember.cell)
	remove_machine(bud.cell)
	_flush()


# ------------------------------------------------------------------ КРАСНЫЙ ЦВЕТОК И УГОЛЬ

func _red_flower() -> void:
	Game.light_blooms = 1   # первый цветок мира уже был: идёт обычный срок
	var need: float = LightBud.seconds_for(Beams.R)
	var unit: float = float(Balance.FUEL[IDs.I.COAL])
	var coals: int = int(ceil(need / unit))
	# Горелка светит вправо в росток; сундук с углём вплотную кормит её сам.
	var chest: Chest = put_machine("Chest", Vector2i(_x0 + 9, ROW), 0) as Chest
	var burner: Burner = put_machine("Burner", Vector2i(_x0 + 10, ROW), 0) as Burner
	var bud: LightBud = _bud(13)
	burner.add_fuel(IDs.I.COAL, Burner.FUEL_MAX)
	chest.receive_item(IDs.I.COAL, coals - Burner.FUEL_MAX)
	_flush()
	await wait(0.3)
	_flush()
	ok("красный луч горелки лёг на росток", bud.lit == Beams.R, "луч %d" % bud.lit)
	ok("на красный цветок нужно восемь минут света — это %d угольков" % coals, is_equal_approx(need, 480.0) and coals == 22)
	await _pass(need * 0.5 - 0.3)
	var half: float = bud.grow
	ok("за четыре минуты красного луча росток вырос наполовину и стал бутоном", absf(half - 0.5) < 0.01
			and bud.stage() == LightBud.STAGE_BUD and bud.lead() == Beams.R, "рост %.4f" % half)
	ok("подсказка говорит, под каким лучом он растёт и сколько выросло",
			bud.logic_hint() == "Росток растёт под красным лучом: %d %%" % bud.percent(), bud.logic_hint())
	# Луч погас на середине: рубильник горелки. Рост стоит, уголь не горит.
	burner.enabled = false
	await wait(0.3)
	_flush()
	var frozen: float = bud.grow
	var burn0: float = burner.burn_left
	await wait(5.0)
	ok("луч погас на середине — рост встал, росток ждёт и не вянет", bud.lit == 0 and bud.dark()
			and absf(bud.grow - frozen) < 0.00001 and bud.logic_hint() == "Росток света ждёт луч: %d %%" % bud.percent(),
			"рост %.4f → %.4f, «%s»" % [frozen, bud.grow, bud.logic_hint()])
	ok("выключенная горелка уголь не жжёт", is_equal_approx(burner.burn_left, burn0))
	burner.enabled = true
	await wait(0.3)
	_flush()
	ok("луч вернулся — рост продолжился с того же места", bud.lit == Beams.R and bud.grow >= frozen)
	var opened: bool = await _until_open(bud, need * 0.5 + 10.0)
	ok("восемь минут красного луча — раскрылся красный цветок", opened and bud.bloom == Beams.R
			and bud.stage() == LightBud.STAGE_OPEN, "цветок %d, рост %.4f" % [bud.bloom, bud.grow])
	# Уголь — один к одному со светом: сколько секунд горело, столько секунд рос.
	var left_units: int = burner.fuel_units() + chest_count(chest, IDs.I.COAL)
	var burned: float = float(coals - left_units) * unit - burner.burn_left
	ok("угля сгорело ровно на восемь минут света: один к одному", absf(burned - need) < 2.0 and left_units == 0,
			"горело %.1f с из %.0f, угольков осталось %d, догорает %.1f с" % [burned, need, left_units, burner.burn_left])
	ok("раскрывшийся цветок считается в мире", Game.light_blooms == 2)
	# Раскрылся — ждёт: под лучом второй раз не растёт.
	await wait(1.0)
	ok("раскрывшийся цветок ждёт хозяина: под лучом дальше не растёт", bud.bloom == Beams.R and bud.grow == 1.0)
	# E — три лепестка, цветок снова бутон.
	stand_at_cell(bud.cell + Vector2i(1, 0))
	select_empty_slot()
	aim(World.cell_to_world(bud.cell))
	await wait(0.4)
	ok("плашка зовёт сорвать лепестки", _hud.hint_text.begins_with("[E] — сорвать лепестки: красный"), "«%s»" % _hud.hint_text)
	_hud.notes.clear()
	await _tap_e()
	ok("E — три красных лепестка в рюкзаке, игроку сказано", player.inv.count_of(IDs.I.PETAL_R) == Balance.LIGHT_BUD_PETALS
			and note_has("Сорвано: красный лепесток × 3"), "лепестков %d" % player.inv.count_of(IDs.I.PETAL_R))
	ok("цветок снова бутон: рост с начала, стебель остался", bud.bloom == 0 and bud.grow < 0.01 and bud.harvests == 1
			and bud.stage() == LightBud.STAGE_BUD and World.machines.get(bud.cell) == bud)
	player.inv.remove_id(IDs.I.PETAL_R, player.inv.count_of(IDs.I.PETAL_R))
	remove_machine(burner.cell)
	remove_machine(chest.cell)
	remove_machine(bud.cell)
	_flush()
	stand_at_cell(Vector2i(_x0, ROW))


func _until_open(bud: LightBud, timeout: float) -> bool:
	var left: float = timeout
	while left > 0.0 and bud.bloom == 0:
		_day()
		await wait(minf(left, 2.0))
		left -= 2.0
	return bud.bloom != 0


# ------------------------------------------------------------------ ЦВЕТА И СРОКИ

func _colors() -> void:
	Game.light_blooms = 1
	var bad: Array = []
	for mask in range(1, 8):
		var bud: LightBud = _bud(16)
		var need: float = [0.0, 480.0, 720.0, 960.0][LightBud.parts(mask)]
		bud.beam_receive(mask)
		var early: bool = bud.shine(need - 1.0)
		var done: bool = bud.shine(1.5)
		if early or not done or bud.bloom != mask or LightBud.petal_of(mask) != IDs.I.PETAL_R + mask - 1 \
				or not DB.item_color(LightBud.petal_of(mask)).is_equal_approx(Beams.COLOR[mask]):
			bad.append("%s: рано %s, раскрылся %s, цветок %d" % [Beams.NAME[mask], early, done, bud.bloom])
		remove_machine(bud.cell)
	ok("семь цветов: один основной — 8 минут света, смесь двух — 12, белый — 16; лепесток того же цвета, что луч",
			bad.is_empty(), str(bad))
	# Цвет — тот, под которым росток вырос больше.
	var mixed: LightBud = _bud(16)
	mixed.beam_receive(Beams.R)
	mixed.shine(480.0 * 0.6)
	mixed.beam_receive(Beams.B)
	ok("сменили луч — бутон ещё красный: под красным он вырос больше", mixed.lead() == Beams.R and absf(mixed.grow - 0.6) < 0.001)
	mixed.shine(480.0 * 0.4 + 0.5)
	ok("шесть десятых под красным и четыре под синим — цветок красный", mixed.bloom == Beams.R, "цветок %d" % mixed.bloom)
	remove_machine(mixed.cell)
	var even: LightBud = _bud(16)
	even.beam_receive(Beams.G)
	even.shine(240.0)
	even.beam_receive(Beams.B)
	even.shine(240.5)
	ok("поровну под зелёным и синим — цвет того луча, под которым раскрылся", even.bloom == Beams.B, "цветок %d" % even.bloom)
	remove_machine(even.cell)


# ------------------------------------------------------------------ КОЛЛЕКТОР И СМЕСИТЕЛЬ

func _sources() -> void:
	_day()
	# Коллектор днём даёт белый луч — без топлива.
	var col: Collector = put_machine("Collector", Vector2i(_x0 + 18, ROW), 0) as Collector
	var white: LightBud = _bud(21)
	col._check_sky()
	await wait(0.6)
	_flush()
	ok("коллектор днём светит в росток белым", col.emitting() and white.lit == Beams.W, "луч %d" % white.lit)
	remove_machine(col.cell)
	remove_machine(white.cell)
	# Красный (уголь) и зелёный (медная руда) в смеситель — жёлтый на ростке.
	var red: Burner = put_machine("Burner", Vector2i(_x0 + 24, ROW), 0) as Burner
	var green: Burner = put_machine("Burner", Vector2i(_x0 + 26, ROW - 2), 1) as Burner
	var mixer: Mixer = put_machine("Mixer", Vector2i(_x0 + 26, ROW), 0) as Mixer
	var yellow: LightBud = _bud(29)
	red.add_fuel(IDs.I.COAL, 2)
	green.add_fuel(IDs.I.COPPER_ORE, 2)
	_flush()
	await wait(0.6)
	_flush()
	await wait(0.4)
	_flush()
	ok("красный и зелёный в смесителе — на ростке жёлтый луч", mixer != null and yellow.lit == Beams.Y, "луч %d" % yellow.lit)
	for m in [red, green, mixer, yellow]:
		remove_machine(m.cell)
	_flush()


# ------------------------------------------------------------------ ПЕРВЫЙ ЦВЕТОК

func _first_bloom() -> void:
	Game.light_blooms = 0
	var bud: LightBud = _bud(16)
	bud.beam_receive(Beams.R)
	ok("первый цветок мира растёт вдвое быстрее", is_equal_approx(LightBud.speed(), Balance.LIGHT_BUD_FIRST_K)
			and is_equal_approx(bud.seconds_left(), 240.0), "осталось %.1f с" % bud.seconds_left())
	var early: bool = bud.shine(239.0)
	var done: bool = bud.shine(1.5)
	ok("ему хватает четырёх минут красного луча — одной смены", not early and done and bud.bloom == Beams.R)
	ok("после первого цветка срок обычный", Game.light_blooms == 1 and is_equal_approx(LightBud.speed(), 1.0))
	remove_machine(bud.cell)


# ------------------------------------------------------------------ ЗОВ

## Строка раздела «ЦВЕТЫ СВЕТА» доски хозяйства ({} — раздела или строки нет).
func _row() -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		if String(s["title"]) == "ЦВЕТЫ СВЕТА" and not (s["rows"] as Array).is_empty():
			return s["rows"][0]
	return {}


func _called() -> Array:
	var out: Array = []
	for c in FarmBoard.build(player)["calls"]:
		if String(c["name"]).contains("света"):
			out.append(c)
	return out


func _calls() -> void:
	Game.light_blooms = 1
	stand_at_cell(Vector2i(_x0, ROW))
	ok("ростков нет — раздела «ЦВЕТЫ СВЕТА» на доске нет", _row().is_empty())
	var bud: LightBud = _bud(30)
	var row: Dictionary = _row()
	ok("посаженный росток на доске: ждёт первого луча и не зовёт", int(row.get("mark", -1)) == FarmBoard.Mark.IDLE
			and String(row.get("text", "")) == "ждёт первого луча" and _called().is_empty(), str(row))
	bud.beam_receive(Beams.R)
	bud.shine(480.0 * 0.3)
	row = _row()
	ok("под лучом — растёт: строка без «?»", int(row.get("mark", -1)) == FarmBoard.Mark.OK
			and String(row.get("text", "")) == "растёт под красным лучом: 30 %" and _called().is_empty(), str(row))
	bud.beam_receive(0)
	row = _row()
	var dark: Array = _called()
	ok("луч погас посреди роста — росток зовёт «темно»: строка «?» со стрелкой и шагами", int(row.get("mark", -1)) == FarmBoard.Mark.ASK
			and String(row.get("text", "")).begins_with("темно: луч погас") and dark.size() == 1
			and String(dark[0]["where"]).contains("30"), "%s · %s" % [str(row.get("text", "")), str(dark)])
	var key_dark: String = String(dark[0]["key"]) if not dark.is_empty() else ""
	bud.grow = 0.4
	ok("зов «темно» тот же, сколько бы процентов ни выросло", _called().size() == 1 and String(_called()[0]["key"]) == key_dark)
	# Колокольчик звенит один раз.
	_hud.reset_calls()
	for k in int(ceil(HUD.CALL_MUTE / HUD.STATE_RECHECK_SEC)) + 1:
		_hud._note_calls()
	var rings0: int = _hud.call_rings
	bud.beam_receive(Beams.R)
	UI.journal.refresh_board()
	_hud._note_calls()
	bud.shine(480.0)
	UI.journal.refresh_board()
	_hud._note_calls()
	row = _row()
	var open: Array = _called()
	ok("раскрылся вдали от хозяина — зовёт «раскрылся», колокольчик звенит", bud.bloom == Beams.R and not bud.seen
			and int(row.get("mark", -1)) == FarmBoard.Mark.ASK and String(row.get("text", "")) == "раскрылся (красный): сорви лепестки"
			and String(row.get("name", "")) == "Цветок света" and int(row.get("icon", -1)) == IDs.I.PETAL_R
			and open.size() == 1 and String(open[0]["key"]) != key_dark and _hud.call_rings == rings0 + 1,
			"%s · звонков %d" % [str(row), _hud.call_rings - rings0])
	await wait(1.2)
	ok("хозяин далеко — цветок зовёт и дальше", not bud.seen and _called().size() == 1)
	# Хозяин подошёл: дальше цветок просто светит.
	stand_at_cell(bud.cell + Vector2i(-2, 0))
	await wait(1.2)
	row = _row()
	ok("хозяин подошёл — цветок больше не зовёт: цветёт и светит", bud.seen and bud.bloom == Beams.R
			and int(row.get("mark", -1)) == FarmBoard.Mark.OK and String(row.get("text", "")) == "цветёт и светит: красный"
			and _called().is_empty(), str(row))
	ok("раскрывшийся цветок светится: рядом светлее, чем вдали", World.light_at(bud.cell) > 0.0)
	# Чужой росток на доску героя не идёт.
	bud.owner_uid = 987654
	ok("чужой росток героя не зовёт и на его доске не стоит", _row().is_empty())
	remove_machine(bud.cell)
	_hud.reset_calls()
	stand_at_cell(Vector2i(_x0, ROW))


# ------------------------------------------------------------------ ПОМЯЛ НАЛЁТ

## Плашка и доска говорили про помятый росток «растёт под красным лучом: N %», а он стоял на месте.
func _dent() -> void:
	Game.light_blooms = 1
	var burner: Burner = put_machine("Burner", Vector2i(_x0 + 36, ROW), 0) as Burner
	var bud: LightBud = _bud(39)
	burner.add_fuel(IDs.I.COAL, 6)
	_flush()
	await wait(0.3)
	_flush()
	await wait(1.0)
	bud.raid_stop()
	var grow0: float = bud.grow
	await wait(2.0)
	ok("тени помяли росток — луч на нём, а рост стоит", bud.lit == Beams.R and grow0 > 0.0 and is_equal_approx(bud.grow, grow0),
			"луч %d, рост %.5f → %.5f" % [bud.lit, grow0, bud.grow])
	var row: Dictionary = _row()
	var calls: Array = _called()
	ok("доска зовёт чинить, а не говорит «растёт»", int(row.get("mark", -1)) == FarmBoard.Mark.ASK
			and String(row.get("text", "")) == "помят налётом: почини камнем" and calls.size() == 1
			and String(calls[0]["key"]).ends_with(LightBud.WHY_DENT), "%s · %s" % [str(row), str(calls)])
	stand_at_cell(bud.cell + Vector2i(1, 0))
	select_empty_slot()
	aim(World.cell_to_world(bud.cell))
	await wait(0.4)
	ok("плашка говорит, что росток помят и чем чинить",
			_hud.hint_text.begins_with("Росток помят: почини камнем или хламом"), "«%s»" % _hud.hint_text)
	var paw: int = player.inv.selected
	player.inv.slots[paw] = ItemStack.new(IDs.I.STONE, 5)
	await wait(0.4)
	ok("камень в лапе — починить", _hud.hint_text == HUD.HINT_REPAIR, "«%s»" % _hud.hint_text)
	hold(KEY_E)
	var fixed: bool = await wait_until(func() -> bool: return not bud.raid_stopped and bud.hp >= bud.max_hp, 5.0)
	release(KEY_E)
	await wait(1.0)
	ok("починили камнем — растёт дальше с того же места", fixed and bud.lit == Beams.R and bud.grow > grow0
			and String(_row().get("text", "")).begins_with("растёт под красным лучом") and _called().is_empty(),
			"прочность %.0f, рост %.5f → %.5f" % [bud.hp, grow0, bud.grow])
	player.inv.slots[paw] = ItemStack.new()
	remove_machine(burner.cell)
	remove_machine(bud.cell)
	var ember: Ember = put_machine("Ember", Vector2i(_x0 + 36, ROW), 0) as Ember
	ember.raid_stop()
	ok("помятый огонёк не горит и говорит почему", not ember.lit()
			and ember.logic_hint() == "Огонёк помят: почини камнем или хламом", ember.logic_hint())
	remove_machine(ember.cell)
	_flush()
	stand_at_cell(Vector2i(_x0, ROW))


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func _save_load() -> void:
	Game.light_blooms = 1
	var grown: LightBud = _bud(33)
	grown.beam_receive(Beams.G)
	grown.shine(480.0 * 0.25)
	grown.beam_receive(Beams.B)
	grown.shine(480.0 * 0.2)
	grown.harvests = 2
	var open: LightBud = _bud(36)
	open.beam_receive(Beams.W)
	open.shine(960.0)
	open.seen = true
	Game.light_blooms = 3
	# Пакет сети: рост, луч, цветок и хозяин доходят до клиента.
	var copy: LightBud = LightBud.new()
	var used: int = copy.apply_net_state(grown.net_state())
	ok("пакет сети читается целиком: рост, луч, «уже срывали» и хозяин", used == grown.net_state().size()
			and absf(copy.grow - grown.grow) < 0.01 and copy.lit == Beams.B and copy.bloom == 0 and copy.harvests > 0
			and copy.stage() == LightBud.STAGE_BUD and copy.owner_uid == Chest.owner_tag(grown.owner_uid),
			"рост %.3f, луч %d, хозяин %d" % [copy.grow, copy.lit, copy.owner_uid])
	copy.apply_net_state(open.net_state())
	ok("и раскрывшийся цветок: цвет и «хозяин видел»", copy.bloom == Beams.W and copy.seen and copy.stage() == LightBud.STAGE_OPEN)
	copy.free()
	var d: Dictionary = Save.decode(Save.encode(Save.gather()))
	var cell_a: Vector2i = grown.cell
	var cell_b: Vector2i = open.cell
	var grow0: float = grown.grow
	ok("файл читается обратно", Save.apply(d), Save.last_error)
	var a: LightBud = World.machines.get(cell_a) as LightBud
	var b: LightBud = World.machines.get(cell_b) as LightBud
	ok("ростки вернулись из файла", a != null and b != null)
	if a == null or b == null:
		return
	ok("рост, доли цвета, счёт лепестков и хозяин — как были", absf(a.grow - grow0) < 0.0001 and a.lead() == Beams.G
			and a.harvests == 2 and a.mine(player) and a.bloom == 0, "рост %.4f, ведёт %d" % [a.grow, a.lead()])
	ok("раскрывшийся — раскрыт, того же цвета, и не зовёт заново", b.bloom == Beams.W and b.seen and b.grow == 1.0)
	ok("счёт цветков мира сохранён", Game.light_blooms == 3)
	await wait(1.0)
	ok("после загрузки без луча росток тёмный и не растёт", a.lit == 0 and absf(a.grow - grow0) < 0.0001)
	# Файл до цветка света: счётчика в нём нет — в том мире ещё ни один не раскрылся.
	var old: Dictionary = Save.decode(Save.encode(Save.gather()))
	(old["game"] as Dictionary).erase("light_blooms")
	ok("файл без счётчика цветков грузится: первый цветок ещё впереди", Save.apply(old) and Game.light_blooms == 0)
	remove_machine(cell_a)
	remove_machine(cell_b)
	stand_at_cell(Vector2i(_x0, ROW))


# ------------------------------------------------------------------ СНЯЛИ РАСКРЫВШИЙСЯ

func _dropped_petals() -> void:
	Game.light_blooms = 1
	stand_at_cell(Vector2i(_x0, ROW))
	var bud: LightBud = _bud(2)
	bud.beam_receive(Beams.C)
	bud.shine(720.0)
	ok("под голубым лучом раскрылся голубой цветок", bud.bloom == Beams.C)
	var item: int = bud.dismantle()
	ok("снятый росток возвращается предметом", item == IDs.I.LIGHT_BUD)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PETAL_C) == Balance.LIGHT_BUD_PETALS, 4.0)
	stand_at_cell(Vector2i(_x0 + 2, ROW))
	if not got:
		got = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PETAL_C) == Balance.LIGHT_BUD_PETALS, 4.0)
	ok("лепестки снятого цветка не пропали: упали на землю и подобраны", got, "лепестков %d" % player.inv.count_of(IDs.I.PETAL_C))
	player.inv.remove_id(IDs.I.PETAL_C, player.inv.count_of(IDs.I.PETAL_C))
	stand_at_cell(Vector2i(_x0, ROW))


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	var r: Dictionary = DB.find_recipe_for(IDs.I.LIGHT_BUD)
	ok("росток делают лапками: два цветка и фонарь; раздел крафта — «Лучи»", not r.is_empty()
			and int(r["in"].get(IDs.I.FLOWER, 0)) == 2 and int(r["in"].get(IDs.I.LAMP, 0)) == 1 and int(r["amount"]) == 1
			and CraftCats.of(IDs.I.LIGHT_BUD) == CraftCats.BEAMS, str(r))
	var sold: Array = []
	for mask in range(1, 8):
		var petal: int = LightBud.petal_of(mask)
		for g in Farm.GOODS:
			if int(g[0]) == petal:
				sold.append("прилавок: %s" % DB.item_name(petal))
		for b in Mail.GOODS:
			for g in Mail.GOODS[b]:
				if int(g[0]) == petal:
					sold.append("почта: %s" % DB.item_name(petal))
		if DB.item_food(petal) > 0.0 or Balance.FUEL.has(petal):
			sold.append("еда или топливо: %s" % DB.item_name(petal))
	ok("лепестки не продаются за рыбки, не едятся и не горят", sold.is_empty(), str(sold))
	ok("в мастерской и главе росток обычный: постройка создаётся по имени", MachineBase.create("LightBud") is LightBud
			and MachineBase.machine_item_id("LightBud") == IDs.I.LIGHT_BUD)
