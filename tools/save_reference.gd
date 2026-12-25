extends SceneTree
## Эталон ADR-037: что Godot видит в двоичном Variant, в сжатых данных и в файлах миров.
## Выгрузку читает engine/examples/verify_save.rs. Клиенту этот файл не нужен.

const OUTPUT := "res://engine/target/save.bin"
const FIXTURES := "res://tools/fixtures/saves/"

var _cases: Array = []
var _save: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Save обращается к автозагрузкам: в режиме --script они есть только сейчас.
	_save = load("res://scripts/core/save.gd")
	_values()
	_packed()
	_worlds()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_cases))
	var ok := file.get_error() == OK
	file.close()
	print("Старые сохранения — %d проверок в %s" % [_cases.size(), OUTPUT])
	quit(0 if ok else 1)


func _case(kind: String, name: String, input: PackedByteArray, expect: Variant) -> void:
	_cases.append({"kind": kind, "name": name, "input": input, "expect": expect})


# ------------------------------------------------------------------ ЗНАЧЕНИЯ

func _values() -> void:
	var ints: Array[int] = [7, -7]
	var by_cell: Dictionary[Vector2i, String] = {Vector2i(3, -4): "клетка"}
	var samples: Array = [
		null, true, false, 0, -1, 2147483647, -2147483648, 2147483648, -9223372036854775807,
		0.0, -0.0, 0.5, 0.1, -1.0e300, INF, NAN, "", "котик", "кот\nи 🐟 «рыбка»", "абвг",
		Vector2(1.5, -2.25), Vector2i(-3, 40000), Rect2(1.5, 2.5, 3.5, 4.5), Rect2i(-1, 2, 3, 4),
		Vector3i(1, -2, 3), Color(0.25, 0.5, 0.75, 1.0), &"имя", [], {}, ints, by_cell,
		PackedByteArray([1, 2, 255]), PackedByteArray(), PackedInt32Array([-1, 0, 2147483647]),
		PackedInt64Array([-1, 9000000000]), PackedFloat32Array([0.5, -0.1]),
		PackedFloat64Array([0.1, -1.0e300]), PackedStringArray(["", "а", "рыбка", "🐟"]),
		PackedVector2Array([Vector2(1.5, 2.5), Vector2(-3.5, 0.0)]),
		PackedColorArray([Color.RED, Color(0.1, 0.2, 0.3, 0.4)]),
		{"вложено": [{1: [&"ключ", 2.5]}, null], Vector2i(1, 2): {true: "да"}, &"имя": 1},
	]
	for value: Variant in samples:
		_case("variant", type_string(typeof(value)), var_to_bytes(value), _text(value))


## Одно и то же значение Godot и Rust печатают независимо. Вещественные — битами.
func _text(value: Variant) -> String:
	match typeof(value):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if value else "false"
		TYPE_INT:
			return str(value)
		TYPE_FLOAT:
			return "f64 " + _bits(value)
		TYPE_STRING:
			return "\"%s\"" % value
		TYPE_STRING_NAME:
			return "&\"%s\"" % value
		TYPE_VECTOR2:
			return "Vector2(%s)" % _floats([value.x, value.y])
		TYPE_VECTOR2I:
			return "Vector2i(%d, %d)" % [value.x, value.y]
		TYPE_RECT2:
			return "Rect2(%s)" % _floats([value.position.x, value.position.y, value.size.x, value.size.y])
		TYPE_RECT2I:
			return "Rect2i(%d, %d, %d, %d)" % [value.position.x, value.position.y, value.size.x, value.size.y]
		TYPE_VECTOR3I:
			return "Vector3i(%d, %d, %d)" % [value.x, value.y, value.z]
		TYPE_COLOR:
			return "Color(%s)" % _floats([value.r, value.g, value.b, value.a])
		TYPE_DICTIONARY:
			var fields := PackedStringArray()
			for key: Variant in value:
				fields.append("%s: %s" % [_text(key), _text(value[key])])
			return "{%s}" % ", ".join(fields)
		TYPE_PACKED_BYTE_ARRAY:
			return "байты " + (value as PackedByteArray).hex_encode()
		TYPE_PACKED_FLOAT32_ARRAY:
			return "f32[%s]" % _floats(value)
	var items := PackedStringArray()
	for item: Variant in value:
		items.append(_text(item))
	return "%s[%s]" % [type_string(typeof(value)), ", ".join(items)]


func _bits(value: float) -> String:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, value)
	return bytes.hex_encode()


func _floats(values: Variant) -> String:
	var out := PackedStringArray()
	for value: float in values:
		var bytes := PackedByteArray()
		bytes.resize(4)
		bytes.encode_float(0, value)
		out.append(bytes.hex_encode())
	return ", ".join(out)


# ------------------------------------------------------------------ СЖАТИЕ

func _packed() -> void:
	var code := PackedByteArray()
	for path in ["autoload/world", "entities/player", "ui/hud", "autoload/db", "ui/main_menu", "autoload/game"]:
		code.append_array(FileAccess.get_file_as_bytes("res://scripts/%s.gd" % path))
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var noise := PackedInt32Array()
	var skewed := PackedByteArray()
	for i in 60000:
		noise.append(rng.randi())
		skewed.append(int(absf(rng.randfn(0.0, 6.0))))
	var zeros := PackedByteArray()
	zeros.resize(300000)
	# Два с лишним мегабайта кода не помещаются в окно, остальное — разные виды блоков.
	_zip("код игры", code)
	_zip("шум", noise.to_byte_array())
	_zip("перекос", skewed)
	_zip("нули", zeros)
	_zip("шум и нули", noise.to_byte_array() + zeros + skewed)
	# Границы, на которых меняется запись длины в заголовке и число блоков.
	for size in [1, 2, 3, 5, 8, 13, 32, 63, 64, 100, 255, 256, 257, 1023, 1024, 65791, 65792, 131071, 131072, 131073]:
		_zip("код, %d байт" % size, code.slice(1000, 1000 + size))


func _zip(name: String, raw: PackedByteArray) -> void:
	_case("zstd", name, raw.compress(FileAccess.COMPRESSION_ZSTD), raw)


# ------------------------------------------------------------------ МИРЫ

func _worlds() -> void:
	var file := PackedByteArray()
	for name in DirAccess.get_files_at(FIXTURES):
		if name.ends_with(".sav"):
			file = FileAccess.get_file_as_bytes(FIXTURES + name)
			_world(name, file)
	var data: Dictionary = _save.decode(file)
	data["title"] = "  Мой\t замок\n у самого-самого синего озера "
	data["biome"] = "snow"
	data["seed"] = -4242
	data["voyage"] = {"home_seed": 31337}
	data["session"] = {"name": "Двор", "max": 4}
	data["players"] = {4242424242424242: {"nick": "Мурзик"}, 7: {"nick": "Tom"}, 8: {}}
	(data["game"] as Dictionary).merge({"day_number": 12, "creative": true, "offline_friend_map": true,
			"daily_key": "2026-12-25", "daily_done": true}, true)
	var online: PackedByteArray = _save.encode(data)
	_world("сетевая игра в снегах", online)

	_world("пустой файл", PackedByteArray())
	_world("чужой файл", "PNG и что-то ещё в том же духе".to_utf8_buffer())
	_world("обрезанный заголовок", file.slice(0, 11))
	_world("обрезанный мир", file.slice(0, file.size() / 2))
	_world("лишний байт", file + PackedByteArray([0]))
	var newer: PackedByteArray = file.duplicate()
	newer.encode_u32(4, 4)
	_world("новее игры", newer)
	var size: PackedByteArray = file.duplicate()
	size.encode_u32(8, file.decode_u32(8) + 1)
	_world("не тот размер", size)
	(data["world"] as Dictionary)["w"] = 320
	_world("карта другой ширины", _save.encode(data))
	(data["world"] as Dictionary).merge({"w": 640, "fluid": PackedByteArray([1])}, true)
	_world("без воды", _save.encode(data))
	data.erase("version")
	_world("без версии", _save.encode(data))

	var bundle: PackedByteArray = _save.pack_bundle("Для друга", online, {"snow": file, "hell": online, "луна": file}, {"at": 5})
	_bundle("мир и два края", bundle)
	_bundle("обрезанный", bundle.slice(0, 100))
	_bundle("не файл мира", file)
	newer = bundle.duplicate()
	newer.encode_u32(4, 2)
	_bundle("новее игры", newer)


## Мир по словам игры: почему не открывается, что покажет меню и всё содержимое.
func _world(name: String, file: PackedByteArray) -> void:
	var path: String = _save.path_for("rust")
	var out := FileAccess.open(path, FileAccess.WRITE)
	out.store_buffer(file)
	out.close()
	var info: Dictionary = _save.slot_info("rust")
	_save.remove("rust")
	for own in ["slot", "time", "ok", "error", "net", "players"]:
		info.erase(own)
	info["nicks"] = Array(info["nicks"])
	_case("world", name, file, {
		"error": _save.world_error(file),
		"info": _text(info),
		"data": _text(_save.decode(file)),
	})


func _bundle(name: String, file: PackedByteArray) -> void:
	var body: Dictionary = _save.unpack_bundle(file)
	_case("bundle", name, file, {
		"error": String(body.get("error", "")),
		"body": _text([body.get("title"), body.get("main"), body.get("parks")]),
	})
