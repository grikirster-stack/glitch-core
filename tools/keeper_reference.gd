extends "res://tools/load_reference.gd"
## Эталон ADR-037: сосед мира сервера (scripts/machines/keeper_post.gd). В наших пяти мирах он живёт шесть смен, а остальной
## мир стоит. Рядом ходит котик. Смену он шалит: ломает постройки соседа, ставит на них своё, крутит и бьёт машины, выносит
## запас. Смену помогает: несёт, чего соседу не хватает, и тот строит на вырост. Приходят и посылки из другого мира. В двух
## мирах рядом стоит хозяйство, которое давно стало общим, и сосед берёт блоки из ничьих сундуков. Отдохнул — просит
## придумать ему постройку, и рисунок вместо службы рисует этот инструмент, то годный, то с ошибкой. В
## engine/target/keeper.bin — файл каждого мира, дела котика и что вышло: чем сосед занят, что говорит, где стоит, какие
## клетки сменились, о чём просит, его запись, сундуки и чего он ждёт от других миров. То же самое повторяет
## engine/examples/verify_keeper.rs.
##
##     python3 -B tools/ci_tool.py res://tools/keeper_reference.gd --quit-after 2

const KEEPER_OUTPUT := "res://engine/target/keeper.bin"
const PACKS: Array[String] = ["murgrad", "rubber_forest", "clockwork_yard", "keeper_glade", "kosmosklon"]
## Где рядом ничья ферма и на сколько клеток от таблички её сундуки. Последний соседу далеко, а у третьего есть хозяин.
const DESERTED: Array[String] = ["rubber_forest", "clockwork_yard"]
const FARM_GAPS: Array[int] = [-118, -61, -34, 33, 57, 60, 122]
const OWNED := 2
const SHIFTS := 6
## В смене столько сцен, в сцене столько шагов. Дела котика — в начале сцены.
const SCENES := 12
const STEPS := 1200
## Раз в столько шагов сверяем, где он стоит.
const LOOKS := 15
## Блоки и вещи котика: одни соседу пригодятся, другие нет.
const BLOCKS: Array[Array] = [[IDs.T.PLANKS, IDs.I.PLANKS], [IDs.T.STONE, IDs.I.STONE], [IDs.T.GLASS, IDs.I.GLASS],
		[IDs.T.SAND, IDs.I.SAND], [IDs.T.DIRT, IDs.I.CLAY], [IDs.T.LOG, IDs.I.LOG]]
const THINGS: Array[int] = [IDs.I.STONE, IDs.I.GLASS, IDs.I.LOG, IDs.I.COAL, IDs.I.PLANKS, IDs.I.SAND, IDs.I.APPLE, IDs.I.FLOUR,
	IDs.I.PANEL, IDs.I.RUBBER]
const WORLDS_FOLDER := "user://keeper_reference/"
## Отдыхает сосед тут две минуты вместо десяти: иначе за шесть смен своих построек было бы одна-две.
const RESTS: Array[Array] = [["\"rest\": 10,", "\"rest\": 2,"], ["\"auto_sites\": 2,", "\"auto_sites\": 2, \"rest\": 2,"]]
## Ответ на просьбу готов раз в столько шагов. Знаки рисунка и названия: длинные, пустые и с переносом строки.
const DRAWS := 300
const SIGNS := "#%@&$+=*?!"
const NAMES: Array[String] = ["Мост", "Башня с часами", "Большой дворец для всех котиков Мурграда", "", "Горка\nи качели", "Мост",
	"Ёж", "Gate 7", "Маяк"]

var _post: Node2D
## Классы с автозагрузками внутри в режиме --script называть нельзя, поэтому load().
var _keeper: GDScript
var _chronicle: GDScript
var _bag: GDScript
var _tr: GDScript
var _mail: GDScript
var _links: GDScript
var _lapse: GDScript
var _head: GDScript
## Сундуки ничьей фермы этого мира.
var _yard: Array[Vector2i] = []
var _said: PackedStringArray = PackedStringArray()
var _tiles: PackedByteArray
var _count := 0
## Просьбы и рисунки этой сцены, номер последней просьбы и той, на которую уже ответили.
var _asks: Array = []
var _plans: Array = []
var _asked := 0
var _answered := 0


func _run() -> void:
	_prepare()
	_keeper = load("res://scripts/machines/keeper_post.gd")
	_chronicle = load("res://scripts/world/chronicle.gd")
	_bag = load("res://scripts/core/inventory.gd")
	_tr = load("res://scripts/core/tr.gd")
	_mail = load("res://scripts/world/mail.gd")
	_links = load("res://scripts/net/links.gd")
	_lapse = load("res://scripts/net/net_lapse.gd")
	_head = load("res://scripts/world/keeper_head.gd")
	_head.test_dir = WORLDS_FOLDER
	_head.test_id = "home"
	_links.configure(WORLDS_FOLDER, "home")
	load("res://scripts/net/net_chat.gd").solo_setting = 2   # чат в одиночной игре включён, со своим текстом
	_game.connect("notification", func(text: String, _color: Color) -> void: _said.append(text))
	var cases: Array = []
	for pack in PACKS:
		_rng.seed = pack.hash()
		if not _open(_found(pack)):
			return
		_lapse.cells = {}
		for c in _yard:
			_lapse.cells[c] = true
		_post = _world.keeper_post()
		var case := {"pack": pack, "file": _file, "farm": _yard.duplicate(), "skills": Skills.pack(_hero.skills)}
		case.merge(_dress(cases.size()))
		if _hero.nick == "":
			_hero.nick = "Кира"   # безымянного игра зовёт по профилю того, кто снимает эталон
			case["nick"] = _hero.nick
		case["life"] = _neighbour()
		case["machines"] = _save.gather()["machines"]
		case["chronicle"] = _chronicle.to_save()
		case["plaques"] = _post.plaque_spots()
		case["taken"] = _post.taken
		cases.append(case)
	load("res://scripts/world/world_pack.gd").clear()
	for file: String in ["ask.json", "plan.json", "log.jsonl", ""]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_head.dir() + file))
	_links.wipe()
	print("Соседи прожили %d шагов в %d мирах, строк о них %d" % [
			cases.size() * SHIFTS * SCENES * STEPS, cases.size(), _count])
	_finish(KEEPER_OUTPUT, {"worlds": cases})


var _file: PackedByteArray


## Файл только что построенного мира.
func _found(pack: String) -> PackedByteArray:
	var text := FileAccess.get_file_as_string("res://worlds/%s.json" % pack)
	for pair: Array in RESTS:
		text = text.replace(pair[0], pair[1])
	var error: String = load("res://scripts/world/world_pack.gd").apply_text(text)
	if error != "":
		printerr("Не удалось взять мир «", pack, "»: ", error)
		_broken = true
	_save._clear_world_nodes()
	_world.world_seed = -1
	_world.generate(int(JSON.parse_string(text).get("world", {}).get("seed", 550352164)))
	_game.voyage.reset()
	_game.time_of_day = 0.3
	_game.day_number = 1
	_game.game_time = 40000.0
	_game.flora = []
	_game.waters = []
	_game.waters_key = ""
	_save.title = ""
	_threat.reset()
	_chronicle.reset()
	_yard.clear()
	var data: Dictionary = _save.gather() if pack not in DESERTED else _desert()
	_file = _save.encode(data)
	return _file


## Мир, в котором рядом с соседом стоит хозяйство давно ушедшего котика.
func _desert() -> Dictionary:
	var at := PackedInt32Array()
	for gap in FARM_GAPS:
		var x: int = _world.keeper_cell.x + gap
		var c := Vector2i(x, _world.surface[x] - 1)
		if not _machines.place_machine("Chest", c):
			continue
		var chest: Node = _world.machines[c]
		for i in 5:
			chest.slots[i] = ItemStack.new(THINGS[_rng.randi_range(0, THINGS.size() - 1)], _rng.randi_range(3, 40))
		chest.owner_uid = 5 if _yard.size() == OWNED else -1
		_yard.append(c)
		at.append(c.y * _world.W + c.x)
	var data: Dictionary = _save.gather()
	data["lapse"] = {"v": 1, "cells": at}
	return data


# ------------------------------------------------------------------ СМЕНЫ

func _neighbour() -> Array:
	var life: Array = []
	_asked = 0
	_answered = 0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_head.dir() + "plan.json"))
	_tiles = _world.tiles.duplicate()
	for shift in SHIFTS:
		if shift > 0:
			_game.day_number += 1
			_game.game_time += 1500.0
			_chronicle.on_day(_game.day_number)
		for scene in SCENES:
			var deeds: Array = []
			if shift == 2 and scene == 0:
				deeds.append(_hollow())
			# Сначала сосед запоминает, каким он всё застал.
			for i in _rng.randi_range(0, 3) if shift + scene > 0 else 0:
				deeds.append(_mischief() if shift % 2 == 0 else _help())
			_tiles = _world.tiles.duplicate()
			_asks = []
			_plans = []
			life.append({"day": _game.day_number, "time": _game.game_time, "deeds": deeds, "log": "\n".join(_live_on()),
					"asks": _asks, "plans": _plans,
					"record": _post.save_state(), "chest": _stock_line(_post.chest()), "trade": _exchange(),
					"farm": _yard.map(func(c: Vector2i) -> PackedInt32Array: return _stock_line(_world.machines[c]))})
	return life


## Чего он ждёт от других миров и чего у него в избытке. Игра пересчитывает это не каждый раз.
func _exchange() -> Array:
	_post._world_orders_ms = -1000000
	_post._world_gives_ms = -1000000
	return [_post.world_orders(), _post.world_gives()]


## Сцена: строка — раз, когда у соседа что-то сменилось.
func _live_on() -> PackedStringArray:
	var log := PackedStringArray()
	var last := ""
	var words: String = _post.say_text
	var done := _done()
	for step in STEPS:
		_said.clear()
		_post._process(FRAME)
		_meet_ask(step)
		for line in _said:
			log.append("%d > %s" % [step, line])
		if _post.say_text != words:
			words = _post.say_text
			log.append("%d - %s" % [step, words])
		if _done() != done:
			done = _done()
			for i in _differ(0, _tiles.size()):
				log.append("%d # %d %d %d" % [step, i % _world.W, i / _world.W, _world.tiles[i]])
			_tiles = _world.tiles.duplicate()
		var line := " ".join(_numbers().map(str))
		if line != last:
			last = line
			log.append("%d = %s" % [step, line])
		if step % LOOKS == 0:
			var spot: Dictionary = _post.keeper_spot()
			log.append("%d @ %d %d %d %s %s" % [step, spot["at"].x, spot["at"].y, spot["face"], spot["walk"], spot["smoke"]])
	_count += log.size()
	return log


## Сосед попросил постройку — запомнить просьбу, а через несколько секунд ответить.
func _meet_ask(step: int) -> void:
	if not _post.head_wait:
		return
	if _post.head_seq != _asked:
		_asked = _post.head_seq
		_asks.append([step, JSON.parse_string(FileAccess.get_file_as_string(_head.dir() + "ask.json"))])
	elif _answered != _asked and step % DRAWS == DRAWS - 1 and _rng.randi_range(0, 2) > 0:
		_answered = _asked
		var ask: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_head.dir() + "ask.json"))
		var text := JSON.stringify(_draw(ask))
		var file := FileAccess.open(_head.dir() + "plan.json", FileAccess.WRITE)
		file.store_string(text)
		file.close()
		_plans.append([step, JSON.parse_string(text)])


## Холм из блоков соседа. Через раз — с ошибкой, какие делает модель.
func _draw(ask: Dictionary) -> Dictionary:
	var left := {}
	for block: Dictionary in ask["palette"]:
		left[block["key"]] = 999 if int(block["have"]) < 0 else int(block["have"])
	var keys: Array = left.keys()
	var wide := _rng.randi_range(3, int(ask["site"]["w"]))
	var tall := _rng.randi_range(2, int(ask["site"]["h"]))
	var heights: Array[int] = [_rng.randi_range(1, tall)]
	while heights.size() < wide:
		heights.append(clampi(heights.back() + _rng.randi_range(-2, 2), 1, tall))
	var rows: Array[String] = []
	var legend := {}
	for y in tall:
		var row := ""
		for x in wide:
			var number := _rng.randi_range(0, keys.size() - 1)
			var fits: bool = tall - y <= heights[x] and int(left[keys[number]]) > 0
			row += SIGNS[number] if fits else "."
			if fits:
				left[keys[number]] = int(left[keys[number]]) - 1
				legend[SIGNS[number]] = keys[number]
		rows.append(row)
	var first: String = SIGNS[0]
	match _rng.randi_range(0, 23):
		0:
			for sign: String in legend:
				legend[sign] = " %s " % String(legend[sign]).to_lower()
		1:
			for y in rows.size():
				rows[y] = rows[y].replace(".", " ") + ".. "
		2:
			rows[tall - 1] = "Ж" + rows[tall - 1].substr(1)
		3:
			legend[first] = "GOLD"
		4:
			legend["##"] = keys[0]
		5:
			rows.append("")
		6:
			for y in 20:
				rows.append(rows.back())
		7:
			rows[tall - 1] = first.repeat(int(ask["site"]["w"]) + 1)
			legend[first] = keys[0]
		8:
			rows = []
		9:
			legend[first] = keys[0]
			for y in rows.size():
				rows[y] = first.repeat(int(ask["site"]["w"]))
		10:
			legend[first] = keys[0]
			rows = [first, "", first.repeat(6)]
		11:
			legend[first] = keys[0]
			rows = [first.repeat(5)]
	return {"v": 1, "seq": _asked, "kind": "build", "by": "проба", "name": NAMES[_rng.randi_range(0, NAMES.size() - 1)],
			"note": "Построил и любуюсь.", "rows": rows, "legend": legend}


func _numbers() -> Array:
	# Дорога, по которой он пришёл домой, лежит у игры до следующей.
	var road: int = _post._path.size() if _post.trip_cells != Vector2i.ZERO else 0
	var out: Array = [_post.state, _post.job, _post.trip_cells.x, _post.trip_cells.y, road, _post.carry_tile,
			_post.say_case, _post.say_i, _post.chat_lines, _post.lib_n, int(_post.lib_busy), _post.patch_no, _post.patch_done,
			_post._todo.size(), _post._want_item, _post._want_n, _post._got_n, _post.mines, _post._gel.size(), _post._dug.size()]
	for ask: Array in _post.asks:
		out.append_array([int(ask[0]), int(ask[1])])
	return out


## Клетки меняются только вместе с этими счётчиками.
func _done() -> int:
	return _post.fixed + _post.tidied + _post.dug + _post.sown + _post.grown


## Номера клеток, которые сменились. Половины сравнивает сам движок, поэтому это быстро.
func _differ(from: int, to: int) -> Array:
	if _tiles.slice(from, to) == _world.tiles.slice(from, to):
		return []
	if to - from == 1:
		return [from]
	var middle := (from + to) / 2
	return _differ(from, middle) + _differ(middle, to)


func _stock_line(chest: Node) -> PackedInt32Array:
	var out := PackedInt32Array()
	for stack in chest.slots:
		out.append_array([stack.id, stack.count] if not stack.is_empty() else [0, 0])
	return out


# ------------------------------------------------------------------ ДЕЛА КОТИКА

func _mischief() -> Array:
	match _rng.randi_range(0, 10):
		0, 1:
			return _walk()
		2, 3:
			return _break()
		4, 5:
			return _cover()
		6:
			return _turn()
		7:
			return _give(THINGS[_rng.randi_range(0, THINGS.size() - 1)], _rng.randi_range(1, 30))
		8:
			return _take()
		9:
			return _rob()
		_:
			return _smash()


func _help() -> Array:
	match _rng.randi_range(0, 7):
		0, 1:
			return _walk()
		2:
			return _phrase()
		3, 4:
			return _parcel()
		_:
			if _post.asks.is_empty():
				return ["idle"]
			return _give(int(_post.asks[0][0]), 40)


## Порода в первой шахте кончилась: он откроет соседнюю.
func _hollow() -> Array:
	var hollow: Array = []
	for y in range(_post.cell.y + 2, _world.H - 4):
		for x in range(_post.cell.x - 3, _post.cell.x + 4):
			var c := Vector2i(x, y)
			if _world.is_solid_cell(c) and not _world.machines.has(c):
				_world.set_tile(x, y, IDs.T.AIR)
				hollow.append(c)
	return ["break", hollow]


## К табличке, на его постройку или подальше.
func _walk() -> Array:
	var cells: Array = _post.blueprint().keys()
	var c: Vector2i = _post.cell
	match _rng.randi_range(0, 3):
		0:
			c.x += _rng.randi_range(-4, 4)
		1, 2:
			c = cells[_rng.randi_range(0, cells.size() - 1)]
		3:
			c.x += _rng.randi_range(-40, 40)
	_hero.global_position = _world.cell_to_world(c) + Vector2(_rng.randi_range(-7, 7), 0)
	return ["walk", _hero.global_position]


func _near(reach: int) -> Array:
	var cells: Array = _post.blueprint().keys()
	var c: Vector2i = cells[_rng.randi_range(0, cells.size() - 1)]
	return cells.filter(func(other: Vector2i) -> bool:
		return absi(other.x - c.x) <= reach and absi(other.y - c.y) <= reach and not _world.machines.has(other))


func _break() -> Array:
	var broken: Array = []
	for c: Vector2i in _near(3):
		if _world.get_tile_v(c) != IDs.T.AIR and _rng.randi_range(0, 1) == 0:
			_world.set_tile(c.x, c.y, IDs.T.AIR)
			broken.append(c)
	return ["break", broken]


func _cover() -> Array:
	var block: Array = BLOCKS[_rng.randi_range(0, BLOCKS.size() - 1)]
	var tile: int = block[0]
	var signed := _rng.randi_range(0, 3) > 0
	var covered: Array = []
	for c: Vector2i in _near(2):
		if _world.get_tile_v(c) == IDs.T.AIR and _rng.randi_range(0, 2) == 0:
			_world.set_tile(c.x, c.y, tile)
			if signed:
				_keeper.note_block(c, tile, _hero)
			covered.append(c)
	return ["cover", block[1] if signed else 0, tile, covered]


func _kept() -> Array:
	return _world.machines.values().filter(func(m: Node) -> bool: return m.kept)


func _turn() -> Array:
	var kept := _kept().filter(func(m: Node) -> bool: return m.can_turn)
	if kept.is_empty():
		return ["idle"]
	var m: Node = kept[_rng.randi_range(0, kept.size() - 1)]
	m.dir = posmod(m.dir + 1, m.turn_steps)
	return ["turn", m.cell, m.dir]


func _smash() -> Array:
	var kept := _kept()
	if kept.is_empty():
		return ["idle"]
	var m: Node = kept[_rng.randi_range(0, kept.size() - 1)]
	m.take_damage(1000000.0)
	return ["smash", m.cell]


func _give(item: int, count: int) -> Array:
	var chest: Node = _post.chest()
	var before: Dictionary = _keeper.stock_of(chest)
	_bag.stack_into(chest.slots, item, count)
	_post.note_put(_hero, before)
	return ["give", item, count, _tr.shown(_post.chest_note(_hero))]


## Посылка из другого мира. За неё сосед доплачивает излишком, а нет его — рыбками.
func _parcel() -> Array:
	var goods: Array = _mail.WORLD_GOODS.keys()
	var item: int = goods[_rng.randi_range(0, goods.size() - 1)]
	var stock: Array = _post.rules().get("stock", [])
	if not _post.wanted().has(item) and stock.any(func(e: Array) -> bool: return int(e[0]) == item):
		return ["idle"]   # бывшее в запасе ядро оставляет соседу всегда, а игра — только нужное постройкам
	var count := _rng.randi_range(1, 30)
	var back := {"uid": 5, "item": goods[_rng.randi_range(0, goods.size() - 1)], "n": _rng.randi_range(1, 25),
			"fish": _rng.randi_range(1, 9)}
	_post.receive_parcel("Полянка", "Мура", [[item, count]])
	_post.send_back("glade", "Полянка", back)
	var folder := WORLDS_FOLDER + "parcels/glade/"
	var name := DirAccess.get_files_at(folder)[0]
	var paid: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder + name))
	DirAccess.remove_absolute(folder + name)
	var things: Array = _links.parse_items(paid["items"], true)
	var pay: Array = things[0] if not things.is_empty() else [0, 0]
	return ["parcel", item, count, back["item"], back["n"], back["fish"], pay[0], pay[1], int(paid["fish"])]


func _take() -> Array:
	var words: String = _tr.shown(String(_post.take_mine(_hero)["text"]))
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = ItemStack.new()
	return ["take", words]


func _phrase() -> Array:
	var phrase := _rng.randi_range(0, 15)
	_post.hear(_hero, phrase)
	return ["phrase", phrase]


## Кто-то вынес почти весь запас: придётся добывать самому.
func _rob() -> Array:
	var taken: Array = []
	var chest: Node = _post.chest()
	for i in chest.slots.size():
		if _rng.randi_range(0, 4) > 0:
			chest.slots[i] = ItemStack.new()
			taken.append(i)
	return ["rob", taken]
