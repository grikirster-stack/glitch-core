extends "res://tools/now_reference.gd"
## Когда «Сейчас» зовёт к памятнику. Один и тот же двор с чужим памятником,
## затем ещё со своим радужным и своим на каждой ступени отливки.
## python3 -B tools/engine_check.py statue_goal

var _deeds: Array = []
var _expected: Array = []


func _run() -> void:
	_prepare_card()
	_rng.seed = SEEDS[0]
	seed(SEEDS[0])
	var statue: GDScript = load("res://scripts/machines/cat_statue.gd")
	var files := _courtyard(statue.max_level())
	var cases: Array = []
	for i in files.size():
		if not _open(files[i]):
			return
		_hud.player = _hero
		_hud.reset_calls()
		_hud._pharos_seen = 0
		_buy.fish = FISH
		_leave()
		_deeds = []
		_expected = []
		if i == 0:
			_first_statue(statue.price_of(1))
		else:
			_cast_statue(statue.price_of(i), i <= statue.max_level())
		cases.append({"file": files[i], "skills": Skills.pack(_hero.skills), "boxes": [], "burners": [],
				"deeds": _deeds, "expected": _expected, "lived": var_to_bytes(_save.gather())})
	_game.remove_child(_voyage)
	_finish("res://engine/target/statue_goal.bin", {"worlds": cases})


func _courtyard(last: int) -> Array:
	_world.biome = "meadow"
	_world.generate(SEEDS[0])
	_fishery.ensure()
	_game.time_of_day = 0.25
	_game.day_number = 1
	_game.game_time = 1000.0
	_game.signal_sent = true
	_voyage.reset_world()
	_voyage.biome = _world.biome
	_voyage.home_seed = SEEDS[0]
	_voyage.flights = 3
	_voyage.visited = PackedStringArray(_biomes.ORDER)
	_hero.global_position = _world.cell_to_world(_ground(_world.beacon_cell.x))
	_hero.inv.seen_items[IDs.I.COPPER_INGOT] = true
	var box: Node = _world.machines[_world.camp_chest_cell]
	for i in box.slots.size():
		box.slots[i] = ItemStack.new()
	var c := Vector2i(_world.beacon_cell.x + 6, 10)
	_place("Statue", c)
	_world.machines[c].owner_uid = 77
	_world.machines[c].level = 1
	var files := [_save.encode(_save.gather())]
	c.x += 2
	_place("Statue", c)
	_world.machines[c].owner_uid = 0
	_world.machines[c].level = last
	c.x += 2
	_place("Statue", c)
	_world.machines[c].owner_uid = 0
	for level in last + 1:
		_world.machines[c].level = level
		files.append(_save.encode(_save.gather()))
	return files


func _first_statue(price: int) -> void:
	var ground := _ground(_world.beacon_cell.x)
	_ask_both(["purse", price * 2 - 1], false)
	_ask_both(["later", 60.0], false)
	_ask_both(["purse", price * 2], false)
	_ask_both(["later", 59.875], false)
	_ask_both(["clock", 0.9], false)
	_ask_both(["later", 0.125], false)
	_ask_both(["move", _world.cell_to_world(ground + Vector2i(0, 8))], false)
	_ask_both(["clock", 0.25], false)
	_ask_both(["move", _world.cell_to_world(ground + Vector2i(0, 7))], true)
	_ask_both(["later", 55.0], true)
	_ask_both(["give", [[IDs.I.STONE, 8]]], true)
	_ask_both(["later", 55.0], true)
	_ask_both(["give", [[IDs.I.COPPER_ORE, 6]]], true)
	_ask_both(["give", [[IDs.I.COPPER_INGOT, 2]]], true)
	_ask_both(["craft", IDs.I.STATUE], true)
	_ask_both(["later", 60.0], false)
	_ask_both(["later", 60.0], false)
	# Не чаще раза в день и не больше трёх раз за игру.
	for day in range(2, 5):
		_ask_both(["day", day], false)
		_ask_both(["later", 60.0], day <= 3)
		_ask_both(["later", 60.0], false)


func _cast_statue(price: int, unfinished: bool) -> void:
	_ask_both(["purse", price * 2 - 1], false)
	_ask_both(["later", 60.0], false)
	_ask_both(["purse", price * 2], false)
	_ask_both(["later", 60.0], unfinished)
	_ask_both(["purse", price], unfinished)
	_ask_both(["purse", price - 1], false)


## Между вопросами под мышку и под палец не проходит ни кадра.
func _ask_both(deed: Array, called: bool) -> void:
	match deed[0]:
		"purse":
			_buy.fish = deed[1]
			deed.append(_voyage.bought_day)
		"later":
			_game.game_time += deed[1]
			_hud._bag_t -= deed[1]
		"clock":
			_game.time_of_day = deed[1]
		"day":
			_game.day_number = deed[1]
		"move":
			_hero.global_position = deed[1]
		"give":
			for pair in deed[1]:
				_hero.inv.add(pair[0], pair[1])
		"craft":
			var recipe: Dictionary = root.get_node("DB").find_recipe_for(deed[1])
			for id: int in recipe["in"]:
				_hero.inv.remove_id(id, recipe["in"][id])
			_hero.inv.add(deed[1], 1)
	for touch: bool in [false, true]:
		_deeds.append([["rest"] if touch else deed, 0, touch, _ask(touch)])
		_expected.append(called)
