extends ScenarioBase
## Станции целы после остальной генерации (#1566). Станции ставятся на шаге 8, а ложбина под
## небесным Мурградом, чаши озёр и площадка горнолыжного курорта режут землю позже — раньше они
## проходили прямо по комнате: потолок под травой или песком озера, в комнате земля, в Горах
## станция стиралась целиком вместе с терминалом.
##  * у каждой станции мира: терминал на месте, потолок из панелей цел, два верхних ряда комнаты
##    свободны, над потолком не меньше трёх клеток породы, терминал не ближе шести клеток к траве;
##  * миры — из списка CASES (край, сид): 23 мира, где раньше станцию резали ложбина, озеро и курорт;
##  * `--ruin-scan=1000-1119,2718` — вместо списка обойти сиды по всем краям и напечатать повреждённые;
##    с `--ruin-hash` — ещё и отпечаток клеток каждого мира: так сверяют, какие миры правка изменила.

const BIOMES: Array = [Biomes.MEADOW, Biomes.SNOW, Biomes.MUSHROOM, Biomes.CITY, Biomes.MOUNTAINS, Biomes.HELL, Biomes.FOREST, Biomes.BONES]
## Край и сид мира, где раньше станцию резала остальная генерация.
const CASES: Array = [
	# Ложбина под небесным Мурградом: в Горах станция стиралась вместе с терминалом.
	[Biomes.MOUNTAINS, 1010], [Biomes.MOUNTAINS, 1042], [Biomes.MOUNTAINS, 1056], [Biomes.MOUNTAINS, 1059],
	[Biomes.MOUNTAINS, 1060], [Biomes.MOUNTAINS, 1082], [Biomes.MOUNTAINS, 1115], [Biomes.MOUNTAINS, 1121],
	[Biomes.MEADOW, 1121], [Biomes.MEADOW, 1172], [Biomes.MEADOW, 2718], [Biomes.BONES, 1064],
	[Biomes.FOREST, 1080], [Biomes.HELL, 1080],
	# Чаша и пляж озера. Город на сиде 12345 — мир CI: там озеро срезало потолок станции № 1.
	[Biomes.FOREST, 1044], [Biomes.FOREST, 1067], [Biomes.CITY, 1062], [Biomes.CITY, 12345], [Biomes.BONES, 1101],
	[Biomes.MEADOW, 1261], [Biomes.MEADOW, 1280],
	# Площадка горнолыжного курорта.
	[Biomes.SNOW, 1048], [Biomes.SNOW, 1090],
]

var _biome0: String = ""
var _force0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_biome0 = World.biome
	_force0 = World.village_force
	var seed0: int = World.world_seed
	var scan: Array = []
	var hashes: bool = OS.get_cmdline_user_args().has("--ruin-hash")
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with("--ruin-scan="):
			for span in String(arg).trim_prefix("--ruin-scan=").split(","):
				var parts: PackedStringArray = String(span).split("-")
				scan.append(Vector2i(int(parts[0]), int(parts[parts.size() - 1])))
	# Деревня — где её прячет сид: раннер сценариев держит её на траве, а ложбину роет только остров.
	# С `--ruin-surface` — как у раннера: так сверяют миры, в которых идут остальные сценарии.
	if not OS.get_cmdline_user_args().has("--ruin-surface"):
		World.village_force = -1
	var worlds: int = 0
	var bad_worlds: PackedStringArray = PackedStringArray()
	var cases: Array = CASES.duplicate()
	if not scan.is_empty():
		cases.clear()
		for span in scan:
			for s in range(int(span.x), int(span.y) + 1):
				for b in BIOMES:
					cases.append([b, s])
	for c in cases:
		World.biome = String(c[0])
		regen_world(int(c[1]))
		worlds += 1
		if hashes:
			var ctx: HashingContext = HashingContext.new()
			ctx.start(HashingContext.HASH_MD5)
			ctx.update(World.tiles)
			print("@@ HASH %s %d %s" % [c[0], c[1], ctx.finish().hex_encode()])
		var bad: PackedStringArray = damaged()
		if not bad.is_empty():
			bad_worlds.append("%s %d: %s" % [c[0], c[1], "; ".join(bad)])
			print("@@ РУИНА %s %d mode=%d: %s" % [c[0], c[1], World.village_mode, "; ".join(bad)])
		if worlds % 16 == 0:
			await get_tree().process_frame
	print("@@ ИТОГО миров %d, с повреждённой станцией %d" % [worlds, bad_worlds.size()])
	ok("станции целы во всех мирах (%d)" % worlds, bad_worlds.is_empty() and worlds > 0, " | ".join(bad_worlds.slice(0, 6)))
	World.village_force = _force0
	World.biome = _biome0
	regen_world(seed0)
	Game.reset_run()
	player.global_position = World.spawn_point
	player.invuln = 0.0
	finish()


## Что не так у станций этого мира: пусто — все целы.
func damaged() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for c in World.ruin_caches:
		var i: int = int(c["index"])
		var cx: int = int(c.get("cx", -1))
		var half: int = int(c.get("half", 0))
		var floor_y: int = int(c.get("floor", -1))
		if cx < 0 or floor_y < 0:
			continue
		var why: PackedStringArray = PackedStringArray()
		var term: Vector2i = Vector2i(-1, -1)
		for t in World.terminals:
			if int(World.terminal_chapters.get(t, -1)) == Lore.BASE_TERMINALS + i and World.get_tile_v(t) == IDs.T.TERMINAL:
				term = t
				break
		if term.x < 0:
			why.append("терминала нет")
		var y0: int = floor_y - World.RUIN_ROOM_H
		var holes: int = 0
		var filled: int = 0
		var thin: int = 0
		for x in range(cx - half, cx + half + 1):
			if x < 1 or x >= World.W - 1:
				continue
			if World.get_tile(x, y0) != IDs.T.PANEL:
				holes += 1
			if x > cx - half and x < cx + half:
				for y in [y0 + 1, y0 + 2]:
					var t: int = World.get_tile(x, y)
					if t == IDs.T.DIRT or t == IDs.T.GRASS or t == IDs.T.SAND or t == IDs.T.SNOW or t == IDs.T.STONE or t == IDs.T.WATER:
						filled += 1
			var rock: int = 0
			for y in range(int(World.surface[x]) + 1, y0 + 1):
				if DB.tile_solid(World.get_tile(x, y)):
					rock += 1
			if rock < 3:
				thin += 1
		if holes > 0:
			why.append("в потолке дыр %d" % holes)
		if filled > 0:
			why.append("в комнате засыпано клеток %d" % filled)
		if thin > 0:
			why.append("породы над потолком меньше трёх в %d колонках" % thin)
		if term.x >= 0 and term.y - int(World.surface[clampi(term.x, 0, World.W - 1)]) < 6:
			why.append("терминал в %d клетках от травы" % (term.y - int(World.surface[term.x])))
		if not why.is_empty():
			out.append("№%d (%d, %d)%s: %s" % [i, cx, floor_y, _cutter(cx, half), ", ".join(why)])
	return out


## Кто режет землю над колонками станции: ложбина небесного Мурграда, озеро или курорт.
func _cutter(cx: int, half: int) -> String:
	var who: PackedStringArray = PackedStringArray()
	if World.village_mode == World.V_SKY and World.village_cell.x >= 0 \
			and absi(cx - World.village_cell.x) <= World.VILLAGE_HALF + 3 + half:
		who.append("под ложбиной")
	for l in World.lakes:
		if cx + half + 1 >= int(l[0]) - 4 and cx - half - 1 <= int(l[0]) + int(l[1]) + 3:
			who.append("под озером")
	if not World.ski_resort.is_empty():
		var x0: int = int(World.ski_resort["x0"])
		if cx + half + 1 >= x0 - 1 and cx - half - 1 <= x0 + World.SKI_WIDTH - 2:
			who.append("под курортом")
	return " " + ", ".join(who) if not who.is_empty() else ""
