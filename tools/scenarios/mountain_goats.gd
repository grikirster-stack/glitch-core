extends ScenarioBase
## Горы: кристаллы на вершинах и козы-котики-альпинисты (#1297; хотелка детей из docs/cats.md:
## «Горы — высокие скалы, обрывы, козы-котики-альпинисты; добыть кристаллы на вершине»).
##  * на самых высоких вершинах Гор — друзы кристаллов глитча: в макушке скалы и шпилем над ней,
##    мимо лагеря и деревни; тот же сид — те же вершины; на лугу друз и коз нет;
##  * Уголёк-разведчик в Горах зовёт за кристаллами на вершины, в других краях — как раньше;
##  * козы-котики стоят на уступах у вершин (под ногами камень, над головой воздух), прыгают с
##    уступа на уступ и остаются на земле; подошёл котик — «Мее-у!» и скачут прочь.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	ok("на лугу друз на вершинах и коз нет", World.peak_cells.is_empty() and World.mountain_goats == null)
	make_biome(Biomes.MOUNTAINS, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	_peaks()
	var peaks0: Array = World.peak_cells.duplicate()
	var goats0: Array = _goat_spots()
	make_biome(Biomes.MOUNTAINS, _seed0)
	await wait(0.2)
	ok("тот же сид — те же вершины и козы на тех же уступах", World.peak_cells == peaks0 and _goat_spots() == goats0,
			"%s / %s" % [str(peaks0), str(World.peak_cells)])
	_scout()
	await _goats()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.3)
	ok("на лугу коз прошлого мира не осталось", get_tree().get_nodes_in_group("mountain_goats").filter(
			func(n) -> bool: return is_instance_valid(n) and not n.is_queued_for_deletion()).is_empty())
	clear_input()
	finish()


func _goat_spots() -> Array:
	var out: Array = []
	if World.mountain_goats != null:
		for g in World.mountain_goats.goats:
			out.append(g["pos"])
	return out


# ------------------------------------------------------------------ ВЕРШИНЫ

func _peaks() -> void:
	var peaks: Array = World.peak_cells
	var crystals: int = 0
	var spires: int = 0
	var on_top: bool = true
	for p in peaks:
		for dx in range(-1, 2):
			for dy in range(-2, 2):
				if World.get_tile(p.x + dx, p.y + dy) == IDs.T.CRYSTAL_ORE:
					crystals += 1
					if dy < 0:
						spires += 1
		# Вершина: не ниже соседей.
		for k in range(p.x - World.PEAK_SPAN, p.x + World.PEAK_SPAN + 1):
			on_top = on_top and World.surface[k] >= p.y
	ok("на вершинах Гор — друзы кристаллов: в макушке скалы и шпилем над ней", peaks.size() >= 3
			and crystals >= peaks.size() * 4 and spires >= peaks.size() and on_top,
			"вершин %d, кристаллов %d, шпилей %d" % [peaks.size(), crystals, spires])
	var away: bool = true
	var apart: bool = true
	for i in peaks.size():
		var p: Vector2i = peaks[i]
		away = away and absi(p.x - World.W / 2) >= 30 and (World.village_cell.x < 0
				or absi(p.x - World.village_cell.x) >= World.VILLAGE_HALF + 8)
		for j in range(i + 1, peaks.size()):
			apart = apart and absi(p.x - Vector2i(peaks[j]).x) >= World.PEAK_GAP
	ok("вершины с друзами — мимо лагеря и деревни, далеко друг от друга", away and apart)
	ok("кристаллы светятся — ночью вершины видно издалека", DB.tile_light(IDs.T.CRYSTAL_ORE) > 0.0)


func _scout() -> void:
	var said: String = Tr.shown(String(Village.talk(Village.fresh_state(), Village.SCOUT, null)["say"]))
	ok("Уголёк-разведчик в Горах зовёт за кристаллами на вершины", said.contains("вершин")
			and int(Village.quest(Village.SCOUT, 0)["item"]) == IDs.I.CRYSTAL, said)
	var keep: String = Village.biome
	Village.biome = Biomes.MEADOW
	var meadow: String = Tr.shown(String(Village.talk(Village.fresh_state(), Village.SCOUT, null)["say"]))
	Village.biome = keep
	ok("в других краях Уголёк говорит как раньше", not meadow.contains("вершин"), meadow)


# ------------------------------------------------------------------ КОЗЫ

## Коза стоит на земле: под ногами твёрдо, над головой две клетки воздуха.
func _standing(g: Dictionary) -> bool:
	var c: Vector2i = World.world_to_cell(Vector2(g["pos"]) + Vector2(0.0, 1.0))
	return World.is_solid_cell(c) and not World.is_solid_cell(c + Vector2i(0, -1)) \
			and not World.is_solid_cell(c + Vector2i(0, -2))


func _goats() -> void:
	var herd: MountainGoats = World.mountain_goats
	if herd == null:
		ok("в Горах живут козы-котики", false)
		return
	var near: bool = true
	var stand: bool = true
	for g in herd.goats:
		near = near and absi(World.world_to_cell(g["pos"]).x - int(g["home"])) <= MountainGoats.HOME
		stand = stand and _standing(g)
	ok("козы-котики живут у вершин с друзами и стоят на уступах", herd.goats.size() >= 3 and near and stand,
			"коз %d" % herd.goats.size())
	# Котик далеко — козы сами прыгают с уступа на уступ и остаются на земле.
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	var hops0: int = herd.hops
	await wait(9.0)
	var still: bool = true
	for g in herd.goats:
		if (g["hop"] as Dictionary).is_empty():
			still = still and _standing(g)
	ok("козы сами прыгают с уступа на уступ и не висят в воздухе", herd.hops > hops0 and still,
			"прыжков %d" % (herd.hops - hops0))
	# Котик подошёл — «Мее-у!» и коза скачет прочь.
	var g0: Dictionary = herd.goats[0]
	await wait_until(func() -> bool: return (g0["hop"] as Dictionary).is_empty(), 2.0)
	# Пока котик подходит, коза сама не прыгает: в прыжке она его не замечает, а приземлиться могла
	# дальше пугливого круга — и «Мее-у!» не было (сид 8888). Прыгнуть прочь от котика ей можно.
	g0["rest"] = 60.0
	var at: Vector2 = g0["pos"]
	var c: Vector2i = World.world_to_cell(at + Vector2(0.0, 1.0))
	var side: int = -1 if int(g0["home"]) > c.x else 1
	# Котик встаёт на уступ рядом — в пугливом круге козы: через две клетки уступ бывает ниже,
	# и котик оказывался в 62 px при круге в 56 (сид 8888).
	var spot: Vector2 = at + Vector2(float(side) * 24.0, -12.0)
	for k in [2, 1, -1, -2]:
		var sx: int = c.x + side * int(k)
		var sy: int = MountainGoats.stand_y(sx, c.y)
		var p: Vector2 = Vector2(float(sx * World.TILE) + 8.0, float(sy * World.TILE) - 12.0)
		if sy >= 0 and p.distance_to(at) < MountainGoats.SHY - 8.0:
			spot = p
			break
	player.global_position = spot
	player.vel = Vector2.ZERO
	var bleats0: int = herd.bleats
	var bleated: bool = await wait_until(func() -> bool: return herd.bleats > bleats0, 3.0)
	await wait(MountainGoats.HOP_TIME + 0.3)
	var d0: float = at.distance_to(player.global_position)
	var d1: float = Vector2(g0["pos"]).distance_to(player.global_position)
	ok("подошёл котик — «Мее-у!» и коза скачет прочь", bleated and Tr.s("Мее-у!") != ""
			and (d1 > d0 or not (g0["hop"] as Dictionary).is_empty() or Vector2(g0["pos"]) != at),
			"было %.0f px, стало %.0f px" % [d0, d1])
