extends SceneTree
## Сначала выбор наряда работникам в ателье, затем по две записи на кадр:
## Workers.draw_cat с повязкой или без неё и флаг над копилкой FishPail.

const OUTPUT := "res://engine/target/atelier_crew.bin"
const PROFILE := "memory://atelier"
const MEMORY := """
extends RefCounted
static var _text: String = ""

static func _fetch(cfg: ConfigFile, _file: String) -> Error:
	return OK if _text.is_empty() else cfg.parse(_text)

static func _store(cfg: ConfigFile, _file: String) -> Error:
	_text = cfg.encode_to_text()
	return OK
"""
const CLOTH := "44440555" + "11222330" + "067899aa" + "bbccdde0" + "efffff22" + "50000005" + "ffffffff"
const SHINE := [0, 1, 2, 4, 8, 16, 31, 31]
const OWNERS := [0, 0, 42, -1, NetCodec.FAIR_FISHER_UID, NetCodec.FAIR_TRADER_UID, 0, 0,
		0, 42, 0, 42, 42, 0, 42, 42]

var _book: GDScript
var _workers: GDScript
var _avatar: GDScript
var _ninja: GDScript
var _pail: GDScript
var _biomes: Array
var _style: GDScript
var _canvas


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_canvas = recorder.new()
	_biomes = load("res://scripts/world/biomes.gd").ORDER
	_style = load("res://scripts/world/biome_style.gd")
	_book = recorder.open("res://scripts/core/atelier.gd", {
		"extends RefCounted": MEMORY,
		"Profile.fetch(": "_fetch(", "Profile.store(": "_store(",
	})
	_avatar = recorder.open("res://scripts/core/avatar.gd", {
		"Atelier.draw(canvas,": 'lay["book"].draw(canvas,',
	})
	# Подставляем список игроков и разрешение рисунков, не подключаясь к сети.
	# Выбор наряда хозяина и кеш полосок остаются у Workers.
	_workers = recorder.open("res://scripts/world/workers.gd", {
		"extends RefCounted": "extends RefCounted\nstatic var roster: Dictionary = {}",
		"Avatar.draw(canvas,": 'lay["avatar"].draw(canvas,',
		"Net.is_online()": "roster.online", "Net.is_client()": "roster.client",
		"Net.local_profile": "roster.local", "Net.peers": "roster.peers",
		"Net.patterns_on()": "roster.patterns",
	})
	_ninja = recorder.open("res://scripts/entities/ninja_cat.gd")
	_pail = recorder.open("res://scripts/machines/fish_pail.gd", {
		"extends MachineBase": "extends MachineBase\nvar roster: GDScript",
		"Workers.crew_of(self)": "roster.crew_of(self)",
		# Копия не подходит по типу вывеске ярмарки. Саму копилку не рисуем.
		"Game.fair.sites.draw_sign(self)": "pass",
	})
	var heart := Atelier.encode(Atelier.guide_cells(0))
	var star := Atelier.encode(Atelier.guide_cells(1))
	_canvas.out.put_var({"cases": [
		_case({}), _case({"chest": heart, "crew": 3}),
		_case({"outfits": 2, "outfit": 0, "chest": heart, "wardrobe": ["", star], "crew": 2}),
		_case({"outfits": 3, "outfit": 1, "chest": CLOTH, "wardrobe": [star, heart, ""], "crew": 1}),
		_case({"outfits": 3, "crew": -1, "wardrobe": [heart, "broken"]}),
		_case({"outfits": 2, "crew": "1", "chest": star}),
	]})
	var designs := [CLOTH, "6".repeat(56), heart, "4" + "0".repeat(55),
			"0".repeat(25) + "b" + "0".repeat(30), star, ""]
	_canvas.out.put_u16(designs.size() * OWNERS.size() * 2)
	var pail = _pail.new()
	pail.roster = _workers
	for group in designs.size():
		for slot in OWNERS.size():
			# У того же игрока с тем же рисунком меняется набор блестящих ниток.
			var uid: int = OWNERS[slot]
			var online := slot >= 10
			var patterns := slot != 13 and slot != 14
			var code: String = designs[group]
			var shine: int = SHINE[(group + slot) % SHINE.size()]
			var foreign := online and uid == 42
			_profile({"chest": heart if foreign else code, "crew": 1, "shine": 0 if foreign else shine})
			_workers.local_crew = Atelier.runs(_book.crew_cells(PROFILE), 0, _book.read_shine(PROFILE))
			_workers.roster = {"online": online, "client": false, "local": {"uid": 0}, "patterns": patterns,
					"peers": {2: {"uid": 42, "nick": "Ирис", "crew": code, "shine": shine}}}
			var crew: Array = _workers.crew_of({"owner_uid": uid})
			pail.owner_uid = uid
			var flag: Array = pail.flag_runs()
			assert(flag == crew)
			for facing: int in [1, -1]:
				_frame(group * OWNERS.size() + slot, facing, crew, flag, {
					"uid": uid, "online": online, "patterns": patterns,
					"code": code, "shine": shine, "visible": not crew.is_empty(),
				})
	pail.free()
	var ok: bool = _canvas.save(OUTPUT)
	quit(0 if ok else 1)


func _profile(initial: Dictionary) -> void:
	var cfg := ConfigFile.new()
	for key: String in initial:
		cfg.set_value(Atelier.SECTION, key, initial[key])
	_book._store(cfg, PROFILE)


func _case(initial: Dictionary) -> Dictionary:
	_profile(initial)
	var steps: Array = []
	for op: Array in [["open"], ["set", -1], ["next"], ["next"], ["next"], ["next"],
			["set", 9], ["next"], ["set", 1], ["set", 0]]:
		var opened: int = _book.outfits(PROFILE)
		if op[0] == "set":
			_book.set_crew(op[1], PROFILE)
		elif op[0] == "next":
			_book.set_crew(Atelier.next_crew(_book.crew(PROFILE), opened), PROFILE)
		var selected: int = _book.crew(PROFILE)
		var wardrobe: Array = []
		for cells in _book.wardrobe(PROFILE):
			wardrobe.append(Atelier.encode(cells))
		steps.append({"op": op, "crew": selected, "next": Atelier.next_crew(selected, opened),
				"cells": _book.crew_cells(PROFILE), "outfits": opened, "wardrobe": wardrobe})
	return {"initial": initial, "steps": steps}


func _frame(n: int, facing: int, crew: Array, flag: Array, info: Dictionary) -> void:
	# У рабочего места котик стоит, шагает или несёт груз. Дополнительно проверяем
	# границы нагрудника и полотнища в приседе, при поворотах и в позах Avatar.
	var name: int = n % _workers.NAMES.size()
	var breath := n * 0.125
	var speed := 1.0 if n % 2 == 1 else 0.0
	var walk := breath * 12.0 * speed
	var work := n % 4 >= 2
	var air := n % 5 == 2
	var crouch := n % 7 == 4
	var stance := n % 7 if n % 3 == 2 else 0
	var flash: float = [0.0, 0.25, 0.0, 1.0, 0.625, 0.0][n % 6]
	var band := n % 8 if n % 3 != 1 else -1
	info.merge({"name": name, "facing": facing, "walk": walk, "breath": breath,
			"speed": speed, "flash": flash, "air": air, "work": work, "crouch": crouch,
			"stance": stance, "band": band})
	_canvas.out.put_var(info)
	# Раскладка в кеше Avatar доступна только для чтения.
	var lay: Dictionary = _avatar.layout(_workers.look(), facing, walk, breath, speed, air, work, stance).duplicate()
	if crouch:
		_avatar.squash(lay)
	lay["avatar"] = _avatar
	lay["book"] = _book
	_workers.draw_cat(_canvas, lay, name, breath, flash, crew)
	if band >= 0:
		var clan: Dictionary = _style.ninja(_biomes[band])
		_ninja.draw_band(_canvas, lay, clan.get("band", _ninja.BAND), breath)
	_canvas.end_list()
	if not flag.is_empty():
		_pail.draw_flag(_canvas, Vector2.ZERO, flag)
	_canvas.end_list()
