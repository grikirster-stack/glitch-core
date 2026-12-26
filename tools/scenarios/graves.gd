extends ScenarioBase
## Могилки (Graves): где погиб герой, остаётся могилка — своя у каждого места.
##  * упал на лугу — камень с надписью «хотел полетать…»; утонул — ракушка на дне;
##    в пещере — горка камней с кристаллом; у лавы — обугленный камень; в Мурграде —
##    деревянный крестик; у лагеря — табличка станции;
##  * у Гор, Адского края и Города — свой камень и свои слова о месте («В горах»,
##    «В Адском краю», «В Городе котиков»), а не «На лугу»;
##  * у каждой свой рисунок (хэш места, ника и жизни), жизни из девяти считаются;
##  * E — надпись, с цветком в руке — цветок на могилку (рюкзак −1); со ступеньки выше,
##    вплотную к могилке, E тоже по ней;
##  * сохранение помнит могилки, новый мир — без них.

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	player.invuln = 0.0
	World.set_graves([])
	# 1. Упал на лугу (не в деревне и не у лагеря).
	var lane: Vector2i = _lane()
	ok("ровное место на лугу", lane.x >= 0, str(lane))
	player.global_position = Vector2(float(lane.x * World.TILE) + 8.0, float(lane.y * World.TILE) - 11.5)
	await _kill("fall")
	ok("могилка на лугу", _last_kind() == "meadow" and _last()["cause"] == "fall", str(_last()))
	ok("надпись: упал", "\n".join(Graves.epitaph(_last())).contains(String(player.nick if player.nick != "" else "")))
	var lines0: PackedStringArray = Graves.epitaph(_last())
	ok("в надписи — ник, смена и жизни", lines0[0].length() > 4 and lines0[2].contains("День") and lines0[3].contains("8 из 9"),
			" | ".join(lines0))
	# 1а. То же место в других краях: свой камень и свои слова о месте.
	var home: String = World.biome
	var lands: Dictionary = {Biomes.MOUNTAINS: ["peak", "В горах"], Biomes.HELL: ["ash", "В Адском краю"],
			Biomes.CITY: ["city", "В Городе котиков"]}
	var wrong: Array = []
	for b in lands:
		World.biome = b
		var k: String = Graves.kind_at(lane + Vector2i(0, -1), false, "fall")
		if k != String(lands[b][0]) or Graves.place_name({"kind": k}) != String(lands[b][1]):
			wrong.append("%s: %s, %s" % [b, k, Graves.place_name({"kind": k})])
	World.biome = home
	ok("в Горах, Адском краю и Городе — свои могилки и слова о месте", wrong.is_empty(), str(wrong))
	var toneless: Array = Graves.KINDS.filter(func(kd) -> bool: return not Grave.TONES.has(kd))
	ok("у каждого вида могилки свои тона", toneless.is_empty(), str(toneless))
	# 2. Там же ещё раз — другая могилка (вторая жизнь).
	await _kill("fall")
	ok("вторая жизнь — своя могилка", World.graves.size() == 2 and int(World.graves[0]["seed"]) != int(World.graves[1]["seed"])
			and Graves.epitaph(_last())[3].contains("7 из 9"), Graves.epitaph(_last())[3])
	# 3. Утонул в озере.
	if not World.lakes.is_empty():
		var lk: Array = World.lakes[0]
		var wx: int = int(lk[0]) + int(lk[1]) / 2
		var wy: int = -1
		for y in range(0, World.H):
			if World.get_tile(wx, y) == IDs.T.WATER:
				wy = y + 1
				break
		player.global_position = World.cell_to_world(Vector2i(wx, wy))
		await _kill("drown")
		ok("утонул — ракушка на дне", _last_kind() == "water", str(_last()))
	# 4. В пещере.
	var cave: Vector2i = _cave_cell()
	ok("пещера под землёй", cave.x >= 0, str(cave))
	player.global_position = World.cell_to_world(cave)
	await _kill("shadow")
	ok("в пещере — горка камней или обсидиан", _last_kind() in ["cave", "deep"] and int(_last()["depth"]) > 3, str(_last()))
	ok("в надписи — глубина", Graves.epitaph(_last())[2].contains("под землёй"), Graves.epitaph(_last())[2])
	# 5. У лавы.
	var lava: Vector2i = _lava_cell()
	if lava.x >= 0:
		player.global_position = World.cell_to_world(lava + Vector2i(0, -1))
		await _kill("lava")
		ok("у лавы — обугленный камень", _last_kind() == "lava", str(_last()))
	# 6. В Мурграде и у лагеря.
	if World.village_cell.x >= 0:
		player.global_position = World.cell_to_world(World.village_cell + Vector2i(-20, -1))
		await _kill("giant")
		ok("в Мурграде — крестик", _last_kind() == "village", str(_last()))
	player.global_position = World.spawn_point + Vector2(-90.0, 0.0)
	await _kill("ninja")
	ok("у лагеря — табличка станции", _last_kind() == "camp", str(_last()))
	# Все разные.
	var seeds: Dictionary = {}
	var kinds: Dictionary = {}
	for g in World.graves:
		seeds[int(g["seed"])] = true
		kinds[String(g["kind"])] = true
	ok("все могилки разные", seeds.size() == World.graves.size() and kinds.size() >= 5,
			"могилок %d, видов %s" % [World.graves.size(), str(kinds.keys())])
	ok("узлы могилок в мире", get_tree().get_nodes_in_group("grave").size() >= World.graves.size())
	# 7. E: надпись и цветок.
	var gi: int = 0
	var gpos: Vector2 = World.grave_node(gi).global_position
	# У растения E — растению (Player.interact_target), а рядом с могилкой могли оказаться
	# колоски или росток, который посадил рассвет: проверяем могилку без соседей.
	for p in World.plants:
		if is_instance_valid(p) and p.global_position.distance_to(gpos) < 4.0 * float(World.TILE):
			p.alive = false
	player.global_position = gpos + Vector2(-14.0, -12.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	ok("E по могилке — цель «могилка»", String(player.interact_target().get("kind", "")) == Player.ET_GRAVE)
	player.inv.slots[player.inv.selected] = ItemStack.new(IDs.I.FLOWER, 3)
	var fl0: int = int(World.graves[gi]["flowers"])
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.2)
	ok("цветок на могилку", int(World.graves[gi]["flowers"]) == fl0 + 1 and player.inv.count_of(IDs.I.FLOWER) == 2,
			"цветов %d, в рюкзаке %d" % [int(World.graves[gi]["flowers"]), player.inv.count_of(IDs.I.FLOWER)])
	await _from_step(gi)
	# 8. Сохранение и новый мир.
	var n: int = World.graves.size()
	ok("сохранение записано", Save.save_game("graves_test"))
	_make()
	ok("новый мир — без могилок", World.graves.is_empty() and get_tree().get_nodes_in_group("grave").filter(
			func(g) -> bool: return not g.is_queued_for_deletion()).is_empty())
	ok("загрузка вернула могилки", Save.load_game("graves_test") and World.graves.size() == n
			and int(World.graves[gi]["flowers"]) == fl0 + 1, "%d" % World.graves.size())
	Save.remove("graves_test")
	World.set_graves([])
	player.invuln = 1.0e9
	# Таймеры возрождения main.gd от каждой гибели ещё тикают — пусть отработают здесь,
	# а не в следующем сценарии.
	await wait(Balance.RESPAWN_DELAY + 0.4)
	clear_input()
	finish()


## Котик на ступеньку выше, вплотную к могилке: E всё равно по ней. Расстояние до могилки
## считается от середины её клетки, а не от основания — иначе со ступеньки было 31 px при
## досягаемости 30 (сид 6006: место у могилки на лугу на клетку выше неё).
func _from_step(gi: int) -> void:
	var step: Vector2i = _step_side(gi)
	if step.x < 0:
		ok("рядом с могилкой есть место для ступеньки", false, str(World.graves[gi]))
		return
	var cells: Array = [step, step + Vector2i(0, -1), step + Vector2i(0, -2)]
	var keep: Array = []
	for c in cells:
		keep.append(World.get_tile_v(c))
	World.set_tile(step.x, step.y, IDs.T.STONE)
	World.set_tile(step.x, step.y - 1, IDs.T.AIR)
	World.set_tile(step.x, step.y - 2, IDs.T.AIR)
	player.global_position = Vector2(float(step.x * World.TILE) + 8.0, float(step.y * World.TILE) - 11.5)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var gpos: Vector2 = World.grave_node(gi).global_position
	ok("котик на ступеньку выше, вплотную к могилке, — E всё равно по ней",
			String(player.interact_target().get("kind", "")) == Player.ET_GRAVE,
			"до основания могилки %.0f px" % player.global_position.distance_to(gpos))
	for k in cells.size():
		World.set_tile((cells[k] as Vector2i).x, (cells[k] as Vector2i).y, int(keep[k]))


## Клетка сбоку от могилки gi, где нет другой могилки и постройки ((−1, −1) — нет такой).
func _step_side(gi: int) -> Vector2i:
	var gc: Vector2i = Vector2i(int(World.graves[gi]["x"]), int(World.graves[gi]["y"]))
	for sx in [-1, 1]:
		var c: Vector2i = gc + Vector2i(sx, 0)
		var taken: bool = World.machines.has(c) or World.machines.has(c + Vector2i(0, -1))
		for g in World.graves:
			var o: Vector2i = Vector2i(int(g["x"]), int(g["y"]))
			if o == c or o == c + Vector2i(0, -1) or o == c + Vector2i(0, -2):
				taken = true
		if not taken:
			return c
	return Vector2i(-1, -1)


func _kill(cause: String) -> void:
	player.vel = Vector2.ZERO
	player.invuln = 0.0
	player.damage(1000.0, Vector2.ZERO, cause)
	await wait(0.1)
	if scene.has_method("_respawn"):
		scene.call("_respawn")
	player.invuln = 0.0
	await wait(0.1)


func _last() -> Dictionary:
	return World.graves[-1] if not World.graves.is_empty() else {}


func _last_kind() -> String:
	return String(_last().get("kind", ""))


func _lane() -> Vector2i:
	var keep: Array = World._pack_keepout()
	for x in range(30, World.W - 30, 3):
		var bad: bool = false
		for z in keep:
			if x > int(z.x) - 4 and x < int(z.y) + 4:
				bad = true
		var g: int = World.surface[x]
		if bad or World.get_tile(x, g) != IDs.T.GRASS or World.get_tile(x, g - 1) != IDs.T.AIR or g > World.SEA_LEVEL - 2:
			continue
		# Соседние столбцы той же высоты: у могилки котик встаёт сбоку (п. 7), и с обрыва рядом он
		# падал ниже, дальше досягаемости E (сид 2718: слева от могилки земля на три клетки ниже).
		if World.surface[x - 1] != g or World.surface[x + 1] != g:
			continue
		return Vector2i(x, g)
	return Vector2i(-1, -1)


func _cave_cell() -> Vector2i:
	for x in range(40, World.W - 40, 5):
		for y in range(World.surface[x] + 12, World.H - 40):
			if World.get_tile(x, y) == IDs.T.AIR and DB.tile_solid(World.get_tile(x, y + 1)) \
					and World.get_tile(x, y - 1) == IDs.T.AIR and World.biome_at(x, y) == 1:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _lava_cell() -> Vector2i:
	for x in range(20, World.W - 20, 2):
		for y in range(120, World.H - 4):
			# Мелкая: посреди глубокого лавового озера могилке не на что встать, и её там нет (сид 2026).
			if World.get_tile(x, y) == IDs.T.LAVA and World.get_tile(x, y - 1) == IDs.T.AIR \
					and Graves.ground_at(Vector2i(x, y - 1)).x >= 0:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
