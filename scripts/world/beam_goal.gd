class_name BeamGoal
extends RefCounted
## Как подвести белый луч к споровой грядке: сделать коллектор → поставить его на уровне грядки →
## открыть над ним небо → повернуть → убрать стену с пути. Спрашивают карточка груза (Voyage: волокно
## входит в груз для «Грибного леса») и подсказки световой мастерской (HUD, «?» у цели).
##
## Проверка «поймёт ли новичок» 24.12.2026 (#1516): уроки мастерской спрятаны под «?», и со светом новичок
## впервые встречается в грузе — двадцать четыре волокна. Грядка стояла в темноте, а карточка говорила одно
## «Споровая грядка: нет белого луча»: ни коллектора, ни неба над ним, ни поворота.


## Почему грядка стоит; "" — растёт или грядки нет. Координаты — только из Beams.break_points, reason wall.
static func pause(bed: SporeBed) -> String:
	if bed == null:
		return ""
	if bed.raid_stopped:
		return Tr.s(MachineBase.REPAIR_AFTER_RAID)
	if bed.tray >= Balance.SPORE_BED_TRAY:
		return Tr.s("Выход полон — забери")
	if bed.lit:
		return ""
	if Game.is_night():
		return Tr.s("Ночь: свет гаснет")
	var wall: Vector2i = white_wall(bed)
	if wall.x >= 0:
		return Tr.s("Луч перекрыт: стена (%d, %d)") % [wall.x, wall.y]
	return Tr.s(SporeBed.ST_DARK)


## Белая стена на луче к этой грядке. Нет честной клетки — (-1, -1), не выдумка.
static func white_wall(bed: SporeBed) -> Vector2i:
	if World.beams == null:
		return Vector2i(-1, -1)
	var bed_c: Vector2i = World.world_to_cell(bed.global_position)
	var best: Vector2i = Vector2i(-1, -1)
	var best_d: int = World.W + World.H
	for p in World.beams.break_points:
		if str(p.get("reason", "")) != "wall":
			continue
		if (int(p.get("color", 0)) & 7) != 7:
			continue
		var cell: Vector2i = p.get("cell", Vector2i(-1, -1))
		if not World.in_bounds(cell.x, cell.y):
			continue
		if not World.is_solid_cell(cell) and World.get_tile_v(cell) != IDs.T.ROOM_PANEL:
			continue
		var offset := bed_c - cell
		var d := maxi(absi(offset.x), absi(offset.y))
		if d >= best_d:
			continue
		var reach: Dictionary = p.get("reach", {})
		for dir in reach:
			if offset == Beams.DIR[int(dir)] * d and d <= int(reach[dir]):
				best_d = d
				best = cell
				break
	return best


## Ближайший к грядке коллектор, чей луч до неё достанет. null — такого нет.
static func collector_near(bed: SporeBed) -> Collector:
	var nearest: int = Balance.BEAM_LEN_WHITE + 1
	var best: Collector = null
	for machine in World.machines.values():
		if not is_instance_valid(machine) or not machine is Collector:
			continue
		var offset: Vector2i = machine.cell - bed.cell
		var distance: int = absi(offset.x) + absi(offset.y)
		if distance < nearest:
			nearest = distance
			best = machine
	return best


## Шаг к лучу для героя p: line — что сделать (ключ, переводит тот, кто показывает), plate — как, на языке
## игрока, at — куда стрелка (INF — к грядке). line "" — осталось проверить путь луча; {} — коллектор
## нужен, а чертежа на него нет.
static func step(p, bed: SporeBed) -> Dictionary:
	var collector: Collector = collector_near(bed)
	if collector == null:
		if p != null and p.inv.count_of(IDs.I.COLLECTOR) > 0:
			return {"line": "Поставь коллектор у грядки", "at": Vector2.INF,   # i18n: таблица
					"plate": Tr.s("На уровне грядки, под открытым небом")}
		if Game.has_blueprint(IDs.I.COLLECTOR):
			return {"line": "Сделай коллектор", "plate": Tr.s("Открой рецепт на карточке"), "at": Vector2.INF}   # i18n: таблица
		return {}
	var out: Dictionary = {"line": "", "at": collector.global_position}
	if collector.raid_stopped:
		return out.merged({"line": "Почини коллектор", "plate": Tr.s(MachineBase.REPAIR_AFTER_RAID)}, true)   # i18n: таблица
	if not collector.sky_open:
		return out.merged({"line": "Открой небо над коллектором", "plate": Tr.s("Убери крышу над коллектором")}, true)   # i18n: таблица
	var way: Vector2i = bed.cell - collector.cell
	if way.x != 0 and way.y != 0:
		return out.merged({"line": "Поставь коллектор на уровне грядки", "plate": Tr.s("Оставь прямой проход для луча")}, true)   # i18n: таблица
	if way.sign() != Beams.DIR[collector.dir]:
		return out.merged({"line": "Поверни коллектор к грядке", "plate": Tr.s("«Строить» · тап по коллектору")   # i18n: таблица
				if UI.touch_on else Tr.s("Правая кнопка мыши по коллектору")}, true)
	return out.merged({"plate": Tr.s("Проверь путь от коллектора до грядки")}, true)


## Коллектора у тёмной грядки нет, и в рюкзаке его нет: сперва сделать (Voyage._make_step).
static func wants_collector(p, bed: SporeBed) -> bool:
	return bed != null and not bed.lit and bed.tray == 0 and not bed.raid_stopped and collector_near(bed) == null \
			and p != null and is_instance_valid(p) and p.inv.count_of(IDs.I.COLLECTOR) == 0 and Game.has_blueprint(IDs.I.COLLECTOR)


## Строка под целью «волокно» и куда ведёт стрелка: {detail, at}.
static func card(p, bed: SporeBed) -> Dictionary:
	var out: Dictionary = {"at": bed.global_position}
	if bed.tray > 0:
		return out.merged({"detail": Tr.s("Забери волокно: %s у грядки") % (Tr.s("тап [E]") if UI.touch_on else "[E]")})
	if bed.lit and not bed.raid_stopped:
		return out.merged({"detail": Tr.s("Грядка растёт под белым лучом")})
	var why: String = pause(bed)
	var todo: Dictionary = step(p, bed)
	# Старый мир без стартового чертежа: коллектор сделать не из чего, пока не прочитан терминал.
	if todo.is_empty() and not bed.raid_stopped:
		return out.merged({"detail": "%s: %s · %s" % [Tr.s(DB.item_name(IDs.I.COLLECTOR)),
				ItemNotes.how_to_get(IDs.I.COLLECTOR), Tr.s(SporeBed.ST_DARK)]})
	# Коллектора ещё нет — ночь его поставить не мешает; остальное сперва объясняет сама грядка.
	if todo.is_empty() or (why != Tr.s(SporeBed.ST_DARK) and (bed.raid_stopped or collector_near(bed) != null)):
		return out.merged({"detail": "%s: %s" % [Tr.s(DB.item_name(IDs.I.SPORE_BED)), Tr.lower(why.left(1)) + why.substr(1)]})
	if todo["at"] != Vector2.INF:
		out["at"] = todo["at"]
	var words: PackedStringArray = []
	if todo["line"] != "":
		words.append(Tr.s(String(todo["line"])))
	words.append(String(todo["plate"]))
	return out.merged({"detail": " · ".join(words)})
