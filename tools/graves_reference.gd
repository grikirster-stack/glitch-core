extends "res://tools/load_reference.gd"
## Эталон ADR-037: могилки. В каждом краю котики гибнут где придётся и от чего придётся. Под их
## могилками роют ямы, в них ставят блоки, их носят на другое место и украшают цветами. Часть
## могилок приходит из файла — среди них повисшие в воздухе и записи с мусором.
## В engine/target/graves.bin — миры и что в них было, следом рисунки могилок, какие только
## бывают, и надписи на них. То же самое повторяет engine/examples/verify_graves.rs.
##
##     python3 -B tools/ci_tool.py res://tools/graves_reference.gd --quit-after 2

const GRAVES_OUTPUT := "res://engine/target/graves.bin"
const WORLDS := 16
const DEEDS := 120
const PICTURES := 2000
## Отчего котик гибнет: по порядку `Hurt` ядра, первое — неизвестно отчего.
const HURTS: Array[String] = ["", "fall", "lava", "drown", "shadow"]
## Что бывает в испорченном или чужом файле.
const SCRAPS := [["x", -1], ["y", 500], ["x", "5"], ["kind", "castle"], ["nick", 7], ["day", 3.0], ["day", -4], ["life", 0],
	["life", 19], ["coat", 99], ["coat", -3], ["flowers", 50], ["flowers", -1], ["cause", "упал с неба в кусты"],
	["nick", "Мурзик Полосатый Третий, хозяин крыш"], ["depth", -7], ["depth", 2.5]]

var _graves: GDScript
var _lands: Array
## Чей ник сейчас у котика: номер в NICKS.
var _who := 0


func _run() -> void:
	_prepare()
	_graves = load("res://scripts/world/graves.gd")
	_lands = load("res://scripts/world/biomes.gd").ORDER
	# Котик без ника — «Игрок», как в новом профиле. Язык компьютера тут ни при чём.
	root.get_node("Net").local_profile["nick"] = "Игрок"
	_watch()
	var canvas = load("res://engine/tools/draw_recorder.gd").new()
	canvas.out.put_u8(WORLDS)
	for i in WORLDS:
		var world := _graveyard(i)
		if world.is_empty():
			return
		canvas.out.put_var(world)
	_pictures(canvas)
	print("Могилки — %d миров по %d случаев и %d рисунков" % [WORLDS, DEEDS, PICTURES])
	quit(0 if canvas.save(GRAVES_OUTPUT) else 1)


## Пыль из-под упавшей могилки игра считает, только пока на неё смотрят. Пусть смотрят всегда.
func _watch() -> void:
	var script: GDScript = load("res://scripts/entities/grave.gd")
	var reach := "distance_to(global_position) < 900.0"
	if not script.source_code.contains(reach):
		printerr("Могилка теперь по-другому узнаёт, что на неё смотрят")
		quit(1)
	script.source_code = script.source_code.replace(reach, "distance_to(global_position) < INF")
	script.reload()


# ------------------------------------------------------------------ МИР

func _graveyard(number: int) -> Dictionary:
	_rng.seed = 5000 + number
	_save._clear_world_nodes()
	_world.biome = _lands[number % _lands.size()]
	_world.generate(SEEDS[number % SEEDS.size()])
	_game.voyage.reset()
	_terrain()
	for i in 20:
		_who = i
		_perish()
	var data: Dictionary = _save.gather()
	data["world"]["graves"].append_array(_scraps())
	var file: PackedByteArray = _save.encode(data)
	if not _open(file):
		return {}
	_who = number
	var world := _dress(_who)
	world["file"] = file
	world["skills"] = Skills.pack(_hero.skills)
	world["graves"] = _all_graves()
	world["saved"] = _world._graves_to_save()
	world["deeds"] = range(DEEDS).map(func(_i: int) -> Dictionary: return _deed())
	return world


## Записи, которых сама игра не напишет. Половина тех, что она примет, висит в воздухе.
func _scraps() -> Array:
	var out: Array = ["могилка", {}]
	for scrap: Array in SCRAPS:
		var rec: Dictionary = _world.graves[_rng.randi_range(0, _world.graves.size() - 1)].duplicate()
		if _rng.randi_range(0, 1) == 0:
			var c := _aloft()
			rec["x"] = c.x
			rec["y"] = c.y
		rec["seed"] = _rng.randi()   # по номеру игра узнаёт могилку, двух одинаковых не бывает
		rec[scrap[0]] = scrap[1]
		out.append(rec)
	for key: String in ["x", "y", "nick", "coat", "day", "cause", "flowers", "life", "kind", "seed", "depth"]:
		var rec: Dictionary = _world.graves[0].duplicate()
		rec["seed"] = _rng.randi()
		rec.erase(key)
		out.append(rec)
	return out


## Что случилось у могилок и что стало с ними меньше чем через секунду.
func _deed() -> Dictionary:
	_ears.take()
	var deed := _happen()
	deed["frames"] = _rng.randi_range(1, 40)
	for frame: int in deed["frames"]:
		_tend_graves()
	deed["sounds"] = _audible(_ears.take())
	deed["graves"] = _all_graves()
	deed["dust"] = PackedFloat64Array(_world._grave_nodes.map(func(grave: Node2D) -> float: return grave._dust))
	deed["near"] = _near()
	return deed


func _happen() -> Dictionary:
	var held: int = _world.grave_carried(_hero.grave_nick())
	var i: int = _rng.randi_range(0, _world.graves.size() - 1)
	var c := Vector2i(_world.graves[i]["x"], _world.graves[i]["y"])
	match _rng.randi_range(0, 7):
		0, 1:
			if held < 0:   # ник посреди жизни не меняют
				_who = _rng.randi_range(0, 2)
			return _perish()
		2, 3:
			var depth := _rng.randi_range(1, 12)
			for y in range(c.y + 1, c.y + 1 + depth):
				if _world.in_bounds(c.x, y) and _world.get_tile(c.x, y) != IDs.T.BEDROCK:
					_world.set_tile(c.x, y, IDs.T.AIR)
			return {"what": "dig", "cell": c, "depth": depth}
		4:
			c += Vector2i(_rng.randi_range(-1, 1), _rng.randi_range(-1, 1))
			var tile: int = TILES[_rng.randi_range(0, TILES.size() - 1)]
			if not _world.in_bounds(c.x, c.y) or _world.machines.has(c) or _world.get_tile_v(c) == IDs.T.BEDROCK:
				return {"what": "nothing"}
			_world.set_tile(c.x, c.y, tile)
			return {"what": "tile", "cell": c, "tile": tile}
		5:
			_hero.inv.slots[_hero.inv.selected] = ItemStack.new(IDs.I.FLOWER, 2)
			_hero._grave_interact(i)
			return {"what": "flower", "grave": i, "left": _hero.inv.selected_stack().count}
	if held < 0:
		_hero._grave_take(c)
		return {"what": "lift", "cell": c}
	c += Vector2i(_rng.randi_range(-4, 4), _rng.randi_range(-4, 4))
	if _rng.randi_range(0, 1) == 0:
		var all: Array = _world.machines.values()
		c = all[_rng.randi_range(0, all.size() - 1)].cell - Vector2i(_rng.randi_range(-1, 1), _rng.randi_range(0, 2))
	_hero._grave_put(c)
	return {"what": "put", "cell": c}


## Котик погиб. Могилку, которую он нёс, игра ставит тут же, а рядом — его собственную.
func _perish() -> Dictionary:
	var deed := _dress(_who)
	deed["what"] = "perish"
	deed["at"] = _spot()
	deed["hurt"] = _rng.randi_range(0, HURTS.size() - 1)
	deed["day"] = _rng.randi_range(1, 90)
	_hero.global_position = deed["at"]
	_game.day_number = deed["day"]
	var who: String = _hero.grave_nick()
	var coat: int = load("res://scripts/core/avatar.gd").resolve(_hero.look, 0)
	_world.grave_drop(who, deed["at"])
	_world.add_grave(_graves.make(deed["at"], who, coat, deed["day"], HURTS[deed["hurt"]]))
	return deed


## Где погиб: в толще земли, в небе, в деревне, у лагеря, у воды и лавы, у чьей-то могилки.
func _spot() -> Vector2:
	var c := _somewhere()
	match _rng.randi_range(0, 6):
		0:
			c = _aloft()
		1:
			c = _world.village_cell + Vector2i(_rng.randi_range(-60, 60), _rng.randi_range(-9, 0))
		2:
			c.x = _world.W / 2 + _rng.randi_range(-22, 22)
			c.y = _world.surface[c.x] - _rng.randi_range(0, 4)
		3, 4:
			var tile: int = [IDs.T.WATER, IDs.T.LAVA][_rng.randi_range(0, 1)]
			var i: int = _world.tiles.find(tile, _rng.randi_range(0, _world.tiles.size() - 1))
			if i >= 0:
				c = Vector2i(i % _world.W, i / _world.W) + Vector2i(_rng.randi_range(-3, 3), _rng.randi_range(-3, 1))
		5:
			if not _world.graves.is_empty():
				var rec: Dictionary = _world.graves[_rng.randi_range(0, _world.graves.size() - 1)]
				c = Vector2i(rec["x"] + _rng.randi_range(-1, 1), rec["y"] - _rng.randi_range(0, 3))
	c = c.clamp(Vector2i(1, 1), Vector2i(_world.W - 2, _world.H - 5))
	return _world.cell_to_world(c) + Vector2(_rng.randf_range(-7.0, 7.0), _rng.randf_range(-7.0, 7.0))


## Стук упавшей могилки игра слышит, пока она рядом с котиком, а здесь за ними смотрят отовсюду.
func _audible(sounds: PackedFloat64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in range(0, sounds.size(), 5):
		var at := Vector2(sounds[i + 1], sounds[i + 2])
		if at == Vector2.INF or at.distance_to(_hero.global_position) < 900.0:
			out.append_array(sounds.slice(i, i + 5))
	return out


## До какой могилки достают лапы из точек вокруг: точка и номер, −1 — ни до какой.
func _near() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for k in 6:
		var i: int = _rng.randi_range(0, _world.graves.size() - 1)
		var at: Vector2 = _world.grave_node(i).global_position + Vector2(_rng.randf_range(-40.0, 40.0), _rng.randf_range(-45.0, 30.0))
		out.append_array([at.x, at.y, _world.grave_near(at, _graves.REACH)])
	return out


# ------------------------------------------------------------------ РИСУНОК

func _pictures(canvas) -> void:
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	Recorder.pen = canvas
	var pixels: GDScript = Recorder.open("res://scripts/core/pixel_canvas.gd", {
		"var target: CanvasItem": "var target",
		"static func live(canvas: CanvasItem) -> PixelCanvas:\n\tvar pc: PixelCanvas = PixelCanvas.new()":
				"static func live(canvas):\n\tvar pc = new()",
	})
	var flora: GDScript = Recorder.open("res://scripts/world/pixel_flora.gd")
	var script: GDScript = Recorder.open_node("res://scripts/entities/grave.gd", {
		"PixelCanvas.can_draw()": "true",
		"PixelCanvas.live(self)": "live.call(Pen.pen)",
		"PixelFlora.draw_flower(self,": "flower.call(Pen.pen,",
		"var cv = null": "var cv = null\nvar live: Callable\nvar flower: Callable",
	})
	var causes: Array = _graves.CAUSES.keys() + ["чих"]
	canvas.out.put_u16(PICTURES)
	for i in PICTURES:
		var grave: Node2D = script.new()
		grave.live = pixels.live
		grave.flower = flora.draw_flower
		grave._seen = true
		grave._t = _rng.randf_range(0.0, 300.0)
		grave._dust = _rng.randf_range(0.0, grave.DUST) if _rng.randi_range(0, 3) == 0 else 0.0
		grave.rec = _graves.sanitize({
			"x": 9, "y": 9, "nick": NICKS[i % 3], "coat": _rng.randi_range(0, 15), "day": _rng.randi_range(1, 400),
			"cause": causes[_rng.randi_range(0, causes.size() - 1)], "flowers": maxi(0, _rng.randi_range(-3, 6)),
			"life": _rng.randi_range(1, 30), "kind": _graves.KINDS[i % _graves.KINDS.size()],
			"seed": _rng.randi(), "depth": _rng.randi_range(0, 130),
		})
		var land := _rng.randi_range(0, _lands.size() - 1)
		_world.biome = _lands[land]
		# В лапах могилка вдвое меньше: размер и место узла запись сама не знает.
		var carried := _rng.randi_range(0, 4) == 0
		var at := Vector2(_rng.randf_range(0.0, 10240.0), _rng.randf_range(0.0, 2800.0))
		canvas.out.put_var(grave.rec)
		canvas.out.put_utf8_string("\n".join(_graves.epitaph(grave.rec)))
		canvas.out.put_u8(land)
		canvas.out.put_u8(int(carried))
		canvas.out.put_float(at.x)
		canvas.out.put_float(at.y)
		canvas.out.put_double(grave._t)
		canvas.out.put_double(grave._dust)
		canvas.draw_set_transform(at, 0.0, Vector2.ONE * (0.5 if carried else 1.0))
		grave._draw()
		canvas.draw_set_transform(Vector2.ZERO)
		canvas.end_list()
		grave.free()
