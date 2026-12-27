extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_join_flight: друг входит в игру, пока котолёт летит (docs/rocket.md, «Сервер и биомы»; ADR-002, «Вход»).
## Полёт с отсчётом — шестнадцать секунд, а вход с телефона — до десяти: такое бывает в каждой компании.
##  * друг принят, строит прежний край по сиду — а котолёт уже меняет мир: друг оказывается в «Снегу», у котолёта, и
##    мир у него тот же, что у хозяина: клетки, семёрка, блок, поставленный после посадки;
##  * второй раз — вход в самом конце полёта, после смены мира: сразу «Снег», чужого полёта он не видит.

const WAIT: float = 20.0


func _init() -> void:
	auto_launch = false
	early_client = true


## Клетки у котолёта — одним числом: мир у обоих один.
static func _ground(at: Vector2i) -> int:
	var out: Array = []
	for x in range(at.x - 30, at.x + 31):
		for y in range(at.y - 12, at.y + 13):
			out.append(World.get_tile(x, y))
	return hash(out)


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var v: Voyage = Game.voyage
	var home: int = World.world_seed
	player.invuln = 1.0e9
	launch([0])
	ok("друг принят, мира у него ещё нет", await wait_players(2, 60.0))
	v._start_flight()
	v.flight = Voyage.SWAP_AT - 0.2   # смена мира — пока друг строит прежний край
	ok("котолёт сел в «Снегу»", await wait_until(func() -> bool: return v.biome == Biomes.SNOW and v.flight < 0.0, 40.0))
	await _meet("first")
	await barrier("bye", -1, 60.0)
	ok("друг вышел", await wait_until(func() -> bool: return Net.peers.size() == 1, 20.0))

	# Второй вход — после смены мира, до посадки.
	v.target = Biomes.MEADOW
	relaunch(0)
	ok("друг снова принят", await wait_players(2, 60.0))
	v._start_flight()
	ok("дома", await wait_until(func() -> bool: return v.biome == Biomes.MEADOW and v.flight < 0.0, 40.0) and World.world_seed == home)
	await _meet("second")
	await barrier("bye", -1, 60.0)
	await wait_until(func() -> bool: return Net.peers.size() == 1, 20.0)
	v.reset()
	Tech.reset()
	for b in Biomes.ORDER:
		Save.remove(v.park_slot(b))
	Save.remove(v.main_slot())
	share_clear(["first", "second"])
	Game.time_of_day = 0.3
	finish()


func _meet(key: String) -> void:
	ok("%s: друг получил снимок края" % key, await wait_until(func() -> bool: return Game.net_world.synced.size() == 1, 60.0))
	var v: Voyage = Game.voyage
	var cell: Vector2i = v.rocket_cell + Vector2i(4, -1)
	World.set_tile(cell.x, cell.y, IDs.T.STONE)
	await wait(0.5)
	share_put(key, {"biome": World.biome, "seed": World.world_seed, "rocket": v.rocket_cell, "cell": cell,
			"ground": _ground(v.rocket_cell), "crew": String(Lore.impostor["full"])})
	await barrier(key, -1, 90.0)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var key: String = "second" if is_rejoin() else "first"
	await barrier(key, -1, 120.0)
	var v: Voyage = Game.voyage
	var there: Dictionary = share_get(key)
	ok("c%d, %s: в игре, край тот же, что у хозяина" % [i, key], await wait_until(func() -> bool:
		return Net.is_client() and Game.net_world.is_joined and World.biome == there["biome"] and v.biome == there["biome"] \
				and World.world_seed == int(there["seed"]) and not v._await_snapshot and v.flight < 0.0, WAIT),
			"%s, сид %d, снимка ждёт %s, полёт %.1f | у хозяина %s" % [World.biome, World.world_seed, v._await_snapshot, v.flight, there])
	ok("c%d, %s: мир у котолёта тот же" % [i, key], v.rocket_cell == there["rocket"] and _ground(v.rocket_cell) == int(there["ground"])
			and World.get_tile_v(there["cell"]) == IDs.T.STONE, "%s, %d" % [v.rocket_cell, _ground(v.rocket_cell)])
	ok("c%d, %s: семёрка та же" % [i, key], String(Lore.impostor["full"]) == there["crew"], String(Lore.impostor["full"]))
	ok("c%d, %s: котик на земле и может ходить" % [i, key], player.visible and player.house == null and not Game.net_world.entering(),
			"видно %s" % player.visible)
	await barrier("bye")
	finish()
