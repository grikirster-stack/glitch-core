extends ScenarioBase
## Санки по снежным крышам (#1010, docs/ski.md, «Снежные крыши»): скат крыши со снегом — та же
## горка, что и снежная клетка.
##  * у сруба героя снег на крыше в Снегу и в Горах, летом на Лугу — нет; в Снегу скаты крыши
##    сруба под снегом, ровные уступы (подоконники, верх стены, труба) — нет; стеклянный купол
##    без снега;
##  * санки в руке на снежном скате: котик сидит на санках, сам разгоняется вниз по крутизне
##    ската, не отрываясь от него, у свеса быстрее бега, слетает с разгона — в полёте на санках —
##    и садится без ушиба; в первый раз ему сказано, что S здесь — тормоз;
##  * S на снежном скате — тормоз, а не «спрыгнуть с уступа»: котик остаётся на крыше;
##  * без санок на том же скате котик стоит; летом на Лугу с санками — тоже стоит, пешком;
##  * сел с высоты на снежный скат по ходу — мягко, против хода — больно;
##  * марионетка товарища на снежном скате тоже сидит на санках и наклонена по скату.

const HOME: int = 31337

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.3)
	var expect: Dictionary = {Biomes.MEADOW: false, Biomes.SNOW: true, Biomes.MOUNTAINS: true}
	var seen: Dictionary = {}
	for b in [Biomes.MOUNTAINS, Biomes.SNOW]:
		make_biome(String(b), Biomes.world_seed(HOME, String(b)))
		await wait(0.1)
		var h: VillageHouse = World.house_of(-1)
		seen[b] = h != null and h.cabin() and h.snowy_roof()
	Game.time_of_day = 0.3
	await wait(0.3)
	var home: VillageHouse = World.house_of(-1)
	ok("в Снегу стоит дом героя — сруб", home != null and home.cabin())
	if home != null and not _roof(home).is_empty():
		_marks(home)
		await _slide(home)
		await _brake(home)
		await _no_sled(home)
		await _land(home, true)
		await _land(home, false)
		_puppet(home)
	make_biome(Biomes.MEADOW, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	var summer: VillageHouse = World.house_of(-1)
	seen[Biomes.MEADOW] = summer != null and summer.cabin() and summer.snowy_roof()
	ok("снег на крыше сруба героя — в Снегу и в Горах, летом на Лугу нет", seen == expect, str(seen))
	if summer != null and not _roof(summer).is_empty():
		await _summer(summer)
	clear_input()
	player.inv.slots[0] = ItemStack.new()
	player.invuln = 1.0e9
	finish()


# ------------------------------------------------------------------ ГДЕ СНЕГ

func _marks(home: VillageHouse) -> void:
	var lines: Array = home.ledges()
	var slopes: int = 0
	var bad: Array = []
	for i in lines.size():
		var sloped: bool = World.ledge_sloped(lines[i])
		if sloped and home.ledge_snowy(i):
			slopes += 1
		elif sloped or home.ledge_snowy(i):
			bad.append(i)
	ok("в Снегу скаты крыши сруба героя под снегом, ровные уступы — нет", slopes >= 1 and bad.is_empty(),
			"снежных скатов %d из %d уступов, не так: %s" % [slopes, lines.size(), str(bad)])
	var domes: int = 0
	var glass_snow: int = 0
	for h in World.village_houses:
		var house: VillageHouse = h
		var all: Array = house.ledges()
		for i in all.size():
			if (all[i] as PackedVector2Array).size() > 3:
				domes += 1
				if house.ledge_snowy(i):
					glass_snow += 1
	ok("в Снегу стеклянный купол — без снега", domes >= 1 and glass_snow == 0,
			"куполов %d, со снегом %d" % [domes, glass_snow])


# ------------------------------------------------------------------ С КРЫШИ НА САНКАХ

func _slide(home: VillageHouse) -> void:
	var line: PackedVector2Array = _roof(home)
	var ridge: Vector2 = line[1]
	var eave: Vector2 = line[2]
	var k: float = (eave.y - ridge.y) / (eave.x - ridge.x)
	_hold(IDs.I.SLED)
	UI.hud.clear_notes()
	player.set("_roof_ski_told", false)
	var x0: float = ridge.x + 6.0
	_put_on(VillageHouse.line_y(line, x0), x0)
	await wait_until(func() -> bool: return player.on_slope, 1.0)
	var hp0: float = player.hp
	player.invuln = 0.0
	var frames: int = 0
	var air: int = 0
	var off: float = 0.0
	var pose: int = 0
	var leave_v: float = 0.0
	var leave_x: float = 0.0
	while frames < 600:
		await get_tree().physics_frame
		frames += 1
		if not player.on_slope:
			leave_v = absf(player.vel.x)
			leave_x = player.global_position.x
			break
		if not player.on_ground:
			air += 1
		off = maxf(off, absf(_feet() - VillageHouse.line_y(line, player.global_position.x)))
		if player.ski_pose() and player.skiing:
			pose += 1
	var pull: float = float(Balance.SKI_GEAR[IDs.I.SLED]["slope"]) * Player.roof_pull_k(k)
	var want: float = minf(sqrt(2.0 * pull * maxf(0.0, leave_x - x0)), float(Balance.SKI_GEAR[IDs.I.SLED]["max"]))
	ok("санки на снежном скате: котик сидит на санках и сам едет вниз до свеса, не отрываясь",
			frames < 600 and air == 0 and off < 0.75 and pose >= frames - 2 and leave_x > eave.x - 1.0,
			"кадров %d, в воздухе %d, отрыв %.2f px, на санках %d, сошёл в %.1f при свесе %.1f" % [frames, air, off, pose,
			leave_x, eave.x])
	ok("скат разгоняет санки по своей крутизне: у свеса быстрее бега", leave_v > Player.SPEED
			and leave_v > want * 0.85 and leave_v < want * 1.12,
			"у свеса %.0f px/с, по расчёту %.0f, уклон %.2f, бег %.0f" % [leave_v, want, k, Player.SPEED])
	ok("в первый раз сказано: санки едут и по снежной крыше, S — тормоз", note_has("по снежной крыше"), _notes())
	await get_tree().physics_frame
	var flying: bool = bool(player.get("_ski_air")) and player.ski_pose() and not player.on_ground
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.2)
	ok("со свеса — полёт на санках с разгона, посадка без ушиба", flying and landed
			and player.global_position.x > eave.x + 24.0 and is_equal_approx(player.hp, hp0),
			"в полёте на санках %s, сел в %.1f при свесе %.1f, здоровье %.1f из %.1f" % [str(flying), player.global_position.x,
			eave.x, player.hp, hp0])
	player.invuln = 1.0e9


## S на снежном скате с санками в руке — тормоз: котик не спрыгивает с крыши.
func _brake(home: VillageHouse) -> void:
	var line: PackedVector2Array = _roof(home)
	var ridge: Vector2 = line[1]
	var eave: Vector2 = line[2]
	var k: float = (eave.y - ridge.y) / (eave.x - ridge.x)
	_hold(IDs.I.SLED)
	var x0: float = ridge.x + 6.0
	_put_on(VillageHouse.line_y(line, x0), x0)
	await wait_until(func() -> bool: return player.on_slope, 1.0)
	await wait(0.1)
	var drops0: int = player.ledge_drops
	var moving: float = absf(player.vel.x)
	hold(KEY_S)
	await wait(0.8)
	var stop_v: float = absf(player.vel.x)
	var stays: bool = player.on_slope and player.on_ledge and player.ledge_drops == drops0
	release(KEY_S)
	var pull: float = float(Balance.SKI_GEAR[IDs.I.SLED]["slope"]) * Player.roof_pull_k(k)
	ok("S на снежном скате — тормоз: котик на крыше и почти стоит", moving > 5.0 and stays
			and player.global_position.x < eave.x and (stop_v < 5.0 or pull >= Balance.SKI_BRAKE),
			"ехал %.0f px/с, с S %.0f, на скате %s, спрыгиваний %d" % [moving, stop_v, str(stays), player.ledge_drops - drops0])
	await wait_until(func() -> bool: return not player.on_slope, 3.0)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)


## Без санок на том же скате котик стоит: снег на крыше не скользкий для лап.
func _no_sled(home: VillageHouse) -> void:
	var line: PackedVector2Array = _roof(home)
	var ridge: Vector2 = line[1]
	var eave: Vector2 = line[2]
	_hold(0)
	var x0: float = (ridge.x + eave.x) * 0.5
	_put_on(VillageHouse.line_y(line, x0), x0)
	await wait_until(func() -> bool: return player.on_slope, 1.0)
	await wait(0.6)
	ok("без санок на снежном скате котик стоит и идёт пешком", player.on_slope and absf(player.global_position.x - x0) < 1.0
			and not player.skiing and not player.ski_pose(), "x %.1f против %.1f" % [player.global_position.x, x0])


## Сел с высоты на снежный скат с санками в руке: по ходу ската — мягко, против — больно.
func _land(home: VillageHouse, along: bool) -> void:
	var line: PackedVector2Array = _roof(home)
	var ridge: Vector2 = line[1]
	var eave: Vector2 = line[2]
	_hold(IDs.I.SLED)
	var drop: float = 9.0 * float(World.TILE)
	# Падение с высоты drop длится около √(2·drop/g) (быстрее MAX_FALL не падают — чуть дольше).
	var t: float = sqrt(2.0 * drop / Player.GRAVITY) * 1.08
	var plan: Vector2 = _drop_plan(home, line, along, t)
	ok("есть место над скатом, откуда падать мимо трубы", plan.is_finite(), "дом %s" % home.name)
	if not plan.is_finite():
		return
	var aim_x: float = plan.x
	var speed: float = plan.y
	clear_input()
	player.global_position = Vector2(aim_x - speed * t, VillageHouse.line_y(line, aim_x) - drop - Player.SIZE.y * 0.5)
	player.vel = Vector2(speed, 0.0)
	player.on_ground = false
	player.on_ledge = false
	player.on_slope = false
	player.set("_ski_air", true)
	player.set("_ledge_from", -INF)
	var hp0: float = player.hp
	var soft0: int = player.ski_soft_landings
	player.invuln = 0.0
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 4.0)
	var on_roof: bool = player.on_slope and player.ledge_house == home
	await wait(0.1)
	player.invuln = 1.0e9
	if along:
		ok("сел с высоты на снежный скат по ходу — мягко, как на горку", landed and on_roof
				and player.ski_soft_landings == soft0 + 1 and is_equal_approx(player.hp, hp0),
				"на скате %s, мягких посадок +%d, здоровье %.1f из %.1f, падение %.1f клеток" % [str(on_roof),
				player.ski_soft_landings - soft0, player.hp, hp0, player.last_fall_tiles])
	else:
		ok("сел с высоты на снежный скат против хода — больно", landed and on_roof
				and player.ski_soft_landings == soft0 and player.hp < hp0 - 0.5,
				"на скате %s, здоровье %.1f из %.1f, падение %.1f клеток" % [str(on_roof), player.hp, hp0, player.last_fall_tiles])
	player.hp = player.max_hp()
	_hold(0)
	await wait(0.1)


## Марионетка товарища уступов не считает: снежный скат под её лапами находится сам — она сидит
## на санках и наклонена по скату. Роль меняется на один кадр, без ожидания.
func _puppet(home: VillageHouse) -> void:
	var line: PackedVector2Array = _roof(home)
	var ridge: Vector2 = line[1]
	var eave: Vector2 = line[2]
	var x: float = (ridge.x + eave.x) * 0.5
	var keep: Vector2 = player.global_position
	var held: int = player.net_held
	player.net_role = Player.NetRole.PUPPET
	player.net_held = IDs.I.SLED
	player.global_position = Vector2(x, VillageHouse.line_y(line, x) - Player.SIZE.y * 0.5 - 1.5)
	player.on_ground = true
	player.on_slope = false
	player.set("_slope_snow", false)
	var dy: float = player.roof_snow_dy()
	var pose: bool = player.ski_pose()
	var angle: float = player.slope_angle()
	player.net_held = 0
	var bare: bool = player.ski_pose()
	player.net_role = Player.NetRole.LOCAL
	player.net_held = held
	player.global_position = keep
	ok("марионетка на снежном скате с санками сидит на них и наклонена по скату, без санок — нет",
			dy > 0.05 and pose and absf(angle - atan(dy)) < 0.001 and not bare,
			"уклон %.2f, на санках %s, наклон %.2f рад, без санок %s" % [dy, str(pose), angle, str(bare)])


# ------------------------------------------------------------------ ЛЕТО

func _summer(home: VillageHouse) -> void:
	var line: PackedVector2Array = _roof(home)
	var ridge: Vector2 = line[1]
	var eave: Vector2 = line[2]
	var snowy: int = 0
	for i in home.ledges().size():
		if home.ledge_snowy(i):
			snowy += 1
	_hold(IDs.I.SLED)
	var x0: float = (ridge.x + eave.x) * 0.5
	_put_on(VillageHouse.line_y(line, x0), x0)
	await wait_until(func() -> bool: return player.on_slope, 1.0)
	await wait(0.6)
	ok("летом на Лугу снега на крыше нет: с санками на скате котик стоит, пешком", snowy == 0 and player.on_slope
			and absf(player.global_position.x - x0) < 1.0 and not player.skiing and not player.ski_pose(),
			"снежных уступов %d, x %.1f против %.1f" % [snowy, player.global_position.x, x0])
	_hold(0)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Куда падать на скат line за t секунд: Vector2(x посадки, скорость по x). Скорость — 50 px/с
## по ходу ската (along) или против; путь в воздухе — над одним скатом, мимо трубы и конька.
## Vector2.INF — такого места нет.
func _drop_plan(home: VillageHouse, line: PackedVector2Array, along: bool, t: float) -> Vector2:
	var half: float = Player.SIZE.x * 0.5
	var pipe: Vector2 = Vector2(INF, -INF)
	if not home.chimney.is_empty():
		var cx: float = home.floor_left.x + float(home.chimney["x"])
		pipe = Vector2(cx - 3.0 - half, cx + float(home.chimney["w"]) + 3.0 + half)
	for side in [1, -1]:
		var lo: float = line[1].x + 6.0 if side > 0 else line[0].x + 6.0
		var hi: float = line[2].x - 6.0 if side > 0 else line[1].x - 6.0
		var speed: float = 50.0 * float(side) * (1.0 if along else -1.0)
		for f in [0.2, 0.35, 0.5, 0.65, 0.8]:
			var x: float = lerpf(lo, hi, float(f))
			var from: float = x - speed * t
			var a: float = minf(from, x) - half
			var b: float = maxf(from, x) + half
			if a < lo or b > hi or (b > pipe.x and a < pipe.y):
				continue
			return Vector2(x, speed)
	return Vector2.INF


func _feet() -> float:
	return player.global_position.y + Player.SIZE.y * 0.5


func _hold(id: int) -> void:
	player.inv.slots[0] = ItemStack.new(id, 1) if id != 0 else ItemStack.new()
	player.inv.selected = 0


## Скат главной крыши дома: самый высокий наклонный уступ в три точки (свес, конёк, свес).
func _roof(house: VillageHouse) -> PackedVector2Array:
	var best: PackedVector2Array = PackedVector2Array()
	for l in house.ledges():
		var line: PackedVector2Array = l
		if line.size() != 3 or not World.ledge_sloped(line):
			continue
		if best.is_empty() or VillageHouse.line_top(line) < VillageHouse.line_top(best):
			best = line
	return best


## Поставить героя на уступ высоты y в точке x: чуть выше него, стоящим.
func _put_on(y: float, x: float) -> void:
	clear_input()
	player.global_position = Vector2(x, y - Player.SIZE.y * 0.5 - 0.1)
	player.vel = Vector2.ZERO
	player.on_ground = true
	player.on_ledge = false
	player.on_slope = false
	player.set("_ski_air", false)
	player.set("_ledge_from", -INF)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
