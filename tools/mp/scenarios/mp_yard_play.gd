extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_yard_play: занятия двора у Большого дерева по сети (ADR-012, этап Д3а, docs/home-yard.md).
##
## Мир клиент строит сам по сиду, как хост: батут, лужа с рыбкой и яблоня у него там же, лужа —
## последняя запись озёр, яблоня — последняя в списке растений, рыбка в луже плавает и у него
## (живность у каждого своя). Запас рыбы лужи считает хост: E клиента у рыбки (InvOp.FISH) —
## рыбка в кошельке клиента, в луже у хоста на одну меньше, строка «В луже осталось» — у
## клиента. Яблоню трясёт тоже хост: E клиента у яблони — плоды на ней убыли и у клиента
## (Msg.FLORA), яблоки падают и приходят в рюкзак героя клиента.

const WAIT: float = 10.0
const BARS: Array[String] = ["plan", "fish", "apple_plan", "shaken", "done"]


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Клетка мира по столбцу от лагеря и высоте над настилом.
func _at(x: int, h: int) -> Vector2i:
	return HomeYard.at(World.beacon_cell, x, h)


## Отпечаток списка растений: вид и клетка каждого по порядку.
func _plants_print() -> int:
	var rows: PackedStringArray = PackedStringArray()
	for p in World.plants:
		var c: Vector2i = World.world_to_cell(p.global_position)
		rows.append("%s:%d:%d" % [String(p.kind), c.x, c.y])
	return hash(";".join(rows))


## Точка «стоит в клетке c на полу под ней» (центр героя).
func _stand(c: Vector2i) -> Vector2:
	return Vector2(float(c.x * World.TILE) + 8.0, float((c.y + 1) * World.TILE) - Player.SIZE.y * 0.5)


## Клетки батута и лужи стоят: резина и вода там, где их ставит генератор.
func _toys_stand() -> bool:
	var toys: Dictionary = HomeYard.toy_cells(World.beacon_cell)
	for c in toys:
		if World.get_tile_v(c) != int(toys[c]):
			return false
	return true


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var seed0: int = World.world_seed
	World.yard_skip = false
	make_biome(Biomes.MEADOW, seed0)
	Net.session["biome"] = World.biome
	Game.time_of_day = 0.3
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var li: int = World.lakes.size() - 1
	var apple: Plant = World.yard_apple
	if p0 == null or not Fishery.is_puddle(li) or apple == null or not World.yard_stands():
		ok("прокси клиента, двор, лужа и яблоня есть", false)
		await _skip(BARS)
		await _home(seed0)
		return
	p0.invuln = 1.0e9
	Game.fish_in_scenario = true
	ok("хост: лужа двора полная — рыбы 3 из 3", Fishery.count(Fishery.wild(li)) == HomeYard.POND_FISH)
	var pond: Vector2 = _stand(_at(HomeYard.POND_X.x, 0))
	ok("клиент в луже", await teleport_proxy(p0, pond, 6.0), str(p0.global_position.distance_to(pond)))
	share_put("plan", {"pond": li, "lakes": World.lakes.size(), "apple": apple.index, "n": World.plants.size(),
			"print": _plants_print()})
	await barrier("plan")
	await barrier("fish", -1, 40.0)
	ok("хост: клиент поймал рыбку в луже — запас у хоста: рыбы 2 из 3",
			Fishery.count(Fishery.wild(li)) == HomeYard.POND_FISH - 1, str(Fishery.wild(li)))
	# Яблоня: клиент — у ствола.
	for s in p0.inv.slots:
		s.take(s.count)
	var stand: Vector2 = surface_stand(World.world_to_cell(apple.global_position).x + 1)
	ok("клиент у яблони двора", await teleport_proxy(p0, stand, 6.0), str(p0.global_position.distance_to(stand)))
	await barrier("apple_plan")
	await barrier("shaken", -1, 40.0)
	var max_n: int = int(Plant.info("apple")["max"])
	var picked: bool = await wait_until(func() -> bool: return p0.inv.count_of(IDs.I.APPLE) >= 2, WAIT)
	ok("хост: E клиента потрясло яблоню — плодов на две меньше, яблоки у героя клиента",
			Game.flora_at(apple.index) == max_n - 2 and picked,
			"плодов %d, яблок у клиента %d" % [Game.flora_at(apple.index), p0.inv.count_of(IDs.I.APPLE)])
	Game.fish_in_scenario = false
	await barrier("done", -1, 40.0)
	share_clear(["plan"])
	await wait_exit([0], 20.0)
	await _home(seed0)


## Вернуть хосту обычный мир: следующий сценарий в этом процессе ждёт его.
func _home(seed0: int) -> void:
	Game.fish_in_scenario = false
	Net.session["biome"] = Biomes.MEADOW
	Game.time_of_day = 0.3
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func _press_e() -> void:
	hold(KEY_E)
	await wait(0.2)
	release(KEY_E)
	await wait(0.2)


func _select_empty() -> void:
	for k in range(player.inv.hotbar_size - 1, -1, -1):
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			return


func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	ok("c%d: мир хоста получен — луг с двором" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0)
			and World.biome == Biomes.MEADOW and World.yard_stands(), World.biome)
	await barrier("in")
	await barrier("plan")
	var plan = share_get("plan")
	if not (plan is Dictionary) or not (plan as Dictionary).has("pond"):
		ok("c%d: план получен" % i, false)
		await _skip(BARS.slice(1))
		finish()
		return
	var li: int = int(plan["pond"])
	ok("c%d: батут и лужа у клиента там же; лужа — последняя запись озёр, яблоня — последняя в списке растений" % i,
			_toys_stand() and World.lakes.size() == int(plan["lakes"]) and Fishery.is_puddle(li)
			and World.plants.size() == int(plan["n"]) and _plants_print() == int(plan["print"])
			and World.yard_apple != null and World.yard_apple.index == int(plan["apple"]),
			"озёр %d / %d, растений %d / %d" % [World.lakes.size(), int(plan["lakes"]), World.plants.size(), int(plan["n"])])
	# Рыбка лужи: живность своя у клиента, запас — у хоста.
	var wl: WaterLife = World.water_life
	var fi: int = -1
	if wl != null and is_instance_valid(wl):
		for k in wl.critters.size():
			if int(wl.critters[k]["lake"]) == li and float(wl.critters[k]["gone"]) <= 0.0:
				fi = k
	var pond: Vector2 = _stand(_at(HomeYard.POND_X.x, 0))
	var there: bool = await wait_until(func() -> bool: return player.global_position.distance_to(pond) < 24.0, WAIT)
	ok("c%d: в луже у клиента плавает рыбка, герой — в луже" % i, fi >= 0 and there)
	Game.fish_in_scenario = true
	var f1: int = Profile.read_fish()
	UI.hud.clear_notes()
	var said: String = wl.catch(fi, player) if fi >= 0 else "нет рыбки"
	var got: bool = await wait_until(func() -> bool: return Profile.read_fish() == f1 + 1, WAIT)
	ok("c%d: рыбка из лужи — ответ хоста: рыбка в кошельке, «В луже осталось: рыбы 2 из 3»" % i, said == "" and got
			and fi >= 0 and float(wl.critters[fi]["gone"]) > 0.0 and note_has("В луже осталось")
			and note_has("рыбы 2 из 3"), "«%s», рыбок %d → %d" % [said, f1, Profile.read_fish()])
	Game.fish_in_scenario = false
	await barrier("fish")
	# Яблоня двора: E клиента — трясёт хост.
	await barrier("apple_plan")
	var apple: Plant = World.yard_apple
	var near_tree: bool = apple != null and await wait_until(func() -> bool:
		return player.global_position.distance_to(apple.global_position) < 40.0, WAIT)
	_select_empty()
	if apple != null:
		aim(apple.reach_point())
	var aimed: bool = await wait_until(func() -> bool:
		return String(player.interact_target().get("kind", "")) == Player.ET_PLANT, 4.0)
	var apples0: int = player.inv.count_of(IDs.I.APPLE)
	await _press_e()
	var max_n: int = int(Plant.info("apple")["max"])
	var shook: bool = await wait_until(func() -> bool:
		return apple != null and Game.flora_at(apple.index) == max_n - 2 and player.inv.count_of(IDs.I.APPLE) >= apples0 + 2, WAIT)
	ok("c%d: E у яблони двора — плодов на две меньше и у клиента, яблоки в рюкзаке" % i, near_tree and aimed and shook,
			"у яблони %s, цель %s, плодов %d, яблок %d" % [near_tree, aimed, Game.flora_at(apple.index) if apple != null else -1,
			player.inv.count_of(IDs.I.APPLE)])
	await barrier("shaken")
	clear_input()
	await barrier("done")
	finish()
