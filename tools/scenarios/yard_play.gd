extends ScenarioBase
## Двор у Большого дерева, этап Д3а (docs/home-yard.md, docs/adr/0012-home-yard.md): занятия
## первой минуты — без рецептов, лапами. Всё слева от ядра, на площадке лагеря.
##  * первая минута: из точки старта под лианой котик идёт влево, как ребёнок (упёрся — прыгнул),
##    ловит рыбку в луже (E), трясёт яблоню (E) и прыгает на батуте выше домика; меньше минуты
##    игры, ни одного рецепта: в рюкзаке прибавились только яблоки, в кошельке — рыбка;
##  * батут — два слоя резины слева от лагеря, вровень с травой, небо над ним открыто, падать на
##    него не больно; яблоня — на траве площадки, яблоки спелые, она последняя в списке растений;
##    лужа — на настиле между панелью и терминалом, в ней одна рыбка, лужа держит трёх рыб;
##  * лужа — не ферма: две рыбки ловятся сразу, третья — нет, пока рыба не подрастёт, и рыбки в
##    луже тогда не видно; рыба подросла — рыбка снова плавает и ловится;
##  * лагерь прежний: вещи лагеря и вентиляция на месте, всё новое — слева от ядра;
##  * запас лужи пишется в сохранение и читается обратно;
##  * файл, записанный до двора: батута и лужи нет, рыбки в настиле не видно, яблоня не встаёт;
##  * глава кампании и другой край — без занятий двора.

var _seed0: int = 0


func run() -> void:
	_seed0 = World.world_seed
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	World.yard_skip = false
	_make(_seed0)
	await wait(0.4)
	_layout()
	await _first_minute()
	await _puddle_limit()
	_saved()
	await _old_file()
	_other_worlds()
	World.yard_skip = false
	_make(_seed0)
	clear_input()
	finish()


# ---------------------------------------------------------------- ПОМОЩНИКИ

## Клетка мира по столбцу от лагеря и высоте над настилом (0 — ряд, где стоит герой).
func _at(x: int, h: int) -> Vector2i:
	return HomeYard.at(World.beacon_cell, x, h)


## Столбец героя от середины лагеря.
func _col() -> int:
	return World.world_to_cell(player.global_position).x - World.beacon_cell.x


## Высота ступней над настилом лагеря, клеток (0 — стоит на настиле).
func _height() -> float:
	return float(World.beacon_cell.y + 1) - player.foot_point().y / float(World.TILE)


func _make(s: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(s)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	player.hp = player.max_hp()
	for n in scene.get_children():
		if n is ItemEntity:
			n.queue_free()


## Номер лужи двора в World.lakes (−1 — её нет): она — последняя запись.
func _pond() -> int:
	var i: int = World.lakes.size() - 1
	return i if Fishery.is_puddle(i) else -1


## Живность лужи: номера в WaterLife.critters.
func _pond_life() -> Array:
	var out: Array = []
	var wl: WaterLife = World.water_life
	if wl == null or not is_instance_valid(wl) or _pond() < 0:
		return out
	for i in wl.critters.size():
		if int(wl.critters[i]["lake"]) == _pond():
			out.append(i)
	return out


## Рыбку в луже видно.
func _fish_shown() -> bool:
	for i in _pond_life():
		if float(World.water_life.critters[i]["gone"]) <= 0.0:
			return true
	return false


## Что в рюкзаке: предмет → сколько.
func _bag() -> Dictionary:
	var out: Dictionary = {}
	for s in player.inv.slots:
		if not s.is_empty():
			out[s.id] = int(out.get(s.id, 0)) + s.count
	return out


## Идёт к столбцу x (от середины лагеря), как ребёнок: упёрся в панель, фонарь или терминал —
## прыгает. true — дошёл и стоит.
func _walk_to(x: int, timeout: float = 12.0) -> bool:
	var dir: int = -1 if _col() > x else 1
	var key: int = KEY_A if dir < 0 else KEY_D
	var t0: float = now()
	hold(key)
	while now() - t0 < timeout:
		var c: int = _col()
		if (dir < 0 and c <= x) or (dir > 0 and c >= x):
			break
		var ahead: Vector2 = player.global_position + Vector2(float(dir) * (Player.SIZE.x * 0.5 + 3.0), Player.SIZE.y * 0.25)
		if (player.on_ground or player.in_water()) and World.is_solid_at(ahead):
			hold(KEY_SPACE)
			await wait(0.15)
			release(KEY_SPACE)
		await wait(0.05)
	release(key)
	await wait_until(func() -> bool: return (player.on_ground or player.in_water()) and absf(player.vel.x) < 5.0, 2.0)
	var at: int = _col()
	return (dir < 0 and at <= x) or (dir > 0 and at >= x)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


# ---------------------------------------------------------------- ЧТО ГДЕ

func _layout() -> void:
	var camp: Vector2i = World.beacon_cell
	# Батут: два слоя резины вместо травы и земли, под ними земля; над ним открытое небо.
	var rubber: bool = true
	var sky: bool = true
	for x in range(HomeYard.TRAMPOLINE_X.x, HomeYard.TRAMPOLINE_X.y + 1):
		for k in HomeYard.TRAMPOLINE_LAYERS:
			rubber = rubber and World.get_tile_v(_at(x, -1 - k)) == IDs.T.RUBBER
		rubber = rubber and World.is_solid_cell(_at(x, -1 - HomeYard.TRAMPOLINE_LAYERS)) \
				and World.surface[camp.x + x] == camp.y + 1
		for h in range(0, 24):
			sky = sky and not World.is_solid_cell(_at(x, h))
	ok("батут: два слоя резины слева от лагеря, вровень с травой; над ним открытое небо", rubber and sky,
			"резина %s, небо %s" % [rubber, sky])
	# Лужа: на настиле между панелью и терминалом, они держат воду; запись озёр мира — последняя.
	var water: bool = true
	for x in range(HomeYard.POND_X.x, HomeYard.POND_X.y + 1):
		water = water and World.get_tile_v(_at(x, 0)) == IDs.T.WATER and World.fluid_level(_at(x, 0)) == World.FLUID_MAX \
				and World.get_tile_v(_at(x, -1)) == IDs.T.STEEL and World.get_tile_v(_at(x, 1)) == IDs.T.AIR
	var li: int = _pond()
	ok("лужа на настиле лагеря: панель и терминал держат воду, дно — плита; лужа — последняя запись озёр мира",
			water and li >= 0 and World.lakes[li] == HomeYard.pond_lake(camp)
			and World.get_tile_v(_at(HomeYard.POND_X.x - 1, 0)) == IDs.T.PANEL
			and World.get_tile_v(_at(HomeYard.POND_X.y + 1, 0)) == IDs.T.TERMINAL,
			str(World.lakes.back() if not World.lakes.is_empty() else []))
	var body: Dictionary = Fishery.wild(li)
	ok("лужа держит трёх рыб; новый мир начинается с полной лужей", Fishery.lake_cap(li) == HomeYard.POND_FISH
			and Fishery.count(body) == HomeYard.POND_FISH and int(body.get("cap", 0)) == HomeYard.POND_FISH, str(body))
	var life: Array = _pond_life()
	var swims: bool = life.size() == HomeYard.POND_CRITTERS
	for i in life:
		var c: Dictionary = World.water_life.critters[i]
		swims = swims and String(c["kind"]) == "fish" and float(c["gone"]) <= 0.0 \
				and World.get_tile_v(World.world_to_cell(c["pos"])) == IDs.T.WATER
	ok("в луже плавает одна рыбка, рачков нет", swims, "живности %d" % life.size())
	# Котик в ближней клетке лужи, рыбка удрала к дальней стенке: всё равно в досягаемости E —
	# лужа маленькая (раньше 21 px при досягаемости 20, сид 5150: «рыбка рядом» не было).
	if swims and life.size() > 0:
		var fish: Dictionary = World.water_life.critters[int(life[0])]
		var kept: Vector2 = fish["pos"]
		var wall: float = World.cell_to_world(_at(HomeYard.POND_X.x, 0)).x - float(World.TILE) * 0.5 + 5.0
		fish["pos"] = Vector2(wall, kept.y)
		var floor_top: float = World.cell_to_world(_at(HomeYard.POND_X.y, -1)).y - float(World.TILE) * 0.5
		# Котик вплотную к терминалу, что держит воду справа: так он стоит, когда спрыгнул в лужу.
		var near_edge: float = World.cell_to_world(_at(HomeYard.POND_X.y, 0)).x + float(World.TILE) * 0.5 - Player.SIZE.x * 0.5
		var hero_at: Vector2 = Vector2(near_edge, floor_top - Player.SIZE.y * 0.5)
		var d: float = (fish["pos"] as Vector2).distance_to(hero_at)
		var got: int = World.water_life.near(hero_at)
		fish["pos"] = kept
		ok("лужа маленькая: из ближней клетки рыбка у дальней стенки — в досягаемости E", got == int(life[0])
				and d > WaterLife.CATCH_REACH, "до рыбки %.1f px, досягаемость в озере %.0f" % [d, WaterLife.CATCH_REACH])
	# Яблоня: на траве площадки, яблоки спелые; последняя в списке растений.
	var apple: Plant = World.yard_apple
	var placed: bool = apple != null and is_instance_valid(apple) and apple.kind == "apple" and apple.alive \
			and apple.grown() and World.plants.back() == apple and apple.late \
			and World.world_to_cell(apple.global_position) == _at(HomeYard.APPLE_X, -1) \
			and World.get_tile_v(_at(HomeYard.APPLE_X, -1)) == IDs.T.GRASS
	var fruit: int = int(Game.flora[apple.index]) if placed and int(apple.index) < Game.flora.size() else -1
	ok("яблоня — на траве площадки слева от лагеря, последняя в списке растений; яблоки спелые", placed
			and fruit == int(Plant.info("apple")["max"]), "плодов %d" % fruit)
	# Лагерь прежний: вещи на месте, вентиляция у лагеря на месте; всё новое — слева от ядра.
	var camp_ok: bool = World.machines.get(_at(-10, 0)) is Chest and World.vents.has(_at(-13, 0)) \
			and World.get_tile_v(_at(0, 0)) == IDs.T.AIR
	for x in [-6, 6]:
		camp_ok = camp_ok and World.get_tile_v(_at(int(x), 0)) == IDs.T.TERMINAL
	for x in [-11, -3, 3, 11]:
		camp_ok = camp_ok and World.get_tile_v(_at(int(x), 0)) == IDs.T.LIGHT_CRYSTAL
	for x in [-9, -5, -2, 2, 5, 9]:
		camp_ok = camp_ok and World.get_tile_v(_at(int(x), 0)) == IDs.T.PANEL
	var left: bool = HomeYard.APPLE_X < 0
	for c in HomeYard.toy_cells(camp):
		left = left and c.x < camp.x
	ok("лагерь прежний: вещи и вентиляция на месте; батут, яблоня и лужа — слева от ядра", camp_ok and left)


# ---------------------------------------------------------------- ПЕРВАЯ МИНУТА

func _first_minute() -> void:
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	player.inv.selected = maxi(0, empty_slot())
	await wait(0.4)
	ok("новая игра начинается под лианой — справа от лужи, яблони и батута", _col() == HomeYard.SHAFT_X,
			"столбец %d" % _col())
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	var bag0: Dictionary = _bag()
	var t0: float = now()
	# 1. Лужа: влево от лианы — через панель и терминал, как ребёнок.
	var wet: bool = await _walk_to(HomeYard.POND_X.y)
	var near: bool = await wait_until(func() -> bool:
		return World.water_life.near(player.global_position) >= 0, 3.0)
	await _press_e()
	var caught: bool = await wait_until(func() -> bool: return Profile.read_fish() == fish0 + 1, 2.0)
	ok("лужа: дошёл от лианы, E у рыбки — поймал: +1 рыбка, «В луже осталось: рыбы 2 из 3»", wet and near and caught
			and note_has("В луже осталось") and Fishery.count(Fishery.wild(_pond())) == HomeYard.POND_FISH - 1,
			"дошёл %s (столбец %d), рыбка рядом %s, рыбок %d → %d" % [wet, _col(), near, fish0, Profile.read_fish()])
	ok("пойманной рыбки в луже больше не видно", not _fish_shown())
	# 2. Яблоня: дальше влево, E — потрясти; яблоки падают под крону — подобрать.
	var apples0: int = player.inv.count_of(IDs.I.APPLE)
	var at_tree: bool = await _walk_to(HomeYard.APPLE_X)
	var aimed: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_PLANT, 2.0)
	await _press_e()
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.APPLE) >= apples0 + 2, 4.0)
	ok("яблоня: E — потряс, два спелых яблока упали и в рюкзаке", at_tree and aimed and got,
			"дошёл %s (столбец %d), цель %s, яблок %d → %d" % [at_tree, _col(), aimed, apples0,
			player.inv.count_of(IDs.I.APPLE)])
	# 3. Батут: встал на резину и прыгает, держа прыжок, — раскачивается выше домика.
	var on_rubber: bool = await _walk_to(-16)
	player.invuln = 0.0
	player.hp = player.max_hp()
	player.bounce_chain = 0
	var top: Dictionary = {"h": 0.0, "hurt": false}
	var watch: Callable = func() -> bool:
		top["h"] = maxf(float(top["h"]), _height())
		top["hurt"] = bool(top["hurt"]) or player.hp < player.max_hp()
		return false
	hold(KEY_SPACE)
	await wait_until(watch, 4.5)
	var bounces: int = player.bounce_chain
	release(KEY_SPACE)
	await wait_until(func() -> bool:
		watch.call()
		return player.on_ground and absf(player.vel.y) < 1.0 and _height() < 0.5, 8.0)
	var spent: float = now() - t0
	ok("батут: прыгаешь, держа прыжок, — подбрасывает выше домика; падать не больно", on_rubber and bounces >= 2
			and float(top["h"]) > 10.0 and not bool(top["hurt"]),
			"на резине %s (столбец %d), отскоков %d, высота %.1f, ушибся %s" % [on_rubber, _col(), bounces,
			float(top["h"]), bool(top["hurt"])])
	player.invuln = 1.0e9
	var bag1: Dictionary = _bag()
	var other: Array = []
	for id in bag1.keys() + bag0.keys():
		if int(id) != IDs.I.APPLE and int(bag1.get(id, 0)) != int(bag0.get(id, 0)) and not other.has(id):
			other.append(DB.item_name(int(id)))
	ok("три занятия — меньше чем за минуту игры и без рецептов: прибавились только яблоки и рыбка",
			spent < 60.0 and other.is_empty() and int(bag1.get(IDs.I.APPLE, 0)) >= int(bag0.get(IDs.I.APPLE, 0)) + 2
			and Profile.read_fish() == fish0 + 1, "%.0f с, ещё изменилось: %s" % [spent, str(other)])
	Game.fish_in_scenario = false


# ---------------------------------------------------------------- ЛУЖА — НЕ ФЕРМА

func _puddle_limit() -> void:
	var li: int = _pond()
	var wl: WaterLife = World.water_life
	var life: Array = _pond_life()
	if li < 0 or life.is_empty():
		ok("лужа и рыбка в ней есть", false)
		return
	var fi: int = int(life[0])
	# Пойманная рыбка возвращается не сразу (WaterLife.RESPAWN): торопим часы — запаса хватает.
	wl.critters[fi]["gone"] = 0.05
	var back: bool = await wait_until(func() -> bool: return _fish_shown(), 2.0)
	stand_at_cell(_at(HomeYard.POND_X.x, 0))
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	wl.critters[fi]["pos"] = player.global_position
	var line: String = wl.catch(fi, player)
	ok("в луже две рыбы — рыбка снова плавает; поймал вторую: «В луже осталось: рыбы 1 из 3»", back
			and Profile.read_fish() == fish0 + 1 and line.contains("рыбы 1 из %d" % HomeYard.POND_FISH)
			and Fishery.count(Fishery.wild(li)) == 1, "«%s»" % line)
	# Последнюю не поймать: ей надо подрасти. И рыбки в луже не видно — ловить нечего.
	wl.critters[fi]["gone"] = 0.05
	await wait(0.6)
	var hand: Dictionary = Fishery.catch_by_hand(player)
	ok("третью не поймать: последней рыбке надо подрасти — и в луже её не видно", not bool(hand["ok"])
			and String(hand["text"]) == Fishery.PUDDLE_WAIT and not _fish_shown() and Profile.read_fish() == fish0 + 1,
			"%s, видно %s" % [str(hand), _fish_shown()])
	# Смена прошла — рыба подросла: рыбка снова плавает и ловится.
	Fishery.tick(Balance.DAY_LENGTH)
	var grown: bool = Fishery.bites(Fishery.wild(li))
	var shown: bool = await wait_until(func() -> bool: return _fish_shown(), WaterLife.PUDDLE_LOOK + 1.5)
	ok("через смену рыба подросла — рыбка снова плавает в луже", grown and shown,
			"рыбы %.2f, видно %s" % [float(Fishery.wild(li)["fish"]), shown])
	Game.fish_in_scenario = false


# ---------------------------------------------------------------- СОХРАНЕНИЕ

func _saved() -> void:
	var li: int = _pond()
	var body: Dictionary = Fishery.wild(li)
	var fish: float = float(body.get("fish", -1.0))
	var saved: Dictionary = Game.save_state()
	var back: Array = Fishery.clean(saved.get("waters", []))
	var found: bool = false
	for e in back:
		if int(e["wild"]) == li and is_equal_approx(float(e["fish"]), fish) and int(e["cap"]) == HomeYard.POND_FISH:
			found = true
	ok("запас лужи пишется в сохранение и читается обратно", found and String(saved.get("waters_key", "")) != "",
			"рыбы %.2f, записей %d" % [fish, back.size()])


# ---------------------------------------------------------------- ФАЙЛ ДО ДВОРА

## Файл, записанный до двора: клетки берутся из файла — батута и лужи там нет; рыбка в настиле
## не появляется, яблоня не встаёт.
func _old_file() -> void:
	World.yard_skip = true
	_make(_seed0)
	var bare: Dictionary = World.save_state()
	var specs: Array = World.plant_specs()
	World.yard_skip = false
	_make(_seed0)
	World.load_state(bare)
	World.apply_plant_specs(specs)
	await wait(0.5)
	var floor_ok: bool = true
	for c in HomeYard.toy_cells(World.beacon_cell):
		floor_ok = floor_ok and World.get_tile_v(c) != IDs.T.RUBBER and World.get_tile_v(c) != IDs.T.WATER
	var apple: Plant = World.yard_apple
	ok("файл до двора: дерева, батута и лужи нет, яблоня двора не встаёт", not World.yard_stands() and floor_ok
			and apple != null and is_instance_valid(apple) and not apple.alive)
	ok("файл до двора: рыбки лужи в настиле не видно", not _fish_shown()
			and World.water_life.near(World.cell_to_world(_at(HomeYard.POND_X.x, 0)), 40.0) < 0)


# ---------------------------------------------------------------- ДРУГИЕ МИРЫ

func _other_worlds() -> void:
	World.yard_skip = true
	_make(_seed0)
	ok("глава кампании: батута, лужи и яблони двора нет", _no_toys())
	World.yard_skip = false
	make_biome(Biomes.SNOW, _seed0)
	ok("снежный край: батута, лужи и яблони двора нет", _no_toys())
	make_biome(Biomes.MEADOW, _seed0)
	ok("снова луг: занятия двора на месте", not _no_toys() and _pond() >= 0 and World.yard_apple != null)


func _no_toys() -> bool:
	if World.yard_apple != null or _pond() >= 0:
		return false
	for c in HomeYard.toy_cells(World.beacon_cell):
		if World.get_tile_v(c) == IDs.T.RUBBER:
			return false
	return true
