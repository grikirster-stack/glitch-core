extends ScenarioBase
## Ниндзя клана Крыш на уступах и крышах Города (docs/adr/0026-city-ledges.md, § 9).
##  * уступы домов знает только клан Крыш Города котиков; кланы остальных краёв — нет;
##  * луг: герой на крыше дома в два этажа — отряд клана Тени всё равно приходит (раньше ему
##    было негде встать), стоит на земле, на дом не лезет и бросает звёздочки снизу;
##  * Город: герой на крыше дома в три этажа — отряд приходит, каждый ниндзя встаёт на опору;
##  * ниндзя с улицы лезет за героем — с уступа на уступ, до его высоты;
##  * на уступе ниндзя замахивается и бросает звёздочку;
##  * дымовой шаг от героя, стоящего на карнизе, — на тот же карниз в стороне, а не на улицу;
##  * герой спрыгнул на улицу — ниндзя спускается следом, уступ за уступом.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.fish_in_scenario = false
	_seed0 = World.world_seed
	await wait(0.3)
	_clans()
	await _meadow()
	_cleanup()
	make_biome(Biomes.CITY, Biomes.world_seed(31337, Biomes.CITY))
	Game.time_of_day = Balance.NIGHT_START + 0.02
	await wait(0.3)
	var house: VillageHouse = _pick_house()
	ok("в городе есть дом в три этажа — на его крыше и встречаем ниндзя", house != null)
	if house != null:
		await _squad(house)
		_cleanup()
		await wait(0.1)
		await _climb(house)
		await _smoke(house)
		await _down(house)
	_cleanup()
	clear_input()
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	player.invuln = 0.0
	finish()


func _cleanup() -> void:
	for g in ["cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()


# ------------------------------------------------------------------ КЛАНЫ

func _clans() -> void:
	var others: Array = []
	for b in [Biomes.MEADOW, Biomes.SNOW, Biomes.MUSHROOM, Biomes.MOUNTAINS, Biomes.HELL]:
		if bool(BiomeStyle.ninja(String(b)).get("roofs", false)):
			others.append(b)
	var here: NinjaCat = NinjaCat.create(Vector2.ZERO, 7)
	ok("уступы домов знает только клан Крыш Города котиков; ниндзя луга — нет", others.is_empty()
			and bool(BiomeStyle.ninja(Biomes.CITY).get("roofs", false)) and String(BiomeStyle.ninja(Biomes.CITY)["clan"]) == "Крыш"
			and not here.ledge_walker, "ещё знают: %s" % str(others))
	here.free()
	ok("прыжок ниндзя выше этажа дома: с карниза на карниз он допрыгивает",
			Balance.NINJA_JUMP * Balance.NINJA_JUMP / (2.0 * CatMob.GRAVITY) > 48.0 + 6.0)


# ------------------------------------------------------------------ ЛУГ: КЛАН ТЕНИ

func _meadow() -> void:
	var house: VillageHouse = World.house_of(Village.ELDER)
	ok("у Бабушки Мурлыки дом в два этажа", house != null and house.has_upper())
	if house == null:
		return
	Game.time_of_day = Balance.NIGHT_START + 0.02
	var mid: float = house.floor_left.x + float(house.main_c0 + house.main_c1) * 0.5 * VillageHouse.C
	var top: float = World.ledge_below(-INF, mid, _half())
	_put_on(top, mid)
	await wait(0.4)
	ok("герой на крыше дома в два этажа: до земли больше восьми клеток", player.on_ledge
			and house.floor_left.y - _feet() > 8.0 * float(World.TILE), "%.0f px" % (house.floor_left.y - _feet()))
	UI.hud.clear_notes()
	var squad: Array = Game.spawn_ninja_squad(321)
	ok("отряд клана Тени приходит и к герою на крыше", squad.size() >= Balance.NINJA_SQUAD and note_has("клана Тени"),
			"пришло %d" % squad.size())
	if squad.is_empty():
		return
	var star: bool = await wait_until(func() -> bool: return not get_tree().get_nodes_in_group("shuriken").is_empty(), 12.0)
	var grounded: int = 0
	var climbed: int = 0
	for n in squad:
		if not is_instance_valid(n):
			continue
		var ninja: NinjaCat = n
		if ninja.on_ledge or ninja.ledge_lands > 0:
			climbed += 1
		# На земле — под лапами нет уступа дома: ниндзя стоит на клетках мира.
		if World.ledge_near(ninja.global_position.y + ninja.size.y * 0.5, ninja.global_position.x, ninja.size.x * 0.5, 4.0) == INF:
			grounded += 1
	ok("ниндзя луга стоят на земле и на дом не лезут, а звёздочки бросают снизу", star and climbed == 0 and grounded == squad.size()
			and player.on_ledge, "звёздочка %s, на земле %d из %d, на уступах %d" % [str(star), grounded, squad.size(), climbed])


# ------------------------------------------------------------------ ГОРОД: ОТРЯД

func _squad(house: VillageHouse) -> void:
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	_put_on(roof, _window_x(house))
	await wait(0.4)
	ok("герой на верху стены дома в три этажа", player.on_ledge and absf(_feet() - roof) < 0.5)
	UI.hud.clear_notes()
	var squad: Array = Game.spawn_ninja_squad(321)
	ok("отряд клана Крыш приходит к герою на крыше", squad.size() >= Balance.NINJA_SQUAD and note_has("клана Крыш"),
			"пришло %d" % squad.size())
	var walkers: int = 0
	for n in squad:
		if (n as NinjaCat).ledge_walker:
			walkers += 1
	var stood: bool = await wait_until(func() -> bool:
		for n in squad:
			if is_instance_valid(n) and not bool(n.on_ground):
				return false
		return true, 4.0)
	ok("ниндзя клана Крыш знают уступы, и каждый встал на опору — на уступ или на улицу", walkers == squad.size() and stood)


# ------------------------------------------------------------------ ГОРОД: ЛЕЗЕТ ЗА ГЕРОЕМ

func _climb(house: VillageHouse) -> void:
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	var x: float = _window_x(house)
	_put_on(roof, x)
	await wait(0.3)
	var street: float = house.floor_left.y
	var side: float = 1.0 if x < house.floor_left.x + house.wall_w() * 0.5 else -1.0
	var ninja: NinjaCat = NinjaCat.create(Vector2(x + side * 60.0, street - 11.5), 11)
	World.add_world_node(ninja)
	ninja.global_position = Vector2(x + side * 60.0, street - 11.5)
	ninja.set("_smoke_cd", 1000.0)   # лезть, а не уходить дымовым шагом
	ninja.set("_throw_t", 1000.0)
	ok("ниндзя — на улице под домом, герой — в трёх этажах над ним", absf(ninja.global_position.y + 11.5 - street) < 1.0
			and street - roof > 150.0, "улица %.0f, герой %.0f" % [street, roof])
	var seen: Dictionary = {}
	var t0: float = now()
	var reached: bool = false
	while now() - t0 < 25.0 and not reached:
		await wait(0.05)
		if ninja.on_ledge and ninja.on_ground:
			seen[snappedf(ninja.global_position.y + ninja.size.y * 0.5, 1.0)] = true
			reached = absf(ninja.global_position.y - player.global_position.y) <= NinjaCat.ROOF_NEAR + 1.0
	ok("ниндзя клана Крыш лезет за героем с уступа на уступ — до его высоты", reached and seen.size() >= 3
			and ninja.ledge_lands >= 3, "за %.1f с, уступов по пути %d: %s" % [now() - t0, seen.size(), str(seen.keys())])
	# На уступе он замахивается и бросает звёздочку.
	ninja.set("_throw_t", 0.0)
	var windup: bool = await wait_until(func() -> bool: return int(ninja.state) == NinjaCat.St.WINDUP and ninja.on_ledge, 10.0)
	var star: bool = await wait_until(func() -> bool: return not get_tree().get_nodes_in_group("shuriken").is_empty(), 3.0)
	ok("на уступе ниндзя замахивается и бросает звёздочку", windup and star)
	ninja.queue_free()
	for s in get_tree().get_nodes_in_group("shuriken"):
		s.queue_free()
	await wait(0.1)


# ------------------------------------------------------------------ ГОРОД: ДЫМОВОЙ ШАГ

func _smoke(house: VillageHouse) -> void:
	# Первый карниз у домов квартала на одной высоте: на нём герой и ниндзя.
	var cornice: float = house.floor_left.y - float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C - VillageHouse.LEDGE_RISE
	var x: float = _long_cornice(cornice)
	ok("в городе есть карниз длиной в целый квартал", x < INF)
	if x == INF:
		return
	_put_on(cornice, x)
	await wait(0.3)
	# Ниндзя — на том же карнизе вплотную к герою, и дымовой шаг разрешён с первого же хода:
	# ждать, пока он «встанет», нельзя — от героя ближе NINJA_KEEP_MIN он сразу уходит пешком
	# (150 px/с), и через треть секунды герой уже дальше 48 px, с которых шаг срабатывает.
	# Так проверка и флакала: успеет ли ниндзя отойти, решали кадры (#1029).
	var ninja: NinjaCat = NinjaCat.create(Vector2(x + 20.0, cornice - 11.5), 13)
	World.add_world_node(ninja)
	var before: Vector2 = Vector2(x + 20.0, cornice - ninja.size.y * 0.5 - 0.01)
	ninja.global_position = before
	ninja.set("_ledge_from", -INF)
	ninja.set("_throw_t", 1000.0)
	ninja.set("_smoke_cd", 0.0)
	# Шаг сделан — пошёл отсчёт до следующего: обычная ходьба его не трогает.
	var stepped: bool = await wait_until(func() -> bool: return float(ninja.get("_smoke_cd")) > 1.0, 1.0)
	await wait(0.1)
	var away: float = absf(ninja.global_position.x - player.global_position.x)
	ok("дымовой шаг от героя на карнизе — на тот же карниз в стороне, а не на улицу", stepped and ninja.on_ledge
			and absf(ninja.global_position.y + ninja.size.y * 0.5 - cornice) < 0.5 and away >= Balance.NINJA_KEEP_MIN
			and away <= Balance.NINJA_KEEP_MAX + 12.0 and player.on_ledge,
			"был %s, стал %s, карниз %.0f, от героя %.0f px, шаг %s" % [str(before), str(ninja.global_position), cornice,
			away, str(stepped)])
	ninja.queue_free()
	await wait(0.1)


# ------------------------------------------------------------------ ГОРОД: СПУСКАЕТСЯ СЛЕДОМ

func _down(house: VillageHouse) -> void:
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	var street: float = house.floor_left.y
	var x: float = _window_x(house)
	var ninja: NinjaCat = NinjaCat.create(Vector2(x, roof - 11.5), 17)
	World.add_world_node(ninja)
	ninja.global_position = Vector2(x, roof - 11.1)
	ninja.set("_ledge_from", -INF)
	ninja.set("_throw_t", 1000.0)
	ninja.set("_smoke_cd", 1000.0)
	# Герой — на улице, в стороне: не под самым ниндзя и не дальше броска.
	var side: float = 1.0 if x < house.floor_left.x + house.wall_w() * 0.5 else -1.0
	player.global_position = Vector2(x + side * 120.0, street - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	player.on_ledge = false
	player.on_slope = false
	await wait(0.2)
	var drops0: int = ninja.ledge_drops
	var down: bool = await wait_until(func() -> bool:
		return ninja.on_ground and absf(ninja.global_position.y - player.global_position.y) <= NinjaCat.ROOF_NEAR + 1.0, 12.0)
	ok("герой на улице — ниндзя спускается следом, уступ за уступом", down and ninja.ledge_drops - drops0 >= 2
			and not player.on_ledge, "спрыгнул %d раз, ниндзя %.0f, герой %.0f" % [ninja.ledge_drops - drops0,
			ninja.global_position.y, player.global_position.y])
	ninja.queue_free()
	await wait(0.1)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _feet() -> float:
	return player.global_position.y + Player.SIZE.y * 0.5


func _half() -> float:
	return Player.SIZE.x * 0.5


## Дома города без пекарни.
func _town() -> Array:
	var out: Array = []
	for h in World.village_houses:
		if (h as VillageHouse).owner_index() == VillageHouse.TOWN:
			out.append(h)
	return out


## Дом для встречи: не ратуша, ровно в три этажа, с витриной; ближний к площади.
func _pick_house() -> VillageHouse:
	var best: VillageHouse = null
	var best_d: float = INF
	for h in _town():
		var house: VillageHouse = h
		if house.landmark != "" or house.floors() != 3 or _window_x(house) < 0.0:
			continue
		var d: float = absf(house.floor_left.x - float(World.W / 2 * World.TILE))
		if d < best_d:
			best_d = d
			best = house
	return best


## Мировой x середины витрины первого этажа подальше от двери (−1 — витрин нет).
func _window_x(house: VillageHouse) -> float:
	var best: float = -1.0
	var best_d: float = -1.0
	var door: float = house.floor_left.x + house.door_x() + VillageHouse.DOOR_W * 0.5
	for w in house.windows:
		var at: Vector2 = w[0]
		if String(w[1]) != "sq" or at.y <= -float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C:
			continue
		var x: float = house.floor_left.x + at.x + float(w[2]) * 0.5
		if absf(x - door) > best_d:
			best_d = absf(x - door)
			best = x
	return best


## Верх стены каждой части дома по порядку снизу вверх.
func _levels(house: VillageHouse) -> Array:
	var out: Array = []
	for p in house.parts:
		if not bool(p.get("tower", false)):
			out.append(house.floor_left.y - float(int(p["r1"])) * VillageHouse.C - VillageHouse.LEDGE_RISE)
	out.sort()
	out.reverse()
	return out


## Точка x на карнизе высоты y, от которой карниз тянется вправо дальше дымового шага: ниндзя
## справа от героя шагнёт от него вправо — и под ним будет карниз. INF — такого места нет.
func _long_cornice(y: float) -> float:
	var reach: float = Balance.NINJA_KEEP_MAX + 24.0
	for h in _town():
		var house: VillageHouse = h
		if absf(house.floor_left.y - float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C - VillageHouse.LEDGE_RISE - y) > 0.5:
			continue
		var x: float = house.floor_left.x + 12.0
		var whole: bool = true
		var d: float = -8.0
		while d <= reach:
			if absf(World.ledge_near(y, x + d, _half(), 1.0) - y) > 0.5:
				whole = false
				break
			d += 8.0
		if whole:
			return x
	return INF


## Поставить героя на уступ высоты y в точке x: чуть выше него, стоящим.
func _put_on(y: float, x: float) -> void:
	clear_input()
	player.global_position = Vector2(x, y - Player.SIZE.y * 0.5 - 0.1)
	player.vel = Vector2.ZERO
	player.on_ground = true
	player.on_ledge = false
	player.on_slope = false
	player.set("_ledge_from", -INF)
