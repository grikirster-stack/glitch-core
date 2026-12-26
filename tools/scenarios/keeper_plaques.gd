extends ScenarioBase
## Таблички помощников (docs/adr/0009-living-universe.md, § 9 и К6, § 24): кто помогал соседу
## блоками, пока он строил, — их ники на табличке готовой постройки. Мир — «Резиновый лес»
## (worlds/rubber_forest.json): у его соседа есть библиотека «на вырост» и площадки для своих построек.
##  * постройка библиотеки готова — на табличке ники помощников этой стройки: больше всех первым,
##    при равенстве по алфавиту, не больше трёх; взятое назад — не помощь; счёт стройки начинается
##    заново;
##  * помощь, пока он не строит (чинит, отдыхает), на табличку не идёт; без помощников таблички нет;
##  * своя постройка на площадке готова — табличка в записи площадки; пока строит — таблички нет;
##  * где табличка: на стене постройки слева внизу, над нижним рядом, — у построек библиотеки там,
##    где их поставил мир; строка «Помогали строить: Кира, Тим, Мурка»;
##  * сохранение помнит таблички и счёт недостроенной стройки; клиенту запись идёт без счёта
##    стройки; кривые ники из записи — через фильтр имён, повторы и пустые мимо;
##  * чужой сервер, другой сид: деревня вплотную к постройкам мира — соседу всё равно есть где встать.

const FILE: String = "res://worlds/rubber_forest.json"

var _seed0: int = 0
var _post: KeeperPost = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var day0: int = Game.day_number
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("файл мира «Резиновый лес» с соседом и библиотекой применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper()
			and not (WorldPack.keeper().get("library", []) as Array).is_empty())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null:
		ok("табличка соседа стоит", false)
	else:
		_library()
		_own()
		_saving()
	_tight()
	WorldPack.clear()
	_make()
	Game.day_number = day0
	Chronicle.reset()
	ok("файл мира снят — обычный мир, соседа нет", not WorldPack.active() and World.keeper_post() == null)
	player.invuln = 0.0
	finish()


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


## Прямоугольник постройки файла мира с именем nm (Rect2i() — не встала).
func _structure_rect(nm: String) -> Rect2i:
	var defs: Array = WorldPack.data["structures"]
	for k in mini(defs.size(), World.pack_structures.size()):
		if String(defs[k]["name"]) == nm and bool(World.pack_structures[k]["ok"]):
			return World.pack_structures[k]["rect"]
	return Rect2i()


## Сид, на котором деревня стоит вплотную к постройкам «Резинового леса»: ближайшее свободное место — в 94
## клетках от задуманного, а сосед искал в пределах 80 и молча оставлял мир без хранителя.
func _tight() -> void:
	regen_world(777)
	var post: KeeperPost = World.keeper_post()
	var want: int = World.W / 2 + int(WorldPack.keeper()["x"])
	ok("деревня вплотную к постройкам — сосед встал дальше, а не остался без места", post != null
			and absi(post.cell.x - want) > 80 and World.machines.get(post.cell + Vector2i.RIGHT) is Chest,
			str(post.cell - Vector2i(want, 0)) if post != null else "места нет")


# ------------------------------------------------------------------ БИБЛИОТЕКА

func _library() -> void:
	var lib: Array = WorldPack.keeper()["library"]
	_post.plaques = {}
	_post._build_help = {}
	_post.lib_n = 1
	_post.lib_busy = true
	ok("сосед строит первую постройку библиотеки — «%s»" % String(lib[0]), _post.thing_name() == String(lib[0]))
	for e in [["Кира", 10], ["Тим", 4], ["Мурка", 2], ["Лапа", 1], ["Тим", -1]]:
		_post._note_help(String(e[0]), int(e[1]))
	ok("помощь за стройку копится: взятое назад — не помощь", _post._build_help == {"Кира": 10, "Тим": 3, "Мурка": 2, "Лапа": 1},
			str(_post._build_help))
	_post._library_step()
	var names: Array = _post.plaques.get(String(lib[0]), [])
	ok("постройка готова — на её табличке три помощника: больше всех первым; счёт стройки заново",
			not _post.lib_busy and names == ["Кира", "Тим", "Мурка"] and _post._build_help.is_empty(), str(names))
	_post._note_help("Рыжик", 5)
	ok("помощь, пока он не строит, на табличку не идёт", _post._build_help.is_empty() and not _post.head_busy())
	var rect: Rect2i = _structure_rect(String(lib[0]))
	var spots: Array = _post.plaque_spots()
	var at: Vector2 = Vector2(float(rect.position.x * World.TILE) + 2.0, float((rect.end.y - 1) * World.TILE) - 2.0)
	ok("табличка — на стене постройки слева внизу, где её поставил мир; строка «Помогали строить: Кира, Тим, Мурка»",
			rect.size.x > 0 and spots.size() == 1 and (spots[0][0] as Vector2).is_equal_approx(at)
			and String(spots[0][1]) == "Помогали строить: Кира, Тим, Мурка",
			"%s, постройка %s" % [str(spots), str(rect)])
	# Вторая постройка — без помощников: таблички у неё нет.
	_post.lib_n = 2
	_post.lib_busy = true
	_post._library_step()
	ok("вторую постройку сосед сложил сам — таблички у неё нет", not _post.plaques.has(String(lib[1]))
			and _post.plaques.size() == 1 and _post.plaque_spots().size() == 1)
	ok("ники одинаковой помощи — по алфавиту", _check_tie())


## Равная помощь: порядок по алфавиту, а не по тому, кто положил первым.
func _check_tie() -> bool:
	_post._build_help = {"Тим": 4, "Аня": 4, "Боря": 4, "Яна": 4}
	return _post._plaque_names() == ["Аня", "Боря", "Тим"] and _post._build_help.is_empty()


# ------------------------------------------------------------------ СВОЯ ПОСТРОЙКА

func _own() -> void:
	var sites: Array = WorldPack.keeper().get("sites", [])
	var rect: Rect2i = Rect2i(Vector2i(_post.cell.x + 20, _post.cell.y - 6), Vector2i(6, 5))
	_post.works = {0: {"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y], "fill": [], "name": "",
			"rows": ["111111"], "legend": {}, "n": 1, "busy": true}}
	_post._build_help = {}
	_post._note_help("Тим", 7)
	_post._note_help("Кира", 2)
	var while_busy: int = _post.plaque_spots().size()
	_post._work_done(0)
	var w: Dictionary = _post.works[0]
	var spots: Array = _post.plaque_spots()
	var found: bool = false
	for s in spots:
		found = found or ((s[0] as Vector2).is_equal_approx(KeeperPost._plaque_at(rect)) and String(s[1]) == "Помогали строить: Тим, Кира")
	ok("своя постройка на площадке готова — табличка в записи площадки; пока строил, её не было",
			not sites.is_empty() and while_busy == 1 and not bool(w["busy"]) and w.get("helpers", []) == ["Тим", "Кира"]
			and spots.size() == 2 and found, str(spots))


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	_post._build_help = {"Мурка": 3}
	var d: Dictionary = _post.save_state()
	var client: Dictionary = MachineBase.for_client(d.duplicate(true))
	var works: Dictionary = (d.get("head", {}) as Dictionary).get("works", {})
	ok("в сохранении — таблички и счёт недостроенной стройки; клиенту — таблички без счёта",
			d.has("plaques") and d.get("bhelp", {}) == {"Мурка": 3} and client.has("plaques") and not client.has("bhelp")
			and (works.get("0", {}) as Dictionary).get("helpers", []) == ["Тим", "Кира"], str(d.get("plaques")))
	var plaques0: Dictionary = _post.plaques.duplicate(true)
	_post.plaques = {}
	_post.works = {}
	_post._build_help = {}
	_post.load_state(d)
	ok("загрузка вернула таблички, табличку своей постройки и счёт стройки", _post.plaques == plaques0
			and (_post.works.get(0, {}) as Dictionary).get("helpers", []) == ["Тим", "Кира"]
			and _post._build_help == {"Мурка": 3} and _post.plaque_spots().size() == 2)
	var lib0: String = String(WorldPack.keeper()["library"][0])
	var dirty: Dictionary = d.duplicate(true)
	dirty["plaques"] = {lib0: ["", 5, "Кира", "Кира", "Тим", "Мурка", "Лапа"], "": ["Кира"], "x": "не список"}
	dirty["bhelp"] = {"": 4, "Тим": -2, "Кира": 2}
	_post.load_state(dirty)
	ok("кривая запись: пустые ники, повторы и не строки мимо, ников не больше трёх; кривой счёт — без мусора",
			_post.plaques == {lib0: ["Кира", "Тим", "Мурка"]} and _post._build_help == {"Кира": 2}, str(_post.plaques))
	_post.plaques = {}
	_post.works = {}
	_post._build_help = {}
