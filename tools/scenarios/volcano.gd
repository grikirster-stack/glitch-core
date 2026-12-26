extends ScenarioBase
## Вулкан Адского края (Volcano, docs/rocket.md).
##  * гора: есть в Адском краю и только в нём, тот же сид — та же гора, мимо лагеря и деревни, по
##    склону можно подняться, лава в кратере стоит и не утекает;
##  * карточка «Поднимись к вулкану», рыбки за подъём — один раз;
##  * извержение по часам: предупреждение, фонтан и камни, остывшая добыча; крыша на склоне цела;
##  * динамит в кратере будит вулкан, стенки затягиваются; сразу второй раз — «не отдохнул»;
##  * забитый камнем кратер спит, взрыв его будит;
##  * сохранение помнит подъём; в мире из прежнего файла (без горы) вулкана нет.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	ok("на лугу вулкана нет", World.volcano == null)
	_seeds()
	make_biome(Biomes.HELL, _seed0)
	Game.day_number = 1
	Game.time_of_day = 0.3
	await wait(0.3)
	var v: Volcano = World.volcano
	ok("в Адском краю есть вулкан", v != null and v.alive)
	if v == null:
		finish()
		return
	_hill(v)
	v = World.volcano   # _hill построил мир заново
	await _lava_holds(v)
	await _visit(v)
	await _erupt(v)
	await _dynamite(v)
	await _plug(v)
	_save()
	await _old_world()
	Volcano.in_scenario = false
	Game.fish_in_scenario = false
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	ok("зарево погасло вместе с вулканом", Volcano.light() == Vector4.ZERO)
	ok("на лугу вулкана прошлого мира не осталось", World.volcano == null and Volcano.card().is_empty())
	clear_input()
	finish()


# ------------------------------------------------------------------ ГОРА

## Гора встаёт на разных сидах, не задевая лагерь и деревню.
func _seeds() -> void:
	var have: int = 0
	var clear: bool = true
	var said: PackedStringArray = PackedStringArray()
	for s in [_seed0 + 1, 4242, 12345, 777]:
		make_biome(Biomes.HELL, int(s))
		var v: Volcano = World.volcano
		if v == null:
			said.append("%d: нет" % int(s))
			continue
		have += 1
		clear = clear and _clear_of_camp(v)
		said.append("%d: в %d столбцах, высота %d" % [int(s), v.cx - World.W / 2, v.base - v.peak])
	ok("вулкан встаёт на разных сидах, мимо лагеря и деревни", have >= 3 and clear, "; ".join(said))


func _clear_of_camp(v: Volcano) -> bool:
	var span: int = Volcano.HALF + Volcano.FOOT
	var fine: bool = absi(v.cx - World.W / 2) >= span + 18
	if World.village_cell.x >= 0 and World.village_mode != World.V_DEEP:
		fine = fine and absi(v.cx - World.village_cell.x) >= World.VILLAGE_HALF + span
	return fine


func _hill(v: Volcano) -> void:
	ok("гора высокая и не задевает лагерь и деревню", v.base - v.peak >= Volcano.TALL_MIN and _clear_of_camp(v),
			"высота %d, от лагеря %d" % [v.base - v.peak, absi(v.cx - World.W / 2)])
	var step: int = 0
	var solid: bool = true
	for side in [-1, 1]:
		for dx in range(Volcano.RIM, Volcano.HALF):
			var a: int = World.surface[v.cx + int(side) * dx]
			var b: int = World.surface[v.cx + int(side) * (dx + 1)]
			step = maxi(step, absi(a - b))
			solid = solid and DB.tile_solid(World.get_tile(v.cx + int(side) * dx, a))
	ok("по склону можно подняться прыжками: уступ не выше трёх клеток", step <= 3 and solid, "уступ %d" % step)
	var lava: bool = true
	for c in v.pool_cells():
		lava = lava and World.get_tile_v(c) == IDs.T.LAVA
	var glass: int = 0
	for c in v.shell_cells():
		if World.get_tile_v(c) == IDs.T.OBSIDIAN:
			glass += 1
	ok("в кратере лавовое озеро, стенки — обсидиан", lava and glass == v.shell_cells().size(), "обсидиана %d" % glass)
	var sulfur: int = 0
	for i in v.old_surface.size():
		for y in range(World.surface[v.old_from + i], v.old_surface[i]):
			sulfur += 1 if World.get_tile(v.old_from + i, y) == IDs.T.SULFUR_ORE else 0
	ok("серы на горе — несколько пятен, а не россыпь: бомба не должна стать дешевле копания",
			sulfur > 0 and sulfur <= Volcano.SULFUR_SPOTS * 4, "клеток %d" % sulfur)
	ok("у лагеря табличка «Вулкан»", v.sign_node != null and is_instance_valid(v.sign_node))
	var at: int = v.cx
	var top: int = v.peak
	var tiles: int = hash(World.tiles)
	make_biome(Biomes.HELL, _seed0)
	ok("тот же сид — тот же мир с той же горой", World.volcano != null and World.volcano.cx == at
			and World.volcano.peak == top and hash(World.tiles) == tiles)


func _pool_lava(v: Volcano) -> int:
	var n: int = 0
	for c in v.pool_cells():
		if World.get_tile_v(c) == IDs.T.LAVA:
			n += 1
	return n


func _lava_holds(v: Volcano) -> void:
	for c in v.pool_cells():
		World._lava_mark_around(c.x, c.y)
	await wait(2.0)
	ok("лава стоит в кратере и не утекает", _pool_lava(v) == v.pool_cells().size(), "клеток %d" % _pool_lava(v))


# ------------------------------------------------------------------ КАРТОЧКА И ПОДЪЁМ

func _visit(v: Volcano) -> void:
	Volcano.in_scenario = true
	Game.volcano_seen = []
	var card: Dictionary = Game.voyage.card(true)
	ok("первая цель края — «Поднимись к вулкану», стрелка на кромку", String(card.get("text", "")) == "Поднимись к вулкану"
			and (card.get("at", Vector2.ZERO) as Vector2).distance_to(v.rim_at()) < 1.0, str(card.get("text", "")))
	Game.fish_in_scenario = true
	Game.shift_fish = 0
	# Подъём настоящими клавишами: от подножия со стороны лагеря, бегом и прыжками.
	var side: int = 1 if v.cx < World.W / 2 else -1
	var foot: int = v.cx + side * (Volcano.HALF + 2)
	stand_at_cell(Vector2i(foot, World.surface[foot] - 1))
	await wait(0.4)
	var t0: float = now()
	var move: int = KEY_A if side > 0 else KEY_D
	hold(move)
	while Game.volcano_seen.is_empty() and now() - t0 < 40.0:
		hold(KEY_SPACE)
		await wait(0.25)
		release(KEY_SPACE)
		await wait(0.1)
	release(move)
	var came: bool = not Game.volcano_seen.is_empty()
	ok("котик сам забирается от подножия на вершину бегом и прыжками", came, "за %.1f с, клетка %s, вершина %d" % [now() - t0,
			World.world_to_cell(player.global_position), v.peak])
	player.global_position = v.rim_at()
	player.vel = Vector2.ZERO
	ok("поднялся к кратеру — рыбки", came and Game.shift_fish == Balance.VOLCANO_FISH,
			"рыбок %d" % Game.shift_fish)
	ok("второй раз рыбок нет, карточка больше не зовёт", not Game.volcano_visit(player) and Volcano.card().is_empty()
			and Game.shift_fish == Balance.VOLCANO_FISH)
	Game.fish_in_scenario = false


# ------------------------------------------------------------------ ИЗВЕРЖЕНИЕ

func _loot_count() -> int:
	var n: int = 0
	for e in get_tree().get_nodes_in_group("items"):
		if is_instance_valid(e) and not e.is_queued_for_deletion():
			n += 1
	return n


func _erupt(v: Volcano) -> void:
	# Крыша игрока на склоне: дощатый настил в пяти клетках над землёй.
	var roof: Array[Vector2i] = []
	for dx in range(16, 23):
		var c: Vector2i = Vector2i(v.cx + dx, v.slope_y(16) - 5)
		roof.append(c)
		World.set_tile(c.x, c.y, IDs.T.ROOM_PANEL)
	stand_at_cell(Vector2i(World.W / 2, World.surface[World.W / 2] - 1))
	Game.day_number = 3
	Game.time_of_day = Game.play_phase(Balance.VOLCANO_AT - Balance.VOLCANO_WARN + 1.0)
	await wait(0.5)
	ok("в нечётный день вулкан молчит", v.key == 0)
	Game.day_number = 4
	Game.time_of_day = Game.play_phase(Balance.VOLCANO_AT - Balance.VOLCANO_WARN + 0.5)
	await wait(0.5)
	ok("за полминуты до извержения — предупреждение", v.phase == Volcano.Phase.WARN and note_has("просыпается"),
			"возраст %.1f" % v.age)
	Game.time_of_day = Game.play_phase(Balance.VOLCANO_AT - 1.0)
	await wait(0.2)
	# Прыжок часов сценария больше допустимого обрывает извержение: оно идёт только по настоящим часам.
	ok("прыжок часов не разыгрывает извержение по кускам", v.key == 0)
	v._last_day = -1
	var began: bool = await wait_until(func() -> bool: return v.phase == Volcano.Phase.ERUPT, 5.0)
	ok("пришло время — извержение", began and note_has("Извержение"))
	var glow: Vector4 = Volcano.light()
	ok("зарево: полутень у кратера расступается, гора открыта на карте и из лагеря", glow.w >= 0.9
			and World.is_explored(Vector2i(v.cx, v.peak)), "сила %.2f" % glow.w)
	var hot: bool = await wait_until(func() -> bool: return v.flow_len(0) >= 3, 8.0)
	var burn: Vector2i = Vector2i(v.cx + Volcano.RIM, int(v._flows[0][0]) - 1)
	ok("поток лавы сползает по склону и жжёт, у лагеря безопасно", hot and v._hot(burn)
			and not v._hot(World.world_to_cell(player.global_position)), "столбцов %d" % v.flow_len(0))
	# Камень больно бьёт того, кто стоит на метке.
	var target: Dictionary = {}
	for rock: Dictionary in v._rocks:
		# Дальше самого длинного потока: здесь бьёт только камень.
		if float(rock["t"]) > v.age + 1.0 and absi(int(rock["x"]) - v.cx) > Volcano.RIM + 18:
			target = rock
			break
	var hp0: float = player.hp
	if not target.is_empty():
		var spot: Vector2i = Vector2i(int(target["x"]), v.ground_y(int(target["x"])) - 1)
		await wait_until(func() -> bool: return v.age >= float(target["t"]) + Volcano.ROCK_FLY - 0.4, 20.0)
		stand_at_cell(spot)
		player.invuln = 0.0
		player._regen = 0.0   # лечение раз в шесть секунд не должно попасть в замер
		await wait_until(func() -> bool: return bool(target["down"]), 3.0)
		await wait(0.1)
	ok("огненный камень бьёт того, кто на метке, но не насмерть", player.hp > 0.0
			and absf(hp0 - player.hp - Balance.VOLCANO_ROCK_HIT) < 1.5, "здоровья было %.1f, стало %.1f, причина «%s», от камня %.0f px" % [hp0, player.hp,
			player.last_cause, player.global_position.distance_to(v._rock_to(target))])
	player.invuln = 1.0e9
	player.hp = hp0
	stand_at_cell(Vector2i(World.W / 2, World.surface[World.W / 2] - 1))
	var glass0: int = _crust(v)
	var cooled: bool = await wait_until(func() -> bool: return v.phase == Volcano.Phase.COOL, 30.0)
	ok("гора затихла, упали все камни, часть — с добычей", cooled and v.landed == Balance.VOLCANO_ROCKS
			and v.loot_dropped == Balance.VOLCANO_LOOT.size(), "камней %d, добычи %d" % [v.landed, v.loot_dropped])
	var grown: int = _crust(v) - glass0
	ok("потоки застыли обсидианом — понемногу", grown >= 0 and grown <= Balance.VOLCANO_CRUST * 2, "клеток %d" % grown)
	var whole: bool = true
	for c in roof:
		whole = whole and World.get_tile_v(c) == IDs.T.ROOM_PANEL
	ok("крыша игрока на склоне цела", whole)
	ok("лава осталась в кратере", _pool_lava(v) == v.pool_cells().size(), "клеток %d" % _pool_lava(v))
	Game.time_of_day = 0.3
	Game.day_number = 5
	await wait(0.3)
	ok("наутро вулкан спит", v.key == 0)
	for c in roof:
		World.set_tile(c.x, c.y, IDs.T.AIR)


func _crust(v: Volcano) -> int:
	var n: int = 0
	for x in range(v.cx - Volcano.HALF, v.cx + Volcano.HALF + 1):
		if World.get_tile(x, World.surface[x]) == IDs.T.OBSIDIAN:
			n += 1
	return n


# ------------------------------------------------------------------ ДИНАМИТ И ВОДА

func _dynamite(v: Volcano) -> void:
	v._rest = 0.0
	var c: Vector2i = Vector2i(v.cx + 4, v.peak + 1)
	Blast.detonate(c, Balance.DYNAMITE_RADIUS, false)
	await wait(0.3)
	ok("динамит в кратере будит вулкан", v.by_blast and v.phase == Volcano.Phase.WARN and note_has("разбужен"))
	var holes: int = 0
	for s: Vector2i in v.shell_cells():
		if not DB.tile_solid(World.get_tile_v(s)):
			holes += 1
	ok("стенку кратера затянуло камнем", holes == 0, "дыр %d" % holes)
	var began: bool = await wait_until(func() -> bool: return v.phase == Volcano.Phase.ERUPT, 12.0)
	await wait(0.3)
	ok("через восемь секунд — извержение, озеро снова полное", began and _pool_lava(v) == v.pool_cells().size(),
			"клеток %d" % _pool_lava(v))
	v.age = Balance.VOLCANO_ERUPT + Balance.VOLCANO_COOL - 0.1
	await wait(0.4)
	Blast.detonate(c, Balance.DYNAMITE_RADIUS, false)
	await wait(0.3)
	ok("сразу второй раз не будится: гора не отдохнула", v.key == 0 and note_has("не отдохнул"))


func _plug(v: Volcano) -> void:
	for c in v.pool_cells():
		World.set_tile(c.x, c.y, IDs.T.STONE)
	Game.day_number = 6
	Game.time_of_day = Game.play_phase(Balance.VOLCANO_AT - Balance.VOLCANO_WARN + 1.0)
	await wait(0.4)
	ok("кратер забит камнем — вулкан спит", v.plugged() and v.key == 0)
	Game.time_of_day = 0.3
	v._rest = 0.0
	Blast.detonate(Vector2i(v.cx, v.peak + 1), Balance.DYNAMITE_RADIUS, false)
	await wait(0.2)
	v.age = -0.1
	await wait(0.4)
	ok("взрыв будит и забитый вулкан", v.phase == Volcano.Phase.ERUPT and _pool_lava(v) == v.pool_cells().size(),
			"клеток %d" % _pool_lava(v))
	v.reset()
	# Мастерская: по часам вулкан не извергается, динамит будит, добыча не падает.
	Game.creative = true
	v._rest = 0.0
	Blast.detonate(Vector2i(v.cx, v.peak + 1), Balance.DYNAMITE_RADIUS, false)
	await wait(0.2)
	var warned: bool = v.by_blast and v.phase == Volcano.Phase.WARN
	v.age = -0.1
	var ended: bool = await wait_until(func() -> bool: return v.phase == Volcano.Phase.COOL, 40.0)
	ok("в мастерской динамит тоже будит вулкан, добыча не падает", warned and ended and v.loot_dropped == 0
			and v.landed == Balance.VOLCANO_ROCKS, "камней %d, добычи %d" % [v.landed, v.loot_dropped])
	Game.creative = false
	v.reset()


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _save() -> void:
	Game.volcano_seen = [11, 22]
	var d: Dictionary = Game.save_state()
	Game.volcano_seen = []
	Game.load_state(d)
	ok("сохранение помнит, кто поднимался", Game.volcano_seen == [11, 22], str(Game.volcano_seen))


## Мир из файла прежней версии: клетки и земля — без горы. Вулкан не появляется и не зовёт.
func _old_world() -> void:
	var v: Volcano = World.volcano
	var d: Dictionary = World.save_state()
	var tiles: PackedByteArray = (d["tiles"] as PackedByteArray).duplicate()
	var surf: PackedInt32Array = (d["surface"] as PackedInt32Array).duplicate()
	for i in v.old_surface.size():
		var x: int = v.old_from + i
		for y in range(0, v.old_surface[i]):
			tiles[y * World.W + x] = IDs.T.AIR
		surf[x] = v.old_surface[i]
	d["tiles"] = tiles
	d["surface"] = surf
	World.load_state(d)
	Game.volcano_seen = []
	v.visited = false
	Game.day_number = 8
	Game.time_of_day = Game.play_phase(Balance.VOLCANO_AT - Balance.VOLCANO_WARN + 1.0)
	await wait(0.5)
	ok("в мире из прежнего файла вулкана нет: ни горы, ни извержения, ни карточки, ни таблички", not v.alive
			and v.key == 0 and not v.visible and Volcano.card().is_empty() and v.sign_node != null and not v.sign_node.visible)
