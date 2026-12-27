extends SceneTree
## Эталон ADR-037: что Godot видит в двоичном Variant, в сжатых данных, в файлах миров и в профиле.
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
	_configs()
	_settings()
	_assigns()
	_profiles()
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
	for value: Variant in _samples():
		_case("variant", type_string(typeof(value)), var_to_bytes(value), _text(value))


func _samples() -> Array:
	var ints: Array[int] = [7, -7]
	var by_cell: Dictionary[Vector2i, String] = {Vector2i(3, -4): "клетка"}
	return [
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
	_put(path, file)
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


# ------------------------------------------------------------------ ПРОФИЛЬ

func _configs() -> void:
	var config := ConfigFile.new()
	var samples := _samples()
	for i in samples.size():
		config.set_value("все типы", "v%d" % i, samples[i])
	config.set_value("скобки [внутри]", "ключ = с пробелом", "«да»; \"нет\" \\ \n\tи табуляция")
	config.set_value("", "без раздела", -7)
	config.set_value("числа", "a", 1.0e-7)
	config.set_value("числа", "b", 123456789.125)
	config.set_value("числа", "c", 0.30000000000000004)
	config.set_value("пустой", "k", 1)
	config.set_value("пустой", "k", null)
	var text := config.encode_to_text().to_utf8_buffer()
	_config("все типы", text)
	for cut in range(0, text.size(), 97):
		_config("обрыв на %d" % cut, text.slice(0, cut))
	_config("руками", """; пояснение
extra = 5
[ раздел ] a=1 ; хвост
b = [1, 2,]
c = {"x": Vector2( 1 , 2.5 ), &"y": [ ], }
a = 2
[второй]
пусто=null
d=-inf
e=Array[int]([1, -2])
f="две
строки"
""".to_utf8_buffer())
	_config("не профиль", "GCSV\u0001 = ???".to_utf8_buffer())


func _config(name: String, text: PackedByteArray) -> void:
	var path := TestEnv.file("user://rust.cfg")
	_put(path, text)
	var config := ConfigFile.new()
	var loaded := config.load(path) == OK
	DirAccess.remove_absolute(path)
	var values: Array = []
	for section in config.get_sections():
		for key in config.get_section_keys(section):
			values.append([section, key, config.get_value(section, key)])
	_case("config", name, text, {"loaded": str(loaded), "values": _text(values)})


## Настройки, какими их пишет Godot: ядро прочтёт файл и запишет такой же.
func _settings() -> void:
	for keys: Dictionary in [{}, {"use": 82, "jump": KEY_SHIFT}]:
		var config := ConfigFile.new()
		config.set_value("access", "sound", 2)
		config.set_value("access", "keys", keys)
		config.set_value("view", "zoom", 1.25)
		config.set_value("access", "fatigue", false)
		config.set_value("profile", "nick", "Мур \"Кот\" \\ №7")
		_case("settings", "клавиши %s" % keys, config.encode_to_text().to_utf8_buffer(), null)


func _profiles() -> void:
	var profile: GDScript = load("res://scripts/core/profile.gd")
	var path := TestEnv.file("user://rust.cfg")
	DirAccess.remove_absolute(path)
	_profile("пустой", profile, PackedByteArray())
	# Файл, каким его пишет сама игра.
	var hero: RefCounted = profile.load_or_create(path)
	hero.nick = "Мурзик 7"
	hero.look = 0x1347
	hero.recent_ips = PackedStringArray(["10.0.0.7", "192.168.1.5:24643"])
	hero.less_glitch = true
	hero.campaign_done = PackedStringArray(["shaft", "city"])
	hero.save_to(path)
	profile.write_sound(1, path)
	profile.write_language("pt_BR", path)
	profile.write_zoom(1.25, path)
	profile.write_ui_scale(1.1, path)
	profile.write_hotbar(7, path)
	profile.write_shop(1234, PackedStringArray(["1:3", "2:4"]), path)
	profile.write_skills(0x123456789, path)
	profile.write_best_stars("shaft", 2, path)
	profile.write_best_stars("city", 3, path)
	profile.write_jump_best(77, path)
	profile.write_colors_seen(0b1011010, path)
	profile.write_flag("brews", "snow", path)
	profile.write_flag("brews", "hell", path)
	profile.write_flag("birds", "meadow", path)
	profile.write_flag("birds", "forest", path)
	profile.write_fatigue(false, path)
	profile.write_auto_step(false, path)
	profile.write_wheel_zoom(true, path)
	profile.write_color_marks(true, path)
	profile.write_playtest(true, path)
	profile.write_schemes([{"name": "Двор", "cells": [[Vector2i(1, 2), "Lever"]]}], path)
	profile.write_muted({"cat-0a1b2c": "Tom"}, path)
	profile.credit_fish(3, "fish", "dawn_31337_0", 7, path)
	var full := FileAccess.get_file_as_bytes(path)
	DirAccess.remove_absolute(path)
	_profile("полный", profile, full)
	for cut in range(20, full.size(), 61):
		_profile("обрыв на %d" % cut, profile, full.slice(0, cut))
	_profile("до котиков", profile, """[profile]
uid=-9223372036854775807
nick="Аня"
look=291
[campaign]
done=["shaft", 5, "shaft"]
""".to_utf8_buffer())
	_profile("чужие типы", profile, """[profile]
uid="строка"
look=2.5
cats=1
[net]
recent_ips=["1", 2, "3", "4", "5", "6", "7", "8", "9", "10"]
port=99999
[access]
less_glitch=1
ui_scale=-1.5
hotbar=-3
sound=9
fatigue="нет"
[ui]
language="слишком длинный"
[view]
zoom=3
[wallet]
fish=-5
[shop]
owned=["1:1", 7, "1:1", "2:2"]
[campaign]
stars={"a": 7, 3: 1, "b": "x", "c": -1}
[play]
trampoline_best=5000
colors_seen=2.0
[brews]
snow=1
hell=0
bones=0.5
moon=true
[birds]
city=2
mountains=false
sun=true
""".to_utf8_buffer())
	# Свои клавиши: переставили, поменяли местами, заняли чужую, запретную и не числом.
	for keys: String in ['{"use": 82, "bag": 66}', '{"jump": 4194325, "run": 32, "left": 81, "pulse": 65}',
			'{"use": 81}', '{"use": 4194305, "take": 90}', '{"use": "R", 5: 82, "нет": 82}', "[82]", "7"]:
		_profile("клавиши " + keys, profile, ("[access]\nkeys=%s\n" % keys).to_utf8_buffer())


## Поля профиля по словам игры. Готовый файл читают и отдельные Profile.read_*, а
## испорченный — только load_or_create: он берёт уцелевшие поля и записывает файл заново.
func _profile(name: String, profile: GDScript, text: PackedByteArray) -> void:
	var path := TestEnv.file("user://rust.cfg")
	_put(path, text)
	var config := ConfigFile.new()
	var loaded := config.load(path) == OK
	var expect := {}
	if loaded:
		expect["settings"] = _text([profile.read_sound(path), profile.read_fatigue(path),
				profile.read_auto_step(path), profile.read_wheel_zoom(path), profile.read_color_marks(path),
				profile.read_playtest(path), profile.read_language(path), profile.read_zoom(path)])
		expect["progress"] = _text([profile.read_fish(path), profile.read_skills(path),
				Array(profile.read_owned(path)), profile.read_stars(path), profile.read_jump_best(path),
				profile.read_colors_seen(path), _lands(profile, "brews", path), _lands(profile, "birds", path), _paid(config)])
		expect["keys"] = _text(_keys(path))
	var saved_uid: Variant = config.get_value("profile", "uid", 0)
	var hero: RefCounted = profile.load_or_create(path)
	DirAccess.remove_absolute(path)
	expect["hero"] = _text([hero.uid if saved_uid is int and saved_uid != 0 else 0, hero.nick, hero.look, Array(hero.recent_ips),
			hero.port, hero.less_glitch, hero.ui_scale, hero.hotbar, Array(hero.campaign_done)])
	_case("profile", name, text, expect)


## Раскладка клавиш: где каждое действие и что значит каждая буква, пробел и Shift.
func _keys(path: String) -> Array:
	var keys: GDScript = load("res://scripts/core/key_map.gd")
	keys.load_from(path)
	var out: Array = []
	for i in keys.CODES.size():
		out.append(keys.key_of(i))
	for code: int in range(KEY_A, KEY_Z + 1) + [KEY_SPACE, KEY_SHIFT]:
		out.append(keys.logical(code))
	keys.reset()
	return out


## Клавиши переставляют подряд, как на экране «Клавиши»: что ответил KeyMap, где теперь каждое
## действие и что уйдёт в профиль.
func _assigns() -> void:
	var keys: GDScript = load("res://scripts/core/key_map.gd")
	var path := TestEnv.file("user://rust.cfg")
	var codes: Array = range(KEY_A, KEY_Z + 1) + [KEY_SPACE, KEY_SHIFT, KEY_ESCAPE, KEY_TAB, KEY_1]
	var rng := RandomNumberGenerator.new()
	for seed: int in [31337, 4242, 12345]:
		rng.seed = seed
		keys.reset()
		var moves := PackedByteArray()
		var steps := PackedStringArray()
		for i in 80:
			var action := rng.randi_range(0, keys.CODES.size() - 1)
			var code: int = codes[rng.randi_range(0, codes.size() - 1)]
			var answer: Dictionary = keys.assign(action, code)
			moves.append_array([_byte(keys.CODES[action]), _byte(code)])
			var other: int = answer["swapped"]
			steps.append("%s %d %s" % [answer["ok"], _byte(keys.CODES[other]) if other >= 0 else 0,
					range(keys.CODES.size()).map(func(k: int) -> int: return _byte(keys.key_of(k)))])
		keys.save_to(path)
		var config := ConfigFile.new()
		config.load(path)
		DirAccess.remove_absolute(path)
		_case("assign", "сид %d" % seed, moves,
				{"steps": "\n".join(steps), "saved": _text(config.get_value("access", "keys"))})
	keys.reset()


## Клавиша байтом, как её знает ядро.
func _byte(code: int) -> int:
	return {KEY_SHIFT: 0x10, KEY_ESCAPE: 0x1B, KEY_TAB: 9}.get(code, code)


## Расписки за рыбок.
func _paid(config: ConfigFile) -> Dictionary:
	var out := {}
	for key in config.get_section_keys("paid") if config.has_section("paid") else PackedStringArray():
		out[key] = config.get_value("paid", key)
	return out


## Книга рецептов и птичий альбом маской краёв, как RecipeAlbum.mask.
func _lands(profile: GDScript, section: String, path: String) -> int:
	var mask := 0
	var lands: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in lands.size():
		mask |= int(profile.read_flag(section, lands[i], path)) << i
	return mask


func _put(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
