extends "res://tools/terrain_reference.gd"
## Эталон ADR-037: готовый мир — рельеф, руины, лагерь, деревня, город, чудеса краёв, растения.
## Клетки и высоты идут байтами, постройки и лор — строками. Ту же запись собирает
## engine/examples/verify_world.rs из мира Rust и сверяет её целиком.
##
##     python3 -B tools/ci_tool.py res://tools/world_reference.gd --quit-after 2
##     … -- --seeds=1,2,3   — другие миры для проверки у себя

const OUTPUT := "res://engine/target/world.bin"
## Миры серверов (worlds/*.json): своя земля, постройки, пост соседа и порт котолётов.
const PACKS: Array[String] = ["murgrad", "rubber_forest", "clockwork_yard", "keeper_glade", "kosmosklon", "star_garden"]
## Мир, где всё с краю: горы круче некуда, пещер нет, озёр вдвое больше, а растёт что угодно.
const WILD := {
	"format": "glitch-world/1",
	"title": "Дикий край",
	"world": {
		"biome": "meadow", "seed": 5, "hills": 3.0, "caves": 0.0, "lakes": 2.2, "weather": "spores",
		"plants": {"density": 2.5, "kinds": ["spruce", "wheat", "nest", "cow", "boletus", "rubber", "bush", "bush"]},
	},
}
## И мир, где всё глубоко: земля низко, ходы, лава и руды сверх меры, а свои блоки рассыпаны везде, где можно.
const DEEP := {
	"format": "glitch-world/1",
	"title": "Глубокий край",
	"world": {
		"biome": "meadow", "seed": 6, "height": 70, "caves": 2.0, "tunnels": 8, "lava": 2.0, "trees": 3.0,
		"ores": {"coal": 0.0, "scrap": 3.0, "copper": 2.0, "iron": 0.3, "crystal": 3.0, "sulfur": 3.0},
	},
	"blocks": [
		{"key": "moss", "colors": ["#5FC8E8"], "gen": {"where": "surface", "chance": 0.3}},
		{"key": "clay", "colors": ["#5FC8E8"], "gen": {"where": "ground", "chance": 0.3}},
		{"key": "vein", "colors": ["#5FC8E8"], "gen": {"where": "cave", "chance": 0.3}},
		{"key": "core", "colors": ["#5FC8E8"], "gen": {"where": "deep"}},
	],
}

## Миллисекунды без отрисовки, света и поиска пути: их Rust в этой сверке не считает.
var _spent := 0.0


func _seeds() -> Array:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			return Array(arg.trim_prefix("--seeds=").split(",")).map(func(s: String) -> int: return int(s))
	return SEEDS


func _write_maps() -> bool:
	var world := root.get_node("World")
	var lore := root.get_node("Lore")
	world.blind = true
	lore.quiet = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	var count := 0
	for seed_value in _seeds():
		for canvas in _slots.CANVASES:
			# Первая семёрка — из дома (ADR-039). На первом сиде и плоском холсте край сам себе дом.
			var home: int = seed_value if count == 0 or canvas == "flat" else seed_value + 7
			for biome in _biomes.ORDER:
				if not _select_canvas(world, seed_value, biome, canvas):
					return false
				_write_map(file, world, lore, canvas, home, seed_value)
				count += 1
	for pack: Dictionary in PACKS.map(_read_pack) + [WILD, DEEP]:
		# Мурград сида не назвал: возьмём тот, на котором ему становится тесно от деревни.
		var seed_value := int(pack.get("world", {}).get("seed", 550352164))
		for biome in _biomes.ORDER:
			var error: String = _pack.apply_text(JSON.stringify(pack))
			if error != "":
				printerr("Не удалось взять мир «", pack["title"], "»: ", error)
				return false
			# Из мира сервера улетают и в другие края: земля там тоже по его файлу.
			var is_own: bool = world.biome == biome
			world.biome = biome
			_write_map(file, world, lore, "pack", seed_value if is_own else seed_value + 7, seed_value)
			count += 1
	var ok := file.get_error() == OK
	file.close()
	print("Готовые миры — %d в %s, в среднем %.0f мс на мир" % [count, OUTPUT, _spent / count])
	return ok


func _read_pack(name: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://worlds/%s.json" % name))


func _write_map(file: FileAccess, world: Node, lore: Node, canvas: String, home: int, seed_value: int) -> void:
	root.get_node("Game").voyage.home_seed = home
	# Как World.generate, но с ГСЧ на руках: его состояние тоже сверяется.
	var start := Time.get_ticks_usec()
	var rng: RandomNumberGenerator = world._generate_terrain(seed_value)
	world._finish_generation(rng, start)
	var stats: Dictionary = world.gen_stats
	_spent += stats["gen_ms"] - stats["sync_ms"] - stats["lights_ms"] - stats["astar_ms"]
	file.store_64(home)
	file.store_64(seed_value)
	file.store_pascal_string(canvas)
	file.store_pascal_string(world.biome)
	file.store_pascal_string(_pack.text)
	for y in world.surface:
		file.store_8(y)
	file.store_buffer(world.tiles)
	file.store_pascal_string("\n".join(_lines(world, lore, rng)))


func _lines(world: Node, lore: Node, rng: RandomNumberGenerator) -> PackedStringArray:
	var out := PackedStringArray()
	for cat in lore.crew:
		out.append("cat %s, %s, %s, %s" % [cat["full"], cat["name_r"], cat["callsign"], cat["gender"]])
	out.append("impostor %d" % lore.impostor["idx"])
	out.append("crystal %s" % lore.place_name("crystal", 0))
	for i in lore.TUNNEL_COUNT:
		out.append("tunnel %s" % lore.place_name("tunnel", i))
	for cache in world.ruin_caches:
		out.append("ruin %d±%d, %d, %s, %s, %s, %s" % [cache["cx"], cache["half"], cache["floor"],
				_cell(cache["cell"]), _cell(cache["sign_cell"]), cache["role"], cache["name"]])
	for c in world.terminals:
		out.append("terminal %s, %d" % [_cell(c), world.terminal_chapters[c]])
	for c in world.machines:
		out.append("machine %s, %s" % [_cell(c), _machine(world.machines[c])])
	for c in world.vents:
		out.append("vent %s" % _cell(c))
	out.append("camp %s" % _cell(world.beacon_cell))
	out.append("rng %d" % rng.state)
	_village(world, out)
	_city(world, out)
	_landscape(world, out)
	_greens(world, out)
	return out


func _machine(m: Node) -> String:
	match m.kind:
		"Chest":
			var items := PackedStringArray()
			for stack in m.slots:
				if not stack.is_empty():
					items.append("%d×%d" % [stack.id, stack.count])
			return "Chest " + " ".join(items)
		"Lever":
			return "Lever %s" % m.on
		"Ember":
			return "Ember %d %d" % [m.dir, m.coal]
	return m.kind


func _village(world: Node, out: PackedStringArray) -> void:
	for house in world.village_houses:
		out.append("house %s" % _house(house))
	# Классы с автозагрузками внутри в режиме --script называть нельзя, поэтому load().
	var lamp := load("res://scripts/entities/village_lamp.gd")
	for node in world.village_decor:
		if node.get_script() == lamp:
			var post: Vector2i = world.world_to_cell(node.position - Vector2(0.0, 1.0)) + Vector2i.DOWN
			out.append("lamp %s, %d" % [_cell(post), node.side])
	for area in world.protected_rects:
		out.append("protected %s" % _area(area))
	if world.village_cell.x < 0:
		return
	out.append("village %s, %s, star %s, burrow %s" % [["surface", "sky", "deep"][world.village_mode],
			_cell(world.village_cell), _cell(world.star_island), _area(world.village_burrow)])
	for cat in world.village_npcs:
		out.append("home %s" % _cell(world.world_to_cell(cat.position) + Vector2i.DOWN))


## Чертёж дома: числа с дробной частью — точными битами, чтобы не спорить об округлении.
func _house(house: Node) -> String:
	var out := PackedStringArray(["%d %d, style %d, cols %d, lot %s, door %s" % [
			int(house.floor_left.x) / 16, int(house.floor_left.y) / 16, house.style, house.body_cols,
			_cell(house.footprint()), _bits(house.door_left)]])
	for p in house.parts:
		out.append("block %d %d %d %d %s %s%s%s%s" % [p["c0"], p["c1"], p["r0"], p["r1"], p["roof"],
				_bits(p["rise"]), "" if p["main"] else " wing", " tower" if p.get("tower", false) else "",
				" crenel" if p["crenel"] else ""])
	for w in house.windows:
		out.append("window %s %s %s %s" % [_bits(w[0].x), _bits(w[0].y), w[1], _bits(w[2])])
	for b in house.flower_boxes:
		out.append("box %s %s %s" % [_bits(b[0].x), _bits(b[0].y), _bits(b[1])])
	for b in house.deco.get("balconies", []):
		out.append("balcony %s %s" % [_bits(b.position.x), _bits(b.position.y)])
	if not house.chimney.is_empty():
		var c: Dictionary = house.chimney
		out.append("chimney %s %s %s %s" % [_bits(c["x"]), _bits(c["w"]), _bits(c["top"]), _bits(c["base"])])
	if not house.garden.is_empty():
		var g: Dictionary = house.garden
		out.append("garden %d %d %d fence %s bush %s tree %s tulips %d %d" % [g["side"], g["c0"], g["c1"],
				g["fence"], "" if g["bush"] == "" else str(g["bush_c"]),
				"" if g["tree"] == "" else "%s %d" % [g["tree"], g["tree_c"]], g["tulips"], g["tulip_seed"]])
	out.append("bush %d sunflower %s trade %s" % [house.deco.get("bigbush", 0),
			house.deco.get("sunflower", false), house.trade()])
	return "; ".join(out)


func _city(world: Node, out: PackedStringArray) -> void:
	if world.city_span.x < 0:
		return
	out.append("city %s, bakery %d, hall %d" % [_cell(world.city_span),
			world.village_houses.find(world.bakery), world.village_houses.find(world.town_hall)])
	for lot in world.city_lots:
		out.append("lot %s" % _cell(lot))
	for c in world.city_trees:
		out.append("tree %s" % _cell(c))
	for kind in world.city_spots:
		for c in world.city_spots[kind]:
			out.append("%s %s" % [kind, _cell(c)])
	# Место горожанина в списке — это и его случай: от номера зависит, как котик выглядит.
	var walker := load("res://scripts/entities/city_cat.gd")
	for i in world.village_decor.size():
		var cat: Node2D = world.village_decor[i]
		if cat.get_script() == walker:
			var balcony: Vector2 = cat.balcony.position
			out.append("stroll %d, %s %s, %s%s" % [i, _bits(cat.walk_from), _bits(cat.walk_to), _bits(cat.position.y),
					", balcony %s %s" % [_bits(balcony.x), _bits(balcony.y)] if cat.on_balcony_now() else ""])
	var cable: Dictionary = world.city_cable
	if not cable.is_empty():
		out.append("cable %s, lever %s, ember %s, %s" % [" ".join(cable["pylons"].map(_cell)),
				_cell(cable["lever"]), _cell(cable["ember"]), cable["to"]])


func _landscape(world: Node, out: PackedStringArray) -> void:
	for l in world.lakes:
		out.append("lake %s" % " ".join(l.map(str)))
	if not world.ski_resort.is_empty():
		out.append("resort %d %d" % [world.ski_resort["x0"], world.ski_resort["gy"]])
	for c in world.cableway.links:
		out.append("links %s, %s" % [_cell(c), " ".join(world.cableway.links[c].map(_cell))])
	for cabin in world.cableway.cabins:
		out.append("cabin %s" % _cell(cabin["a"]))
	# Таблички деревни и пекарни лежат отдельно, в мире Rust они первые в общем списке.
	var signs := [world._village_sign] if world._village_sign != null else []
	signs += world.village_decor.filter(func(n: Node) -> bool: return "notice" in n)
	for sign in signs + world.village_signs:
		out.append("sign %s, %s, %s" % [_cell(world.world_to_cell(sign.position)), sign.title, sign.notice])
	for i in world.sheath.size():
		if world.sheath[i] != 0:
			out.append("back %d %d, %d" % [i % world.W, i / world.W, world.sheath[i]])
	var well: Vector3i = world.village_well
	out.append("well %d %d %d" % [well.x, well.y, well.z])
	for c in world.village_way_trees:
		out.append("way tree %s" % _cell(c))
	for pair in world._village_way_lianas:
		out.append("way liana %d %d" % pair)
	if world.murosaur_rect.size.x > 0:
		out.append("murosaur %s, mark %s" % [_area(world.murosaur_rect), _cell(world.murosaur_mark_at / 16.0)])
	if world.volcano != null:
		out.append("volcano %d %d %d" % [world.volcano.cx, world.volcano.peak, world.volcano.base])
	for c in world.peak_cells:
		out.append("peak %s" % _cell(c))
	for c in world.sand_added:
		out.append("sand %s" % _cell(c))
	out.append("trees %s" % " ".join(world.tree_spots.map(str)))


func _greens(world: Node, out: PackedStringArray) -> void:
	for p in world.plants:
		var ground: Vector2i = world.world_to_cell(p.position + Vector2(0.0, 1.0))
		out.append("plant %s %s%s%s" % [p.kind, _cell(ground), " anchor" if p.no_chop else "",
				" late" if p.late else ""])
	for i in world.lianas.size():
		var l: Vector3i = world.lianas[i]
		var anchor = world._liana_anchor.get(i)
		out.append("liana %d %d, %d, %d" % [l.x, l.y, l.z, -1 if anchor == null else anchor.index])
	var sky: Dictionary = world.sky_cache
	if not sky.is_empty():
		out.append("sky %d %d %d, chest %s, %s, debris %s" % [sky["x0"], sky["x1"], sky["floor_y"],
				_cell(sky["cell"]), sky["name"],
				"%d %d" % [sky["debris_x"], sky["debris_y"]] if sky["debris"] else "нет"])


func _bits(n: float) -> String:
	return str(PackedFloat64Array([n]).to_byte_array().decode_s64(0))


func _area(r: Rect2i) -> String:
	return "%d %d %d %d" % [r.position.x, r.position.y, r.size.x, r.size.y]


func _cell(c: Vector2i) -> String:
	return "%d %d" % [c.x, c.y]
