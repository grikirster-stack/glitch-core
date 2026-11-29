extends ScenarioBase
## Биом «Грибной лес» (docs/rocket.md, этап 5): мир того же генератора, но грибной.
##  * поверхность — сиреневый мицелий (атлас биома 4) с бирюзовыми огоньками;
##  * вместо сакур, яблонь и свечников — гигантские грибы: потрясёшь — грибочки у ножки,
##    срубишь — прыгучие шляпки (блоки) и споры (семечки гриба);
##  * шляпка прыгучая: упал на неё — подбросило, с зажатым S — сел мягко и без ушиба,
##    прыжок со шляпки выше обычного;
##  * котики в грибных шляпках, у Бабушки Мурлыки первое задание — грибы на суп;
##  * у поверхности плывут споры (ночью — светлячки); в Мурграде их нет.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	ok("погоды в Мурграде нет", await wait_until(func() -> bool: return not UI.snow.visible, 3.0))
	_make(Biomes.MUSHROOM)
	await wait(0.4)
	ok("биом мира — «Грибной лес»", World.biome == Biomes.MUSHROOM and Village.biome == Biomes.MUSHROOM)
	var gx: int = World.beacon_cell.x + 40
	var gy: int = World.surface[gx]
	var id: int = World.get_tile(gx, gy)
	var alt: int = ((gx * 374761393 + gy * 668265263) >> 15) & (DB.TEX_ALTS - 1)
	var want: Vector2i = DB.atlas_var[id * DB.VARIANTS + DB.variant_index(4, alt, World._cell_variant(gx, gy, id) & 15)]
	var face: Vector2i = World.cell_atlas(gx, gy)
	ok("поверхность нарисована мицелием (атлас биома 4)", face == want and face.x >= 0, "%s / %s" % [face, want])
	var trees: int = 0
	for x in World.W:
		for y in range(maxi(0, World.SEA_LEVEL - 30), World.SEA_LEVEL + 20):
			if World.get_tile(x, y) == IDs.T.TREE:
				trees += 1
	ok("свечников нет", trees == 0, "стеблей %d" % trees)
	var mush: Array = []
	var others: int = 0
	for p in World.plants:
		if String(p.kind) == "mushroom":
			mush.append(p)
		elif String(p.kind) in ["sakura", "apple", "palm", "spruce"]:
			others += 1
	ok("гигантские грибы растут, сакур/яблонь/пальм нет", mush.size() >= 3 and others == 0,
			"грибов %d, иных %d" % [mush.size(), others])
	if mush.size() >= 2:
		await _pick_and_chop(mush[0], mush[1])
	ok("спора сажается гигантским грибом", World.seed_kind(IDs.I.SPORE) == "mushroom")
	ok("котики в грибных шляпках", Profile.Look.part(Village.npc_look(1), Profile.Look.ACCESSORY) == 4)
	ok("Бабушка Мурлыка просит грибов на суп", int(Village.quest(0, 0)["item"]) == IDs.I.MUSHROOM)
	await _bounce()
	# Споры у поверхности.
	player.global_position = Vector2(float(gx * World.TILE) + 8.0, float(gy * World.TILE) - 12.0)
	await wait(1.0)
	ok("у поверхности плывут споры", UI.snow.visible and UI.snow.mode == "spores")
	_make(Biomes.MEADOW)
	await wait(1.0)
	ok("обратно Мурград: спор нет", World.biome == Biomes.MEADOW and not UI.snow.visible)
	clear_input()
	finish()


## Потрясти гриб — грибочки; срубить другой — шляпки и споры.
func _pick_and_chop(a: Plant, b: Plant) -> void:
	Game.flora_at(a.index)
	var m0: int = player.inv.count_of(IDs.I.MUSHROOM)
	player.global_position = a.global_position + Vector2(-14.0, -12.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var said: String = Game.plant_pick(player, a.index)
	ok("потряс гриб — грибочки", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.MUSHROOM) > m0, 3.0), "«%s»" % said)
	ok("гриб съедобный", DB.item_food(IDs.I.MUSHROOM) > 0.0)
	var c0: int = player.inv.count_of(IDs.I.MUSH_CAP)
	var s0: int = player.inv.count_of(IDs.I.SPORE)
	player.global_position = b.global_position + Vector2(-14.0, -12.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var said2: String = Game.chop_plant(player, b.index)
	ok("срубил гриб — прыгучие шляпки", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.MUSH_CAP) >= c0 + 3, 3.0), "«%s»" % said2)
	ok("и споры", await wait_until(func() -> bool: return player.inv.count_of(IDs.I.SPORE) > s0, 3.0))


## Площадка из шляпок на ровной земле; падение сверху — отскок, с S — мягко.
func _bounce() -> void:
	var lane: Vector2i = _flat_lane()
	ok("ровная площадка для шляпок", lane.x >= 0, str(lane))
	if lane.x < 0:
		return
	for x in range(lane.x, lane.x + 5):
		World.set_tile(x, lane.y, IDs.T.MUSH_CAP)
	var top: float = float(lane.y * World.TILE)
	var cx: float = float((lane.x + 2) * World.TILE) + 8.0
	# 1. Падение с 9 клеток — подбросило вверх.
	player.last_bounce = 0.0
	await _drop(cx, top, 9)
	var bounced: bool = await wait_until(func() -> bool: return player.last_bounce > 0.0, 3.0)
	ok("упал на шляпку — подбросило", bounced and player.last_bounce >= Player.CAP_BOUNCE_MIN,
			"%.0f px/с" % player.last_bounce)
	await wait_until(func() -> bool: return player.on_ground and absf(player.vel.y) < 1.0, 6.0)
	# 2. Падение с 12 клеток с зажатым S — сел мягко, без ушиба (урон включён).
	var hp0: float = player.hp
	player.invuln = 0.0
	player.last_bounce = 0.0
	hold(KEY_S)
	await _drop(cx, top, 12)
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.2)
	release(KEY_S)
	ok("с S — мягко сел на шляпку, не подбросило", player.last_bounce == 0.0 and player.on_cap(),
			"отскок %.0f" % player.last_bounce)
	ok("падение на шляпку не ушибает", player.hp >= hp0 and player.last_fall_damage == 0.0,
			"здоровье %.0f → %.0f" % [hp0, player.hp])
	player.invuln = 1.0e9
	# 3. Прыжок со шляпки выше, чем с земли.
	var on_cap: float = await _jump_height(Vector2(cx, top - 11.5))
	var on_ground: float = await _jump_height(Vector2(float((lane.x + 8) * World.TILE) + 8.0, top - 11.5))
	ok("со шляпки прыжок выше", on_cap > on_ground * 1.3, "шляпка %.0f px, земля %.0f px" % [on_cap, on_ground])
	for x in range(lane.x, lane.x + 5):
		World.set_tile(x, lane.y, IDs.T.GRASS)


func _drop(x: float, top: float, tiles: int) -> void:
	player.global_position = Vector2(x, top - float(tiles * World.TILE) - 12.0)
	player.vel = Vector2.ZERO
	await wait(0.05)


func _jump_height(at: Vector2) -> float:
	player.global_position = at
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)
	var y0: float = player.global_position.y
	var best: float = y0
	hold(KEY_SPACE)
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 900:
		best = minf(best, player.global_position.y)
		await get_tree().process_frame
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	return y0 - best


## Ровная трава на 12 клеток с воздухом над ней (6 клеток): левая клетка (−1 — нет).
func _flat_lane() -> Vector2i:
	var c: int = World.world_to_cell(World.spawn_point).x
	for d in range(0, 200):
		for x0 in [c + 6 + d, c - 18 - d]:
			if x0 < 4 or x0 + 12 >= World.W - 4:
				continue
			var g: int = World.surface[x0]
			var good: bool = true
			for x in range(x0, x0 + 12):
				if World.surface[x] != g or World.get_tile(x, g) != IDs.T.GRASS:
					good = false
					break
				for dy in range(1, 14):
					if World.get_tile(x, g - dy) != IDs.T.AIR:
						good = false
						break
			if good:
				return Vector2i(x0, g)
	return Vector2i(-1, -1)


func _make(b: String) -> void:
	World.biome = b
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
