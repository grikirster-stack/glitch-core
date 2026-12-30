extends "res://tools/load_reference.gd"
## Эталон ADR-037: файл мира, с которым поднимают сервер (`--world=`, scripts/core/save.gd, scripts/world/world_pack.gd).
## Новый мир по файлу; обычный мир, в котором уже жили и строили, а файл с соседом и портом дали ему потом; мир с прежней
## копией файла; и ответы, когда файл живому миру не подходит. А ещё — что о мире и о файле с ошибками читает его автор
## (scripts/world/pack_report.gd). В engine/target/pack.bin — сохранения до и после. То же самое повторяет
## engine/examples/verify_pack.rs.
##
##     python3 -B tools/ci_tool.py res://tools/pack_reference.gd --quit-after 2

const PACK_OUTPUT := "res://engine/target/pack.bin"
const PACKS: Array[String] = ["murgrad", "rubber_forest", "clockwork_yard", "keeper_glade", "kosmosklon", "star_garden"]
const LANDS := [31337, 4242, 12345]
## Карты этих миров сверяем по точкам.
const DRAWN: Array[String] = ["murgrad", "kosmosklon"]
## Яблони, сакуры и пальмы там, где краю они не положены: их посадил автор.
const ORCHARD := '{"format":"glitch-world/1","title":"Снежный сад","lore":{"intro":["Яблоки на снегу!"]},"world":{"biome":"snow","seed":5,"plants":{"density":2,"kinds":["apple","sakura","spruce","bush"]}},"npcs":[{"i":1,"role":"печник"}],"structures":[{"name":"Горка","x":0,"rows":["a"],"legend":{"a":"STONE"}},{"name":"Туча","x":60,"place":"sky","depth":60,"rows":["a"],"legend":{"a":"GLASS"}}],"keeper":{"name":"Мур","x":90,"stock":[["STONE",5]],"sites":[60,120],"palette":["STONE","LOG"],"prompt":"строит горки","port":{"ticket":[]}}}'
## Разделы с ошибками.
const BROKEN: Array[String] = [
	'"world":{"biome":"moon","hills":9,"tunnels":"много","ores":{"coal":-1},"plants":{"kinds":["роза"]},"seed":1.5}',
	'"world":{"sky":{"day":["#FFFFFF","белый"],"dusk":["#FFFFFF","#000000"]}}',
	'"blocks":[{"key":"ice","colors":["#FFFFFF"],"pattern":"клетка","hard":9,"gen":{"where":"луна","chance":1}},{"key":"лёд","colors":["#FFFFFF"]},{"key":"snow","colors":["белый"]}]',
	'"rules":{"gravity":0,"starter_kit":[["ЛАМПА",1],["LAMP"]],"starter_extra":[["custom:ice",1]]}',
	'"recipes":[{"out":"ЛАМПА"},{"out":"LAMP","in":[["ЧУЖОЕ",1]]},{"out":"LAMP"}]',
	'"npcs":[{"i":6},{"i":2,"quests":[["ЧУЖОЕ",1]]}]',
	'"structures":[{"rows":[]},{"name":"Дом","rows":["a?!a"],"legend":{"a":"STONE"}},{"name":"Маяк","rows":["a"],"legend":{"a":"STONE","b":"СЫР","cc":"STONE"},"place":"луна","ball":"СЫР"}]',
	'"structures":[{"name":"Пульт","rows":["abcde"],"legend":{"a":{"item":"CLOCKWORK","state":{"tape":"шаг прыг"}},"b":{"item":"CLOCKWORK","state":{"tape":"повтори 3 шаг"}},"c":{"item":"CLOCKWORK","state":{"want":"ЧУЖОЕ"}},"d":{"item":"EMBER","state":{"kind":"Lamp"}},"e":{"item":"EMBER","state":5}}}]',
	'"structures":[{"name":"Лампы","rows":["%s"],"legend":{"a":{"item":"EMBER"}}}]',
	'"keeper":{"look":[1,2],"at":5}',
	'"keeper":{"name":"Мур","supply":1,"look":[1,2],"at":5,"stock":[["ЧУЖОЕ",1]],"keeps":["Нет такой"],"areas":[{"rect":[1,2]},{"rect":[0,0,0,1]},{"rect":[0,0,100,41]}],"port":{"ticket":5,"where":1},"patches":["сердечко","кит",["........"]],"phrases":{"hello":["Привет, {имя}!"],"bye":["Пока"]}}',
	'"keeper":{"name":"Мур","prompt":5,"site":[99,1],"sites":[100,105,"дом"],"palette":["ВОДА","WATER"],"auto_sites":2}',
	'"keeper":{"name":"Мур","prompt":"","sites":[100,130],"site":5,"palette":["STONE"]}',
	'"cards":[{"name":"Танец"},{"tape":"шаг"},{"name":"Прыжок","tape":"прыг"},{"name":"Сон","tape":""},{"name":"Долго","tape":"%s"}]',
	'"карта":1,"structures":[{"name":"Куб","rows":["a"],"legend":{"a":"STONE"}}],"keeper":{"name":"Мур","keeps":["Куб","Куб"],"library":["Куб"]}',
]

var _pack: GDScript
var _report: GDScript


func _run() -> void:
	_prepare()
	_pack = load("res://scripts/world/world_pack.gd")
	_report = load("res://scripts/world/pack_report.gd")
	var fresh: Array = []
	for pack in PACKS + ["orchard"] as Array[String]:
		var text := _text(pack) if pack != "orchard" else ORCHARD
		var own := int(JSON.parse_string(text).get("world", {}).get("seed", -1))
		for land in [own] if own >= 0 else [31337, 550352164]:
			_found(text, land)
			var case := _look({"pack": pack, "text": text, "seed": land, "named": own})
			case["report"] = _report.stats()
			case["wishes"] = _wishes()
			if pack in DRAWN and fresh.all(func(other: Dictionary) -> bool: return other["pack"] != pack):
				case["map"] = _report.preview().get_data()
			fresh.append(case)
	var checks: Array = []
	for part in BROKEN:
		if part.contains("%s"):
			part = part % ("a".repeat(48) + "\",\"a" if part.contains("EMBER") else "шаг ".repeat(17))
		var text := '{"format":"glitch-world/1","title":"Проба",' + part + "}"
		var found: Dictionary = _pack.parse(text)
		checks.append([text, found["errors"], found["warnings"]])
	var late: Array = []
	for land in LANDS:
		_found("", land)
		_live_in()
		late.append(_give(_text("murgrad"), {"pack": "murgrad"}))
	for pack in PACKS:
		var text := _text(pack)
		_found(_older(text), 31337)
		_live_in()
		late.append(_give(text, {"pack": pack}))
	var answers: Array = []
	for pair in _pairs():
		answers.append([pair[0], pair[1], _pack.upgrade_blocker(pair[0], pair[1])])
	_pack.clear()
	print("Файлы миров: новых миров %d, живых %d, ответов %d, ошибок %d" % [fresh.size(), late.size(), answers.size(),
			checks.size()])
	_finish(PACK_OUTPUT, {"fresh": fresh, "late": late, "answers": answers, "checks": checks})


func _text(pack: String) -> String:
	return FileAccess.get_file_as_string("res://worlds/%s.json" % pack)


## Только что построенный мир. Без файла — обычный луг.
func _found(text: String, land: int) -> void:
	_save.file_pack_wins = false
	var error: String = _pack.apply_text(text)
	if error != "":
		printerr("Файл мира не применился: ", error)
		_broken = true
	_save._clear_world_nodes()
	_world.world_seed = -1
	_world.biome = _pack.biome() if text != "" else "meadow"
	_world.generate(land)
	_game.voyage.reset()
	_game.voyage._recount()
	_game.time_of_day = 0.3
	_game.day_number = 1
	_game.game_time = 40000.0
	_game.flora = []
	_game.waters = []
	_game.waters_key = ""
	_save.title = ""
	_threat.reset()
	load("res://scripts/world/chronicle.gd").reset()


## Что вышло: постройки, клетки, где стоит котолёт и что о мире рассказал автор.
func _look(case: Dictionary) -> Dictionary:
	case["machines"] = _save.gather()["machines"]
	case["tiles"] = _world.tiles.duplicate()
	case["rocket"] = _game.voyage.rocket_cell
	case["told"] = _told()
	return case


## О чём жители просят на двух первых кругах: плоды в просьбах — здешние.
func _wishes() -> Array:
	var village: GDScript = load("res://scripts/world/village.gd")
	var out: Array = []
	for i in _world.village_npcs.size():
		for level in 8:
			var quest: Dictionary = village.quest(i, level)
			out.append([i, level, quest["item"], quest["need"]])
	return out


## Вступление, имена и вид жителей, свои рецепты и журнал.
func _told() -> String:
	var village: GDScript = load("res://scripts/world/village.gd")
	var lore := root.get_node("Lore")
	var out := PackedStringArray([_pack.title()] + _pack.intro())
	for i in _world.village_npcs.size():
		out.append("житель %s, %d" % [village.npc_name(i), _world.village_npcs[i].look])
	for rec: Dictionary in root.get_node("DB").recipes:
		if rec.get("pack", false):
			var parts: Array = rec["in"].keys().map(func(id: int) -> String: return "%d×%d" % [id, rec["in"][id]])
			out.append("рецепт %d×%d: %s" % [rec["out"], rec["amount"], " ".join(parts)])
	for i in lore.chapter_count():
		out.append("глава %s: %s" % [lore.chapter_title(i), lore.chapter(i)])
	return "\n".join(out)


## Котик пожил: правее лагеря стоят его дом, сундук и столб, а земля там перекопана.
func _live_in() -> void:
	var middle: int = _world.W / 2
	for i in 60:
		var x: int = middle + _rng.randi_range(21, 60)
		var top: int = _world._keeper_floor(x)
		match _rng.randi_range(0, 4):
			0, 1:
				_world.set_tile(x, top + 1, IDs.T.AIR)
			2:
				for y in range(top - _rng.randi_range(1, 6), top + 1):
					_world.set_tile(x, y, IDs.T.PLANKS)
			3:
				_machines.place_machine("Chest" if _rng.randi_range(0, 1) == 0 else "Lever", Vector2i(x, top))
			4:
				for y in [top, top + 1]:
					_world.set_tile(x, y, IDs.T.WATER)
	# Котолёт живого мира стоит там, где его построили. А построили его не везде.
	if _rng.randi_range(0, 1) == 0 and _world.port_cell.x < 0:
		_game.voyage.rocket_cell = Vector2i(middle - 30, _world._keeper_floor(middle - 30))
		_game.voyage.rocket_build = 1.0


## Прежняя копия файла: без порта, последняя постройка стоит не там, другие правила и другой запас.
func _older(text: String) -> String:
	var file: Dictionary = JSON.parse_string(text)
	if not file.get("structures", []).is_empty():
		file["structures"][-1]["x"] = float(file["structures"][-1].get("x", 40)) + 9.0
	if file.has("keeper"):
		file["keeper"].erase("port")
		file["keeper"]["stock"] = [["STONE", 5]]
	file["rules"] = {"day_length": 2.0}
	return JSON.stringify(file)


## Сохранить этот мир и поднять его с файлом.
func _give(text: String, case: Dictionary) -> Dictionary:
	case["file"] = _save.encode(_save.gather())
	case["text"] = text
	var fresh: Dictionary = _pack.parse(text)
	_pack.apply(fresh["pack"], text)
	_save.file_pack_wins = true
	if not _open(case["file"]):
		return case
	_game.voyage._recount()
	case["note"] = _save.pack_note
	_save.file_pack_wins = false
	return _look(case)


## Прежний файл и новый: какой из них живому миру не дадут.
func _pairs() -> Array:
	var town := _text("murgrad")
	var pairs: Array = [["", town], [town, _text("kosmosklon")], [_text("kosmosklon"), town], ["", _text("kosmosklon")]]
	for part in [["world", {"seed": 5}], ["world", {"hills": 1.5}], ["world", {"lakes": 0.5}], ["world", {"biome": "snow"}],
			["world", {"weather": "snow"}], ["world", {"plants": {"density": 2.0}}], ["world", {"hills": 1.0}],
			["rules", {"day_length": 3.0}], ["structures", []], ["title", "Другой"]]:
		var file: Dictionary = JSON.parse_string(town)
		file[part[0]] = part[1]
		pairs.append([town, JSON.stringify(file)])
	var file: Dictionary = JSON.parse_string(_text("kosmosklon"))
	file["blocks"][0]["name"] = "Другой блок"
	pairs.append([_text("kosmosklon"), JSON.stringify(file)])
	return pairs
