extends ScenarioBase
## Спрятанный Мурград (docs/hidden_village.md): деревня бывает на траве, на острове в
## небе и в пещере глубоко. Для каждого места (village_force):
##  * все жители стоят на твёрдом, под каждым домиком — пол, улица не в воде;
##  * остров: пол высоко над травой, за краями до травы свисают лианы, звездочёт выше;
##  * пещера: пол глубоко, над улицей воздух на высоту дома, в пещере нет воды и лавы,
##    на своде — фонари; звездочёт — на своём островке в небе над травой;
##  * таблички от лагеря: «Мурград →», у спрятанной последняя — «↑ в небе» или
##    «↓ глубоко»; подсказка в начале говорит и «вверх/вниз»;
##  * «горячо-холодно»: ближе 60 клеток — «Слышно мурчание», ближе 30 — «Совсем рядом»;
##  * значок деревни на миникарте — только когда её место открыто;
##  * по сиду в разных мирах встречаются все три места; сид кампании — на траве;
##  * пещера находит место и там, где на местах-кандидатах мешают руины и вентиляции (сиды 777
##    и 5239: раньше деревня там молча вставала на траву).

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	var world0: int = World.world_seed
	# Остров и пещера — на одном мире: на сиде прогона одному из них бывает негде встать.
	_seed0 = hidden_village_seed(world0)
	_mode_spread()

	for mode in [World.V_SKY, World.V_DEEP, World.V_SURFACE]:
		_make(mode)
		await wait(0.3)
		await _check(mode)
	_hard_deep()
	World.village_force = World.V_SURFACE
	Game.warmth_in_scenario = false
	_seed0 = world0
	_make(World.V_SURFACE)
	finish()


## Места по сиду: на 40 сидах луга — все три; сид кампании (31337) — на траве.
func _mode_spread() -> void:
	var seen: Dictionary = {}
	var keep_seed: int = World.world_seed
	World.village_force = -1
	for s in range(1, 41):
		World.world_seed = 1000 + s * 7
		World.biome = Biomes.MEADOW
		seen[World._pick_village_mode()] = true
	World.world_seed = 31337
	var campaign: int = World._pick_village_mode()
	World.world_seed = keep_seed
	ok("по сиду встречаются трава, небо и глубина", seen.size() == 3, str(seen.keys()))
	ok("сид кампании — на траве (главы строятся у деревни)", campaign == World.V_SURFACE)


## Сиды, где пещере мешали руины и вентиляции на всех местах-кандидатах: теперь её место —
## со сдвигом или на промежуточной глубине (World.VILLAGE_DEEP_SHIFTS, VILLAGE_DEEP_STEP).
func _hard_deep() -> void:
	var got: Array = []
	for s in [777, 5239]:
		World.village_force = World.V_DEEP
		World.biome = Biomes.MEADOW
		if World.tilemap:
			World.tilemap.clear()
		World.generate(s)
		got.append("%d: режим %d, клетка %s" % [s, World.village_mode, World.village_cell])
		if World.village_mode != World.V_DEEP:
			ok("пещера нашла место и там, где мешают руины и вентиляции", false, ", ".join(got))
			return
	ok("пещера нашла место и там, где мешают руины и вентиляции (сиды 777 и 5239)", true, ", ".join(got))


func _make(mode: int) -> void:
	World.village_force = mode
	World.biome = Biomes.MEADOW
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _check(mode: int) -> void:
	var name: String = ["на траве", "в небе", "глубоко"][mode]
	var vc: Vector2i = World.village_cell
	ok("Мурград %s: место выбрано" % name, vc.x >= 0 and World.village_mode == mode,
			"режим %d, клетка %s, мир %d" % [World.village_mode, vc, World.world_seed])
	if vc.x < 0:
		return
	# Жители и домики на твёрдом.
	var floating: Array = []
	for cat in World.village_npcs:
		var c: Vector2i = World.world_to_cell((cat as Node2D).global_position + Vector2(0.0, 12.0))
		if not World.is_solid_cell(c):
			floating.append(String(cat.get("npc_name")) if cat.get("npc_name") != null else str(c))
	ok("%s: все жители стоят на твёрдом" % name, floating.is_empty(), str(floating))
	var holes: int = 0
	for h in World.village_houses:
		var fl: Vector2 = (h as VillageHouse).floor_left
		var left: int = int(round(fl.x / float(World.TILE)))
		var row: int = int(round(fl.y / float(World.TILE)))
		for k in 3:
			if not World.is_solid_cell(Vector2i(left + 1 + k, row)):
				holes += 1
	ok("%s: под домиками пол" % name, holes == 0, "дыр %d" % holes)
	var wet: int = 0
	for x in range(vc.x - World.VILLAGE_HALF, vc.x + World.VILLAGE_HALF + 1):
		for y in range(vc.y - 6, vc.y):
			var t: int = World.get_tile(x, y)
			if t == IDs.T.WATER or t == IDs.T.LAVA:
				wet += 1
	ok("%s: на улице нет воды и лавы" % name, wet == 0, "%d клеток" % wet)
	var ground: int = World.surface[vc.x]
	match mode:
		World.V_SKY:
			ok("остров высоко над травой (≥ 15 клеток)", ground - vc.y >= 15, "пол %d, трава %d" % [vc.y, ground])
			ok("звездочёт — на островке над островом деревни", World.star_island.y <= vc.y - 10, "островок %s" % World.star_island)
			# Лианы висят за краями острова, от крон сакур до травы (как по ним лезут —
			# сценарий village_way).
			var reach: int = 0
			for l in World.village_lianas:
				var lv: Vector3i = l
				if absi(lv.x - vc.x) == World.VILLAGE_HALF + 3 and lv.y < vc.y and World.get_tile(lv.x, lv.y + lv.z) != IDs.T.AIR:
					reach += 1
			ok("за краями острова до травы свисают лианы", reach >= 2, "%d" % reach)
		World.V_DEEP:
			ok("пещера глубоко (≥ 30 клеток под травой)", vc.y - ground >= 30, "пол %d, трава %d" % [vc.y, ground])
			# Фонарик улицы — тоже клетка (светокристалл на столбике), и на сиде 271828 он висит ровно посередине.
			var stuck: Array = []
			for y in range(vc.y - 12, vc.y):
				var c := Vector2i(vc.x, y)
				if World.is_solid_cell(c) and World.get_tile_v(c) != IDs.T.LIGHT_CRYSTAL:
					stuck.append(c)
			ok("над улицей пещеры воздух на высоту дома", stuck.is_empty(), str(stuck))
			var lamps: int = 0
			for x in range(vc.x - World.VILLAGE_HALF, vc.x + World.VILLAGE_HALF):
				for y in range(vc.y - World.VILLAGE_CAVE_H - 1, vc.y - 8):
					if World.get_tile(x, y) == IDs.T.LIGHT_CRYSTAL:
						lamps += 1
			ok("на своде пещеры фонари", lamps >= 6, "%d" % lamps)
			ok("звездочёт — на островке над травой", World.star_island.y < World.surface[World.star_island.x] - 10,
					"островок %s" % World.star_island)
	# Таблички.
	var signs: Array = World.village_signs
	if mode != World.V_SURFACE:
		ok("%s: таблички от лагеря к деревне" % name, signs.size() >= 2, "%d" % signs.size())
	if not signs.is_empty() and mode != World.V_SURFACE:
		var last: String = String(signs[signs.size() - 1].title)
		var want: String = ["Мурград", "↑", "↓"][mode]
		ok("%s: последняя табличка — «%s»" % [name, last], last.contains(want))
		var on_ground: bool = true
		for s in signs:
			var c: Vector2i = World.world_to_cell((s as Node2D).position) + Vector2i(0, 1)
			on_ground = on_ground and World.is_solid_cell(c)
		ok("%s: таблички стоят на земле" % name, on_ground)
	# Подсказка «вверх/вниз».
	var hint: String = Tr.shown(Game.village_hint_text(World.spawn_point))
	if mode == World.V_SKY:
		ok("подсказка: остров — «вверх ↑»", hint.contains("вверх"), hint)
	elif mode == World.V_DEEP:
		ok("подсказка: пещера — «вниз ↓»", hint.contains("вниз"), hint)
	# Значок на миникарте — только когда место открыто.
	var hud = UI.hud
	ok("%s: до находки значка на миникарте нет" % name, hud != null and not hud.village_on_map())
	# Горячо-холодно.
	Game.warmth_in_scenario = true
	Game.village_warmth = 0
	var vcw: Vector2 = World.cell_to_world(vc)
	player.global_position = vcw + Vector2(50.0 * World.TILE, -float(World.TILE) * 2.0)
	player.vel = Vector2.ZERO
	ok("%s: ближе 60 клеток — «Слышно мурчание»" % name, await wait_until(func() -> bool:
		return Game.village_warmth >= 1, 3.0) and note_has("мурчание"))
	player.global_position = vcw + Vector2(25.0 * World.TILE, -float(World.TILE) * 2.0)
	player.vel = Vector2.ZERO
	ok("%s: ближе 30 — «Совсем рядом»" % name, await wait_until(func() -> bool:
		return Game.village_warmth >= 2, 3.0) and note_has("Совсем рядом"))
	Game.warmth_in_scenario = false
	World.reveal_around(vc, 30)
	await wait(0.2)
	ok("%s: открыл место — значок на миникарте" % name, hud != null and hud.village_on_map())
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
