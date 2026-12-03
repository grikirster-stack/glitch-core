extends ScenarioBase
## Огненный червь в лаве (ролик «Страж рассвета 2», docs/video_dawn_guard_2.md).
##
## Червь «боится света», а лава светится сама (0,4 на клетку): Огненный червь, который в
## ней живёт, пятился всё время, пока плыл, и до шумного героя не доплывал; середина
## озера (без стены рядом) ему тоже была непроходима. Теперь:
##   * своя лава Огненному червю не свет (GiantWorm.scary_light), а фонарь и прожектор — свет;
##   * лава проходима для него вся, для остальных червей — нет;
##   * шумный герой на берегу — червь плывёт к нему по лаве, а не пятится.


func run() -> void:
	Game.mobs_in_scenario = true
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	var floor_y: int = stand_in_corridor(2)
	await wait(0.3)
	# Озеро лавы 14 × 4 у базы, над ним воздух; герой — на каменном берегу справа.
	var x0: int = clampi(World.beacon_cell.x + 8, 4, World.W - 30)
	var y0: int = floor_y + 2
	for x in range(x0 - 1, x0 + 22):
		for y in range(y0 - 6, y0 + 6):
			if World.in_bounds(x, y):
				World.set_tile(x, y, IDs.T.STONE if y >= y0 + 4 or x == x0 - 1 else IDs.T.AIR)
	for x in range(x0, x0 + 14):
		for y in range(y0, y0 + 4):
			World.set_tile(x, y, IDs.T.LAVA)
	for x in range(x0 + 14, x0 + 22):
		for y in range(y0, y0 + 4):
			World.set_tile(x, y, IDs.T.STONE)
	player.global_position = World.cell_to_world(Vector2i(x0 + 17, y0 - 1))
	player.vel = Vector2.ZERO
	await wait(0.2)
	var hell: Dictionary = BiomeStyle.WORMS["hell"]
	var meadow: Dictionary = BiomeStyle.WORMS["meadow"]
	var mid: Vector2i = Vector2i(x0 + 6, y0 + 2)
	var glow: float = World.light_at(mid)
	var scary: float = GiantWorm.scary_light(mid, hell)
	print("  [свет] в середине лавы %.2f, страшного Огненному %.2f (порог %.2f)" % [glow, scary, Balance.WORM_LIGHT_FEAR])
	ok("лава светится ярче порога страха", glow > Balance.WORM_LIGHT_FEAR, "%.2f" % glow)
	ok("своя лава Огненному червю не страшна", scary <= Balance.WORM_LIGHT_FEAR, "%.2f" % scary)
	ok("середина озера проходима Огненному, Большому — нет",
			GiantWorm.passable_for(mid, hell) and not GiantWorm.passable_for(mid, meadow))
	var lamp: Dictionary = World.add_light_source(World.cell_to_world(mid + Vector2i(1, 0)), 120.0, 2.0)
	ok("прожектор рядом — страшно и в лаве", GiantWorm.scary_light(mid, hell) > Balance.WORM_LIGHT_FEAR,
			"%.2f" % GiantWorm.scary_light(mid, hell))
	World.remove_light_source(lamp)

	# Шумный герой на берегу: червь плывёт к нему по лаве.
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(Vector2i(x0 + 2, y0 + 2)), 5)
	w.style = hell
	World.add_world_node(w)
	await wait(0.2)
	var d0: float = w.global_position.distance_to(player.global_position)
	var recoils: int = 0
	var t0: float = now()
	while now() - t0 < 6.0:
		player.noise = 46.0
		if w.state == GiantWorm.St.RECOIL:
			recoils += 1
		await wait(0.1)
	var d1: float = w.global_position.distance_to(player.global_position)
	print("  [червь] до героя %.0f → %.0f px, пятился %d раз" % [d0, d1, recoils])
	ok("плывёт к шумному герою по лаве", d1 < d0 - 48.0, "%.0f → %.0f px" % [d0, d1])
	ok("от своей лавы не пятится", recoils == 0, "%d" % recoils)
	w.queue_free()
	finish()
