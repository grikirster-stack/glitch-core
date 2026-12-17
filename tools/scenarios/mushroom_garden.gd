extends ScenarioBase
## Грибной сад (#1300; хотелка детей из docs/cats.md: «Грибной лес — вырастить грибной сад»).
##  * в Грибном лесу Мятка-садовница первым заданием просит споры на грибной сад и говорит, где их
##    взять; в других краях — как раньше (цветы);
##  * принёс споры — у её дома прорастают ростки гигантских грибов (растения мира, растут), не под
##    домами; список плодов мира — по числу растений;
##  * на следующем круге заданий сад прирастает, пока есть место.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	Game.fish_in_scenario = false
	await wait(0.2)
	ok("на лугу садовница просит цветы, как раньше", int(Village.quest(Village.GARDENER, 0)["item"]) == IDs.I.FLOWER
			and Village.garden_of(Village.GARDENER, 0) == "")
	make_biome(Biomes.MUSHROOM, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	_ask()
	_garden()
	_next_lap()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	clear_input()
	finish()


func _ask() -> void:
	var q: Dictionary = Village.quest(Village.GARDENER, 0)
	var said: String = Tr.shown(String(Village.talk(Village.fresh_state(), Village.GARDENER, null)["say"]))
	ok("в Грибном лесу садовница просит споры на грибной сад и говорит, где их взять",
			int(q["item"]) == IDs.I.SPORE and int(q["need"]) == 6 and said.contains("грибной сад")
			and said.contains("гигантский гриб") and Village.garden_of(Village.GARDENER, 0) == "mushroom", said)


## Растения у дома садовницы: гигантские грибы в ±(дом + Game.GARDEN_REACH) столбцах.
func _garden_plants() -> Array:
	var house: VillageHouse = World.house_of(Village.GARDENER)
	var out: Array = []
	if house == null:
		return out
	var left: int = World.world_to_cell(house.floor_left).x
	var right: int = World.world_to_cell(house.floor_left + Vector2(house.wall_w() - 1.0, 0.0)).x
	for p in World.plants:
		if not is_instance_valid(p) or (p as Plant).kind != "mushroom" or not (p as Plant).alive:
			continue
		var c: Vector2i = World.world_to_cell((p as Plant).global_position)
		if c.x >= left - Game.GARDEN_REACH and c.x <= right + Game.GARDEN_REACH:
			out.append(p)
	return out


func _talk_with_spores(n: int) -> String:
	player.inv.add(IDs.I.SPORE, n)
	return Tr.shown(Game.village_talk(player, Village.GARDENER))


func _garden() -> void:
	var house: VillageHouse = World.house_of(Village.GARDENER)
	ok("у садовницы в Грибном лесу есть дом", house != null)
	if house == null:
		return
	var before: Array = _garden_plants()
	var plants0: int = World.plants.size()
	var lvl0: int = int(Game.village[Village.GARDENER][0])
	var said: String = _talk_with_spores(6)
	var after: Array = _garden_plants()
	var fresh: Array = []
	for p in after:
		if not before.has(p):
			fresh.append(p)
	var young: bool = not fresh.is_empty()
	for p in fresh:
		young = young and float((p as Plant).born) >= 0.0 and not (p as Plant).grown()
	var clear: bool = true
	for p in fresh:
		clear = clear and not Game._under_house(World.world_to_cell((p as Plant).global_position).x)
	ok("принёс споры — у дома садовницы прорастают ростки гигантских грибов, не под домами",
			int(Game.village[Village.GARDENER][0]) == lvl0 + 1 and fresh.size() >= 2 and young and clear
			and said.contains("грибной сад"), "ростков %d: %s" % [fresh.size(), said])
	ok("ростки — растения мира: список плодов по числу растений", World.plants.size() == plants0 + fresh.size()
			and Game.flora.size() == World.plants.size(), "растений %d, плодов %d" % [World.plants.size(), Game.flora.size()])


func _next_lap() -> void:
	# Остальные задания круга садовницы — сразу, чтобы снова дойти до своего задания края.
	var qs: int = (Village.npc(Village.GARDENER)["quests"] as Array).size()
	Game.village[Village.GARDENER] = [qs, 0]
	var q: Dictionary = Village.quest(Village.GARDENER, qs)
	var before: int = _garden_plants().size()
	player.inv.add(IDs.I.SPORE, int(q["need"]))
	Game.village_talk(player, Village.GARDENER)
	var after: int = _garden_plants().size()
	ok("на новом круге заданий сад прирастает", int(q["item"]) == IDs.I.SPORE and after > before,
			"ростков было %d, стало %d" % [before, after])
