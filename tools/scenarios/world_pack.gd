extends ScenarioBase
## Свой мир сервера (docs/world-packs.md): файл worlds/star_garden.json применяется,
## мир строится по нему и возвращается к обычному без следа.
##  * свои блоки: имена, вид, рецепты; жилы и пятна в мире; постройки на местах;
##  * жители с новыми именами и заданиями, свои главы журнала, погода — споры;
##  * правила: слабая гравитация (прыжок выше), падение без урона, прыгучее желе;
##  * тот же файл и сид — тот же мир; сохранение помнит файл; снятие — обычный мир.

const FILE: String = "res://worlds/star_garden.json"
var _seed0: int = 0
## Блоки площадки, которую расчистила _make_lane: [клетка, блок].
var _lane_saved: Array = []


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	var plain_name: String = Village.npc_name(0)
	var jump0: float = await _jump_height()
	_restore_lane()
	var src: String = FileAccess.get_file_as_string(FILE)
	var r: Dictionary = WorldPack.parse(src)
	ok("файл мира разобран без ошибок", bool(r["ok"]) and (r["errors"] as Array).is_empty(), str(r["errors"]))
	ok("файл мира применён", WorldPack.apply_text(src) == "" and WorldPack.active())
	_make()
	await wait(0.4)
	# Свои блоки.
	var pink: int = WorldPack.tile_id("custom:kafel_pink")
	var jelly: int = WorldPack.tile_id("custom:star_jelly")
	ok("свои блоки названы", DB.tile_name(pink) == "Розовый кафель" and DB.item_name(WorldPack.item_id("custom:pool")) == "Голубая плитка")
	ok("свой блок — в рецептах и ставится", not DB.item_legacy(WorldPack.item_id("custom:kafel_pink"))
			and DB.find_recipe_for(WorldPack.item_id("custom:kafel_pink")).size() > 0)
	ok("рецепт файла: пыль → кристалл", _has_recipe(IDs.I.CRYSTAL, WorldPack.item_id("custom:stardust")))
	var dust: int = 0
	for i in World.tiles.size():
		if World.tiles[i] == WorldPack.tile_id("custom:stardust"):
			dust += 1
	ok("звёздная пыль — жилами в пещерах", dust > 50, "%d клеток" % dust)
	# Постройки.
	var placed: int = 0
	for s in World.pack_structures:
		if bool(s["ok"]):
			placed += 1
	ok("все постройки встали", placed == (WorldPack.data["structures"] as Array).size(), "%d" % placed)
	var terrace: Dictionary = World.pack_structures[2]
	var rc: Rect2i = terrace["rect"]
	ok("терраса из кафеля: низ — розовый кафель", World.get_tile(rc.position.x + 3, rc.end.y - 1) == pink)
	var chest_ok: bool = false
	for c in World.machines.keys():
		var m = World.machines[c]
		if is_instance_valid(m) and m is Chest and Rect2i(World.pack_structures[5]["rect"]).has_point(c):
			for st in m.slots:
				if st != null and not st.is_empty() and st.id == IDs.I.LENS:
					chest_ok = true
	ok("в обсерватории — сундук с находками", chest_ok)
	# Жители и лор.
	ok("жители по файлу", Village.npc_name(0) == "Настоятельница Мурлыка"
			and int(Village.quest(0, 0)["item"]) == WorldPack.item_id("custom:stardust"))
	ok("главы журнала по файлу", Lore.chapter_title(0) == "Колыбельная Луны" and Lore.chapter(1).contains("прыгучее"))
	ok("погода — споры", WorldPack.weather() == "spores")
	ok("строка смены называет мир по файлу, а не край", UI.hud.day_label().begins_with("Звёздный сад · День "),
			UI.hud.day_label())
	ok("мобы по файлу: ниндзя и червя нет", not WorldPack.mob_on("ninja") and not WorldPack.mob_on("worm")
			and WorldPack.mob_on("giant"))
	# Правила: гравитация и падение.
	var jump1: float = await _jump_height()
	ok("слабая гравитация: прыжок выше", jump1 > jump0 * 1.4, "%.0f px против %.0f" % [jump1, jump0])
	await _fall_and_jelly(jelly)
	_restore_lane()
	# Тот же файл и сид — тот же мир.
	var h1: int = hash(World.tiles)
	_make()
	ok("тот же файл и сид — тот же мир", hash(World.tiles) == h1)
	# Сохранение помнит файл мира.
	ok("сохранение записано", Save.save_game("world_pack_test"))
	WorldPack.clear()
	_make()
	ok("снят: обычный мир", not WorldPack.active() and hash(World.tiles) == plain_hash and Village.npc_name(0) == plain_name)
	ok("снят: строка смены — без названия мира", UI.hud.day_label().begins_with("День "), UI.hud.day_label())
	ok("снят: свой блок скрыт", DB.item_legacy(WorldPack.item_id("custom:kafel_pink")) or WorldPack.item_id("custom:kafel_pink") < 0)
	ok("загрузка вернула свой мир", Save.load_game("world_pack_test") and WorldPack.active()
			and WorldPack.title() == "Звёздный сад" and hash(World.tiles) == h1, WorldPack.title())
	Save.remove("world_pack_test")
	WorldPack.clear()
	_make()
	ok("в конце — обычный мир", hash(World.tiles) == plain_hash)
	clear_input()
	finish()


func _has_recipe(out: int, input: int) -> bool:
	for rr in DB.recipes:
		if int(rr["out"]) == out and (rr["in"] as Dictionary).has(input):
			return true
	return false


## Падение с 12 клеток на землю — без урона (правило файла); на желе — подбросило.
func _fall_and_jelly(jelly: int) -> void:
	var lane: Vector2i = _flat_lane()
	ok("ровная площадка", lane.x >= 0, str(lane))
	if lane.x < 0:
		return
	var top: float = float(lane.y * World.TILE)
	var cx: float = float((lane.x + 2) * World.TILE) + 8.0
	player.invuln = 0.0
	var hp0: float = player.hp
	player.global_position = Vector2(cx, top - 12.0 * World.TILE - 12.0)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 5.0)
	await wait(0.2)
	ok("падение без урона (fall_damage 0)", player.hp >= hp0, "%.0f → %.0f" % [hp0, player.hp])
	player.invuln = 1.0e9
	for x in range(lane.x, lane.x + 5):
		World.set_tile(x, lane.y, jelly)
	player.last_bounce = 0.0
	player.global_position = Vector2(cx, top - 10.0 * World.TILE - 12.0)
	player.vel = Vector2.ZERO
	ok("прыгучее желе подбрасывает", await wait_until(func() -> bool: return player.last_bounce > 0.0, 5.0),
			"%.0f" % player.last_bounce)
	await wait_until(func() -> bool: return player.on_ground and absf(player.vel.y) < 1.0, 8.0)
	for x in range(lane.x, lane.x + 5):
		World.set_tile(x, lane.y, IDs.T.GRASS)


func _jump_height() -> float:
	var lane: Vector2i = _flat_lane()
	player.global_position = Vector2(float((lane.x + 6) * World.TILE) + 8.0, float(lane.y * World.TILE) - 11.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.15)
	var y0: float = player.global_position.y
	var best: float = y0
	hold(KEY_SPACE)
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1500:
		best = minf(best, player.global_position.y)
		await get_tree().process_frame
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	return y0 - best


func _flat_lane() -> Vector2i:
	var c: int = World.world_to_cell(World.spawn_point).x
	for d in range(0, 200):
		for x0 in [c + 22 + d, c - 34 - d]:
			if x0 < 4 or x0 + 12 >= World.W - 4:
				continue
			var g: int = World.surface[x0]
			var good: bool = true
			for x in range(x0, x0 + 12):
				if World.surface[x] != g or World.get_tile(x, g) != IDs.T.GRASS:
					good = false
					break
				for dy in range(1, 16):
					if World.get_tile(x, g - dy) != IDs.T.AIR:
						good = false
						break
			if good:
				return Vector2i(x0, g)
	return _make_lane(c)


## Ровного места у спавна нет (сид 6007: «Звёздный сад» в горбах и шляпках на 200 клеток в обе
## стороны) — площадку расчищаем сами: проверки тут про гравитацию и падение, а не про рельеф.
## Та же клетка при каждом вызове: поверхность мира (World.surface) расчистка не меняет. Прежние
## блоки помнит _lane_saved: после проверок их возвращает _restore_lane («тот же сид — тот же мир»).
func _make_lane(c: int) -> Vector2i:
	var x0: int = clampi(c + 22, 4, World.W - 17)
	var g: int = World.surface[x0]
	var box: Rect2i = Rect2i(x0, g - 15, 12, 19)
	if _lane_saved.is_empty():
		for x in range(box.position.x, box.end.x):
			for y in range(box.position.y, box.end.y):
				_lane_saved.append([Vector2i(x, y), World.get_tile(x, y)])
	for m in World.machines.keys():
		if box.has_point(m):
			remove_machine(m)
	for p in World.plants:
		if is_instance_valid(p) and box.grow(2).has_point(World.world_to_cell((p as Plant).global_position)):
			(p as Plant).alive = false
	clear_box(box.position, 12, 15)
	for x in range(x0, x0 + 12):
		World.set_tile(x, g, IDs.T.GRASS)
		for y in range(g + 1, g + 4):
			World.set_tile(x, y, IDs.T.DIRT)
	return Vector2i(x0, g)


func _restore_lane() -> void:
	for e in _lane_saved:
		World.set_tile((e[0] as Vector2i).x, (e[0] as Vector2i).y, int(e[1]))
	_lane_saved.clear()


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
