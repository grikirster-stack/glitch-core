extends ScenarioBase
## Биом «Снег» (docs/rocket.md, этап 3): мир того же генератора, но зимний.
##  * поверхность — снег (атлас биома 3), на открытом верху — снежные шапки;
##  * вода на поверхности сверху замёрзла: лёд, под ним вода;
##  * на льду скользко: отпустил кнопку — герой катится дальше, чем по снегу;
##  * вместо сакур и яблонь — ёлочки; потрясёшь — шишки (они же семечки ёлочки);
##  * свечников (грибных деревьев) и лишайниковых кочек нет;
##  * котики в шарфиках, у Бабушки Мурлыки первое задание — дрова к печке;
##  * снегопад виден у поверхности и не виден в Мурграде;
##  * из семечка яблони растёт ёлочка — и котику об этом сказано сразу.

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.2)
	# Прошлый сценарий мог кончиться в «Снеге» — снег тает за ~0,7 с.
	ok("снегопада в Мурграде нет", await wait_until(func() -> bool: return not UI.snow.visible, 3.0))
	make_biome(Biomes.SNOW, _seed0)
	await wait(0.4)
	ok("биом мира — «Снег»", World.biome == Biomes.SNOW and Village.biome == Biomes.SNOW)
	var gx: int = World.beacon_cell.x + 40
	var gy: int = World.surface[gx]
	var face: Vector2i = World.cell_atlas(gx, gy)
	var want: Vector2i = DB.atlas_var[World.get_tile(gx, gy) * DB.VARIANTS + DB.variant_index(3, ((gx * 374761393 + gy * 668265263) >> 15) & (DB.TEX_ALTS - 1), World._cell_variant(gx, gy, World.get_tile(gx, gy)) & 15)]
	ok("поверхность нарисована снегом (атлас биома 3)", face == want and face.x >= 0, "%s / %s" % [face, want])
	var ice: int = 0
	var trees: int = 0
	var moss: int = 0
	for x in World.W:
		for y in range(maxi(0, World.SEA_LEVEL - 30), World.SEA_LEVEL + 20):
			var t: int = World.get_tile(x, y)
			if t == IDs.T.ICE:
				ice += 1
			elif t == IDs.T.TREE:
				trees += 1
			elif t == IDs.T.MOSS:
				moss += 1
	ok("на воде лёд", ice > 10, "%d клеток" % ice)
	ok("свечников и кочек нет", trees == 0 and moss == 0, "стеблей %d, кочек %d" % [trees, moss])
	var spruce: Plant = null
	var others: int = 0
	for p in World.plants:
		if String(p.kind) == "spruce":
			spruce = p if spruce == null else spruce
		elif String(p.kind) in ["sakura", "apple", "palm"]:
			others += 1
	ok("ёлочки растут, сакур/яблонь/пальм нет", spruce != null and others == 0, "иных %d" % others)
	# Ёлочка: E — шишки.
	if spruce != null:
		Game.flora_at(spruce.index)
		var cones0: int = player.inv.count_of(IDs.I.SEED_SPRUCE)
		player.global_position = spruce.global_position + Vector2(-14.0, -12.0)
		player.vel = Vector2.ZERO
		await wait(0.3)
		var said: String = Tr.shown(Game.plant_pick(player, spruce.index))
		var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.SEED_SPRUCE) > cones0, 3.0)
		ok("потряс ёлочку — шишки", got, "«%s»" % said)
		ok("шишка сажается ёлочкой", World.seed_kind(IDs.I.SEED_SPRUCE) == "spruce")
	# Котики и задание.
	ok("котики в шарфиках", Profile.Look.part(Village.npc_look(1), Profile.Look.ACCESSORY) == 0)
	ok("Бабушка Мурлыка просит дров к печке", int(Village.quest(0, 0)["item"]) == IDs.I.LOG)
	await _slide()
	await _apple_seed()
	# Снегопад у поверхности.
	player.global_position = Vector2(float(gx * World.TILE) + 8.0, float(gy * World.TILE) - 12.0)
	await wait(1.0)
	ok("у поверхности идёт снег", UI.snow.visible)
	make_biome(Biomes.MEADOW, _seed0)
	await wait(1.0)
	ok("обратно Мурград: снега нет", World.biome == Biomes.MEADOW and not UI.snow.visible)
	clear_input()
	finish()


## Лёд скользкий: разгон по льду, отпустил — тормозной путь больше, чем по снегу.
func _slide() -> void:
	var lane: Vector2i = _ice_lane()
	ok("лёд для катания (≥ 10 клеток в ряд)", lane.x >= 0, str(lane))
	if lane.x < 0:
		return
	var on_ice: float = await _brake_distance(lane)
	var on_snow: float = await _brake_distance(_snow_lane())
	ok("на льду тормозной путь длиннее", on_ice > on_snow * 2.0, "лёд %.0f px, снег %.0f px" % [on_ice, on_snow])


## Карточка семечка обещает яблоню, а в Снегу своё дерево — ёлочка: строка о посадке так и говорит.
func _apple_seed() -> void:
	# Ровное место, где сажать можно: у фонтана Мурграда, например, нельзя (сид 4242).
	var spot: Vector2i = Vector2i(-1, -1)
	for x in range(20, World.W - 40):
		var at: Vector2i = Vector2i(x, World.surface[x] - 1)
		if World.surface[x - 2] == World.surface[x] and World.seed_denial("apple", at) == "":
			spot = at
			break
	player.global_position = World.cell_to_world(spot - Vector2i(2, 0))
	player.vel = Vector2.ZERO
	player.inv.selected = empty_slot()
	player.inv.slots[player.inv.selected] = ItemStack.new(IDs.I.SEED_APPLE, 1)
	aim(World.cell_to_world(spot))
	await wait(0.3)
	var plants0: int = World.plants.size()
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	var sown: Plant = World.plants.back() as Plant if World.plants.size() > plants0 else null
	ok("семечко яблони в Снегу растёт ёлочкой, и об этом сказано", sown != null and sown.kind == "spruce"
			and note_has("вырастет ёлочка"), "%s, %s" % [sown.kind if sown != null else "не посажено", str(note_texts())])


func _brake_distance(start: Vector2i) -> float:
	player.global_position = Vector2(float(start.x * World.TILE) + 8.0, float(start.y * World.TILE) - 11.5)
	player.vel = Vector2.ZERO
	await wait(0.2)
	hold(KEY_D)
	await wait(0.5)
	release(KEY_D)
	var x0: float = player.global_position.x
	await wait(1.2)
	return player.global_position.x - x0


## Ровный снег на 16 клеток с воздухом над ним: левая клетка (у лагеря, если нет — спавн).
func _snow_lane() -> Vector2i:
	for x0 in range(20, World.W - 40):
		var g: int = World.surface[x0]
		var ok_l: bool = World.get_tile(x0, g) == IDs.T.GRASS
		for x in range(x0, x0 + 16):
			if not ok_l:
				break
			if World.surface[x] != g or World.get_tile(x, g) != IDs.T.GRASS:
				ok_l = false
			for dy in range(1, 4):
				if World.get_tile(x, g - dy) != IDs.T.AIR:
					ok_l = false
		if ok_l:
			return Vector2i(x0, g)
	return World.world_to_cell(World.spawn_point)


## Ряд льда шириной ≥ 10 клеток: левая клетка ряда (−1 — нет).
func _ice_lane() -> Vector2i:
	for y in range(maxi(0, World.SEA_LEVEL - 30), World.SEA_LEVEL + 4):
		var run: int = 0
		for x in World.W:
			if World.get_tile(x, y) == IDs.T.ICE and World.get_tile(x, y - 1) == IDs.T.AIR \
					and World.get_tile(x, y - 2) == IDs.T.AIR:
				run += 1
				if run >= 14:
					return Vector2i(x - 13, y)
			else:
				run = 0
	return Vector2i(-1, -1)
