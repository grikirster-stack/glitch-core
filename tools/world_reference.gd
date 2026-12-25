extends SceneTree
## Эталон ADR-037: мир после рельефа, руин, лагеря и вентиляции — до деревни и озёр.
## Клетки и высоты идут байтами, постройки и лор — строками. Ту же запись собирает
## engine/examples/verify_world.rs из мира Rust и сверяет её целиком.
##
##     python3 -B tools/ci_tool.py res://tools/world_reference.gd --quit-after 2
##     … -- --seeds=1,2,3   — другие миры для проверки у себя

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/world.bin"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write_worlds() else 1)


func _seeds() -> Array:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			return Array(arg.trim_prefix("--seeds=").split(",")).map(func(s: String) -> int: return int(s))
	return SEEDS


func _write_worlds() -> bool:
	var world := root.get_node("World")
	var lore := root.get_node("Lore")
	# Класс Biomes может обратиться к World лишь после автозагрузок.
	var biomes := load("res://scripts/world/biomes.gd")
	world.blind = true
	lore.quiet = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	var count := 0
	for seed_value in _seeds():
		for biome in biomes.ORDER:
			world.biome = biome
			var rng: RandomNumberGenerator = world._generate_terrain(seed_value)
			world._place_stations(rng)
			file.store_64(seed_value)
			file.store_pascal_string(biome)
			for y in world.surface:
				file.store_8(y)
			file.store_buffer(world.tiles)
			file.store_pascal_string("\n".join(_lines(world, lore, rng)))
			count += 1
	var ok := file.get_error() == OK
	file.close()
	print("Миры до деревни — %d в %s" % [count, OUTPUT])
	return ok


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
		var items := PackedStringArray()
		for stack in world.machines[c].slots:
			if not stack.is_empty():
				items.append("%d×%d" % [stack.id, stack.count])
		out.append("chest %s, %s" % [_cell(c), " ".join(items)])
	for c in world.vents:
		out.append("vent %s" % _cell(c))
	out.append("camp %s" % _cell(world.beacon_cell))
	out.append("rng %d" % rng.state)
	return out


func _cell(c: Vector2i) -> String:
	return "%d %d" % [c.x, c.y]
