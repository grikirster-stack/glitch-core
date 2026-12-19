extends "res://tools/scenarios/campaign_common.gd"
## Лестницы к станциям на высоте в «Первом рейсе» (аудит декабря 2026, § 10, «Падение с
## площадок»): ступени идут через клетку, и в зазор между площадкой и первой ступенью, между
## ступенью и следующей можно было провалиться до самой земли — до десяти клеток, −24
## здоровья (урон — с Balance.FALL_SAFE_TILES клеток). Теперь под каждым зазором — край
## следующей ступени: оступился — упал на две клетки, на ступень ниже.
##  * во всех пяти главах у каждой станции на высоте: из любого зазора лестницы — не глубже
##    двух клеток, ни одного падения с уроном;
##  * лестница по-прежнему проходима: над ступенью и зазором — воздух на прыжок;
##  * ногами: шагнул с края площадки в зазор — приземлился на ступень ниже, здоровье цело;
##    спустился по лестнице до земли без урона и поднялся по ней прыжками обратно;
##  * крыльцо под первой ступенью: подход со стороны площадки — подъём не выше двух клеток и
##    воздух над ним (#1489); в главе 5 котик из долины у маяка доходит к почте ногами.

const CHAPTERS: Array[String] = ["postcard", "post_radio", "post_cargo", "post_launch", "post_snow"]
## Ключи двора радио (глава 2): их лестница идёт от края двора, а не от станции.
const YARD: Array[String] = ["eaves", "workshop", "receive"]

var m


func run() -> void:
	await get_tree().process_frame
	var stairs: int = 0
	var gaps: int = 0
	var worst: int = 0
	var worst_at: String = ""
	var hurt: int = 0
	var headroom: bool = true
	var porches: int = 0
	var bad_porch: String = ""
	for id in CHAPTERS:
		_start(id)
		for s in m.book.spots:
			if int(s.height) <= 0 or not m.positions.has(s.key):
				continue
			var c: Vector2i = m.positions[s.key]
			if id == "postcard" and s.key in ["vine", "card", "scope"] and World.village_cell.x >= 0:
				continue
			var side: int = m._toward_start(c)
			var o: Vector2i = c
			if id == "post_radio" and s.key in YARD:
				o = Vector2i(c.x + (4 if side > 0 else -2), c.y)
			# Лестницы к маяку главы 5 растут, когда станция открылась (#1468): здесь — сразу.
			if m._late_stairs(s.key): m._stairs(c, side)
			var drops: Array = _gaps(o, side)
			if drops.is_empty():
				continue
			if o == c and World.get_tile(c.x + side * 2, c.y + 4) == IDs.T.LOG:
				porches += 1
				var why: String = _porch_gap(id, s.key, c, side)
				if why != "" and bad_porch == "":
					bad_porch = why
			stairs += 1
			for d in drops:
				gaps += 1
				var drop: int = int(d["drop"])
				if drop > worst:
					worst = drop
					worst_at = "%s/%s, ступень %d" % [id, s.key, int(d["k"])]
				if float(drop) > Balance.FALL_SAFE_TILES:
					hurt += 1
				headroom = headroom and bool(d["room"])
	print("  [лестницы] лестниц %d, зазоров %d, глубже всего %d клеток (%s), с уроном %d" % [stairs, gaps, worst, worst_at, hurt])
	ok("в пяти главах есть лестницы к станциям на высоте", stairs >= 3 and gaps >= stairs, "лестниц %d, зазоров %d" % [stairs, gaps])
	ok("из любого зазора лестницы — не глубже двух клеток, падений с уроном нет", worst <= 2 and hurt == 0,
			"глубже всего %d клеток (%s), с уроном %d" % [worst, worst_at, hurt])
	ok("над ступенями и зазорами — воздух на прыжок: лестница проходима", headroom)
	ok("крыльцо под первой ступенью: со стороны площадки на него поднимаются по две клетки, над головой воздух",
			porches >= 1 and bad_porch == "", "крылец %d, %s" % [porches, bad_porch])
	await _walk("postcard", "roof")
	await _back_from_valley()
	finish()


## Подход к крыльцу под первой ступенью со стороны площадки (#1489): с земли под площадкой —
## на ступень у крыльца и на крыльцо, каждый раз не выше двух клеток, над ступенью — три
## клетки воздуха. "" — подход есть или крыльца нет; иначе — что не так.
func _porch_gap(id: String, key: String, c: Vector2i, side: int) -> String:
	var row: int = c.y + 3
	var gap: int = c.x + side * 2
	if World.get_tile(gap, row + 1) != IDs.T.LOG:
		return ""
	var inner: int = c.x + side
	var floor_under: int = _solid_below(c.x, c.y + 1)
	var pillar: int = _solid_below(inner, c.y)
	var hop1: int = floor_under - pillar
	var hop2: int = pillar - row
	var room: bool = true
	for dy in range(1, 4):
		room = room and not World.is_solid_cell(Vector2i(inner, pillar - dy))
	if hop1 > 2 or hop2 > 2 or not room:
		return "%s/%s: с земли %d, на крыльцо %d, воздух %s" % [id, key, hop1, hop2, room]
	return ""


## Первая твёрдая клетка ниже ряда row в столбце x.
func _solid_below(x: int, row: int) -> int:
	var y: int = row + 1
	while y < World.H - 1 and not World.is_solid_cell(Vector2i(x, y)):
		y += 1
	return y


## Глава 5: из долины у маяка — на запад к почте ногами, как ребёнок: идёт, упёрся — прыжок
## (#1489: крыльцо лестницы у почты с потолком над подходом запирало котика в долине).
func _back_from_valley() -> void:
	_start("post_snow")
	var c: Vector2i = m.positions["stair"]
	var side: int = m._toward_start(c)
	m._stairs(c, side)
	var x: int = c.x - side * 3
	player.global_position = World.cell_to_world(Vector2i(x, _solid_below(x, c.y) - 1))
	player.vel = Vector2.ZERO
	player.hp = Player.MAX_HP
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	var toward: int = KEY_A if side < 0 else KEY_D
	var goal: int = c.x + side * 6
	hold(toward)
	var passed: bool = false
	var t0: float = now()
	while now() - t0 < 12.0:
		var at: Vector2i = World.world_to_cell(player.global_position)
		if (at.x - goal) * side >= 0:
			passed = true
			break
		if player.on_ground and player.touching_wall(side):
			hold(KEY_SPACE)
			await wait(0.3)
			release(KEY_SPACE)
		await wait(0.1)
	release_all()
	ok("глава 5: из долины у маяка котик ногами проходит через крыльцо лестницы к почте", passed,
			"клетка %s, цель — столбец %d" % [str(World.world_to_cell(player.global_position)), goal])


## Ногами по лестнице станции key главы id: шаг в зазор с края площадки, спуск до земли и
## подъём прыжками обратно — здоровье не тронуто.
func _walk(id: String, key: String) -> void:
	_start(id)
	if not m.positions.has(key):
		ok("у главы %s есть станция %s" % [id, key], false)
		return
	var c: Vector2i = m.positions[key]
	var side: int = m._toward_start(c)
	var gaps: Array = _gaps(c, side)
	if gaps.is_empty():
		ok("у станции %s лестница" % key, false)
		return
	var toward: int = KEY_D if side > 0 else KEY_A
	var back: int = KEY_A if side > 0 else KEY_D
	Game.time_of_day = 0.3
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	# На краю площадки со стороны лестницы — и шажок в зазор.
	player.global_position = World.cell_to_world(Vector2i(c.x + side, c.y)) + Vector2(float(side) * 3.0, 0.0)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	var y0: float = player.global_position.y
	hold(toward)
	await wait(0.12)
	release(toward)
	await wait(1.0)
	var fell: float = (player.global_position.y - y0) / float(World.TILE)
	ok("шагнул с края площадки в зазор — упал на ступень ниже, не до земли, здоровье цело",
			player.on_ground and fell <= 2.5 and player.hp >= Player.MAX_HP, "упал на %.1f клетки, здоровье %d" % [fell, int(player.hp)])
	# Вниз по лестнице до земли.
	hold(toward)
	var bottom_row: int = c.y + 1 + 2 * gaps.size()
	var down: bool = await wait_until(func() -> bool:
		return player.on_ground and World.world_to_cell(player.global_position).y >= bottom_row - 1, 8.0)
	release(toward)
	await wait(0.4)
	ok("спустился по лестнице до земли без урона", down and player.hp >= Player.MAX_HP,
			"клетка %s, низ лестницы — ряд %d, здоровье %d" % [str(World.world_to_cell(player.global_position)), bottom_row, int(player.hp)])
	# Наверх прыжками: к площадке, на каждой ступени — пробел (прыжок — по нажатию).
	hold(back)
	var up: bool = false
	var t0: float = now()
	while now() - t0 < 14.0:
		var at: Vector2i = World.world_to_cell(player.global_position)
		if player.on_ground and at.y <= c.y and absi(at.x - c.x) <= 2:
			up = true
			break
		if player.on_ground:
			hold(KEY_SPACE)
			await wait(0.3)
			release(KEY_SPACE)
		await wait(0.15)
	release_all()
	ok("поднялся по лестнице прыжками обратно на площадку", up, "клетка %s, площадка %s" % [
			str(World.world_to_cell(player.global_position)), str(c)])
	player.invuln = 1.0e9


func _start(id: String) -> void:
	m = start_chapter(id)
	if id == "post_snow":
		end_chapter()
		World.biome = Biomes.SNOW
		World.generate(Biomes.world_seed(Campaign.SEED, Biomes.SNOW))
		Game.voyage.reset()
		m = Campaign.start(scene, id)
		mission = m


## Зазоры лестницы от площадки o в сторону side: [{"k": номер ступени, "drop": на сколько клеток
## падает тот, кто шагнул в зазор с пола выше, "room": над зазором два ряда воздуха}].
## Пол выше — площадка (ряд o.y + 1) или прошлая ступень; ступень — бревно (FirstFlight.STEP_TILE).
func _gaps(o: Vector2i, side: int) -> Array:
	var out: Array = []
	var floor_row: int = o.y + 1
	for k in range(1, 30):
		var near: int = o.x + side * 3 * k
		var far: int = near + side
		var row: int = o.y + 1 + 2 * k
		if World.get_tile(near, row) != IDs.T.LOG or World.get_tile(far, row) != IDs.T.LOG:
			break
		var gap: int = near - side
		var y: int = floor_row
		while y < World.H - 1 and not World.is_solid_cell(Vector2i(gap, y)):
			y += 1
		var room: bool = not World.is_solid_cell(Vector2i(gap, floor_row - 1)) and not World.is_solid_cell(Vector2i(gap, floor_row - 2))
		out.append({"k": k, "drop": y - floor_row, "room": room})
		floor_row = row
	return out
