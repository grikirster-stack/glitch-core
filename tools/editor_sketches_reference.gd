extends SceneTree
## Альбом мастерской (ADR-037). Rust получает те же байты ConfigFile, которые
## прочитал Sketches._read, и весь результат чтения, включая слои после распаковки.

const OUTPUT := "res://engine/target/editor_sketches.bin"
const CONFIG := "res://engine/target/editor_sketches_%d.cfg"

var _sketches: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_sketches = load("res://scripts/core/sketches.gd")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var cases := {
		"empty": [],
		"wrong_type": {"id": 1},
		"workshop": [_workshop(), _one(7), _one(42)],
		"invalid": _invalid(),
		"layers": [_large()],
		"limit": _over_limit(),
	}
	var rows: Array = []
	for label: String in cases:
		var path := CONFIG % rows.size()
		var cfg := ConfigFile.new()
		cfg.set_value("sketches", "list", cases[label])
		if cfg.save(path) != OK:
			printerr("Не удалось записать ", path)
			quit(1)
			return
		var data := FileAccess.get_file_as_bytes(path)
		if data.is_empty():
			printerr("Не удалось прочитать ", path)
			quit(1)
			return
		rows.append({"name": label, "config": data, "album": _sketches._read(path)})
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(rows))
	var ok := file.get_error() == OK
	file.close()
	print("Наброски редактора — %d альбомов в %s" % [rows.size(), OUTPUT])
	quit(0 if ok else 1)


func _one(id: int) -> Dictionary:
	return _sketches.pack({"id": id, "title": "Камень %d" % id, "w": 1, "h": 1,
			"tiles": PackedByteArray([IDs.T.STONE]), "fluid": PackedByteArray([0]),
			"sheath": PackedByteArray([2]), "machines": [], "plants": []})


func _workshop() -> Dictionary:
	var tiles := PackedByteArray()
	var fluid := PackedByteArray()
	var sheath := PackedByteArray()
	tiles.resize(60)
	fluid.resize(60)
	sheath.resize(60)
	for x in 12:
		tiles[48 + x] = IDs.T.GRASS
		sheath[36 + x] = x % 4
	tiles[40] = IDs.T.WATER
	fluid[40] = 8
	tiles[41] = 255   # незнакомый блок станет воздухом
	var chest := {"kind": "Chest", "cell": Vector2i(1, 3), "dir": 2, "progress": 0.25,
			"slots": [[IDs.I.STONE, 12], [IDs.I.SEED_APPLE, 3, 73]], "garden_crop": {1: 2},
			"permanent": true, "kept": true, "turn_free": true, "worker": 4, "carrier": 5,
			"seller": 6, "by": 7, "raid_stopped": true, "bird_splash": 2}
	return _sketches.pack({
		"id": 42, "title": "  Дача\t«У ёлки»  \r\n Канатка до самой вершины горы  ",
		"made": 1800000123, "w": 12, "h": 5, "tiles": tiles, "fluid": fluid, "sheath": sheath,
		"machines": [chest, {"kind": "Pylon", "cell": Vector2i(0, 0)},
			{"kind": "Pylon", "cell": Vector2i(11, 1)},
			{"kind": "WormFeeder", "cell": Vector2i(2, 3), "src": [1, 3, 4]},
			{"kind": "Clockwork", "cell": Vector2i(3, 3), "hold_from": Vector2i(1, 3)},
			{"kind": "Lamp", "cell": Vector2i(12, 0)}, {"kind": "Lamp", "cell": Vector2i(0, -1)},
			{"kind": "Lamp", "cell": [2, 1]}, {"cell": Vector2i.ZERO}, false],
		"ropes": [[0, 0, 11, 1], [1, 1], [0, 0, 12, 1], [0, 5, 1, 2], false],
		"cabins": [[11, 1], [-1, 0], [1, 5], [1, 2, 3]],
		"plants": [[7, 4, "apple", 31337, "Длинная подпись садовника Василия"],
			[9, 4, "wheat"], [11, 5, "spruce", 21], [1, 2, "cow"], [0, 0, "unknown"], [2], false],
	})


func _invalid() -> Array:
	# Неверные записи не занимают номер. Старый формат без версии и подписи читается.
	var old := _one(7)
	for key in ["v", "made", "title", "plants", "machines"]:
		old.erase(key)
	var list := [false, {}, _one(0), _one(-1)]
	for patch in [{"w": 0}, {"h": -1}, {"w": 12001}, {"v": 2}, {"v": "2"}, {"tiles": 3},
			{"fluid": []}, {"sheath": false}, {"w": 2}]:
		list.append(_one(7).merged(patch, true))
	list.append(old)
	list.append(_one(7))
	list.append(_one(19).merged({"title": "  \t ", "machines": 0, "plants": {}, "ropes": 1}, true))
	list.append(_one(20).merged({"id": "20", "made": " 123 ", "w": "1", "h": "1.0",
			"plants": [["0", "1", "apple", "73"]], "cabins": [["0", "0"]]}, true))
	return list


func _large() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var tiles := PackedByteArray()
	var fluid := PackedByteArray()
	var sheath := PackedByteArray()
	tiles.resize(12000)
	fluid.resize(12000)
	sheath.resize(12000)
	for i in tiles.size():
		tiles[i] = i % IDs.TILE_COUNT
		fluid[i] = rng.randi_range(0, 255)
	sheath.fill(3)
	return _sketches.pack({"id": 2147483647, "title": "Большой холст", "w": 120, "h": 100,
			"tiles": tiles, "fluid": fluid, "sheath": sheath, "machines": [], "plants": []})


func _over_limit() -> Array:
	var list := [_one(9), _one(9), _one(0)]
	for i in 43:
		list.append(_one(100 - i))
	return list
