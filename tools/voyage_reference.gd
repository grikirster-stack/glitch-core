extends "res://tools/load_reference.gd"
## Эталон ADR-037: склад у доски, груз на рейс и постройка котолёта. В каждом крае инструмент ставит
## у лагеря доску и сундуки, раскладывает груз, пишет мир в файл и открывает его. Дальше делает то же,
## что игрок в окне склада: складывает груз из рюкзака, отправляет из своего сундука, выбирает край,
## строит и грузит котолёт, подкапывает под ним землю, забирает доску. После каждого дела мир живёт
## ещё несколько кадров.
## В engine/target/voyage.bin — файлы, дела, ответы доски, слова её окна и то, что написано под линзой
## телескопа. То же самое повторяет engine/examples/verify_voyage.rs.
##
##     python3 -B tools/ci_tool.py res://tools/voyage_reference.gd --quit-after 2

const VOYAGE_OUTPUT := "res://engine/target/voyage.bin"
const DEEDS := 260
## Час, когда Звёздочка смотрит на звёзды.
const NIGHT := 0.8
## Сколько кадров проходит после дела.
const WAITS: Array[int] = [0, 0, 1, 2, 7, 14, 15, 16, 31]
## Начало или середина того, что говорит сам склад. Остальное скажут другие системы.
const SAID: Array[String] = ["Груз готов!", "на груз хватит!", "Котолёт собран!", "Груз в трюме котолёта!"]
## Беда двора: сундуки забиты хламом, рядом с доской их нет вовсе, над двором крыша.
enum Plight { NONE, CRAMMED, BARE, ROOFED }
const PLIGHTS: Array[Plight] = [Plight.NONE, Plight.CRAMMED, Plight.ROOFED, Plight.BARE, Plight.NONE, Plight.CRAMMED, Plight.ROOFED]
const BLOCKS: Array[int] = [IDs.T.STONE, IDs.T.LOG, IDs.T.FOLIAGE, IDs.T.GARLAND, IDs.T.WATER, IDs.T.AIR, IDs.T.AIR]

var _voyage: Node
var _biomes: GDScript
var _panel: GDScript
var _words: GDScript
var _shop: GDScript
var _scope: Control
var _call: GDScript
var _notes: Array[String] = []
## Сундуки двора: и склад, и поодаль.
var _yard: Array[Vector2i] = []
var _plight: Plight = Plight.NONE


func _run() -> void:
	_prepare()
	_voyage = _game.voyage
	_game.add_child(_voyage)   # сама игра повесит его на себя только в конце кадра
	_biomes = load("res://scripts/world/biomes.gd")
	_panel = load("res://scripts/ui/storage_panel.gd")
	_words = load("res://scripts/core/tr.gd")
	_shop = load("res://scripts/world/cargo_buy.gd")
	_scope = load("res://scripts/ui/telescope_view.gd").new()
	_scope.cabin = true
	_call = load("res://scripts/world/roll_call.gd")
	_game.connect("notification", _hear)
	var cases: Array = []
	for i in _biomes.ORDER.size() * 2:
		_rng.seed = 5000 + i
		seed(5000 + i)
		_plight = PLIGHTS[i % PLIGHTS.size()]
		var file := _settle_yard(SEEDS[i % SEEDS.size()], _biomes.ORDER[i % _biomes.ORDER.size()])
		if not _open(file):
			return
		_ears.forget()
		var deeds: Array = []
		for number in DEEDS:
			deeds.append(_step())
		cases.append({"file": file, "skills": Skills.pack(_hero.skills), "yard": _yard.duplicate(), "deeds": deeds,
				"lived": var_to_bytes(_save.gather())})
	_game.remove_child(_voyage)
	_scope.free()
	print("Склад и котолёт — %d миров по %d дел" % [cases.size(), DEEDS])
	_finish(VOYAGE_OUTPUT, {"worlds": cases})


func _hear(text: String, _color: Color) -> void:
	for head in SAID:
		if text.contains(head):
			_notes.append(text)
			return


# ------------------------------------------------------------------ ДВОР

func _settle_yard(seed_value: int, biome: String) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.time_of_day = _rng.randf_range(0.1, 0.25)   # до ночи далеко: тени у котолёта — дело заправки
	_game.day_number = _rng.randi_range(1, 40)
	_game.game_time = _rng.randf_range(0.0, 9000.0)
	_game.relay_active = false
	_game.core_arcs = 0
	_game.objective_stage = 6
	_help()
	_voyage.reset_world()
	_voyage.biome = biome
	_voyage.home_seed = seed_value if biome == "meadow" else SEEDS[_rng.randi_range(0, 2)]
	_voyage.flights = _rng.randi_range(0, 9)
	_voyage.bought_day = [-1, -1, _game.day_number, _game.day_number - 1][_rng.randi_range(0, 3)]
	_voyage.intro_done = _rng.randf() < 0.5
	var been: Array = _biomes.ORDER.slice(0, _rng.randi_range(0, 8)).filter(func(_b: String) -> bool: return _rng.randf() < 0.7)
	been.shuffle()
	_voyage.visited = PackedStringArray(been if been.has(biome) else [biome] + been)
	_call_seven()
	var camp: Vector2i = _world.beacon_cell
	var x: int = camp.x + _rng.randi_range(-24, 24)
	var board := Vector2i(x, _world.surface[x] - 1)
	_yard.clear()
	_place("Storage", board)
	if _plight == Plight.ROOFED:
		for dx in range(-20, 21):
			_world.set_tile(x + dx, board.y - 12, IDs.T.STONE)
	# Склад — восемь клеток, а своим сундуком дотягиваются дальше.
	var wanted: int = _rng.randi_range(3, 9)
	while _yard.size() < wanted:
		var far: int = _rng.randi_range(9, 12) * [-1, 1][_rng.randi_range(0, 1)]
		var c := board + Vector2i(far if _plight == Plight.BARE else _rng.randi_range(-12, 12), _rng.randi_range(-6, 1))
		if _place("Chest", c):
			_yard.append(c)
			var box: Node = _world.machines[c]
			box.owner_uid = [-1, 0, 0, 0, 77][_rng.randi_range(0, 4)]
			box.stash = _rng.randf() < 0.25
			_fill(box, _plight == Plight.CRAMMED)
	if _rng.randf() < 0.3:
		_place("Storage", board + Vector2i(_rng.randi_range(-9, 9), _rng.randi_range(-5, 0)))
	if _rng.randf() < 0.3:
		_voyage.target = _biomes.ORDER[_rng.randi_range(0, 7)]
	var pad: Vector2i = _voyage.find_pad(board)
	if _rng.randf() < 0.4 and pad.x >= 0:
		_voyage.rocket_cell = pad
		_voyage.rocket_build = [1.0, 0.3, 0.99][_rng.randi_range(0, 2)]
		_voyage.fuel = _rng.randf()
		_voyage.loaded_for = ["", "", _biomes.ORDER[_rng.randi_range(0, 7)]][_rng.randi_range(0, 2)]
	_hero.global_position = _world.cell_to_world(board)
	_hero.vel = Vector2.ZERO
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = _parcel() if _rng.randf() < 0.4 else ItemStack.new()
	_save.title = ""
	return _save.encode(_save.gather())


func _fill(box: Node, crammed: bool) -> void:
	for k in box.slots.size():
		if crammed:
			box.slots[k] = ItemStack.new(IDs.I.SCRAP, 9) if _rng.randf() < 0.95 else ItemStack.new()
		else:
			box.slots[k] = _parcel() if _rng.randf() < 0.5 else ItemStack.new()


func _place(kind: String, c: Vector2i) -> bool:
	return _world.in_bounds(c.x, c.y) and _machines.place_machine(kind, c)


## Груз любого из рейсов: горсть или полная стопка, иногда — с памятью дерева.
func _parcel() -> ItemStack:
	var ids: Array = _biomes.cargo(_biomes.ORDER[_rng.randi_range(0, 7)], false).keys()
	var id: int = ids[_rng.randi_range(0, ids.size() - 1)]
	var full: int = root.get_node("DB").item_max_stack(id)
	var dna: int = 0x3421 if id == IDs.I.SEED_SPRUCE and _rng.randf() < 0.5 else 0
	return ItemStack.new(id, full if _rng.randf() < 0.3 else _rng.randi_range(1, mini(full, 30)), dna)


## Письма Первой семёрки, ушёл ли сигнал ядра и сколько имён знает котёнок: по ним на небе загораются огоньки
## и новый мир.
func _call_seven() -> void:
	var luck: float = [0.8, 1.0][_rng.randi_range(0, 1)]
	root.get_node("Tech").read_chapters = range(30).filter(func(_page: int) -> bool: return _rng.randf() < luck)
	_game.signal_sends = _rng.randi_range(0, 2)
	var names: Array = range(1, _rng.randi_range(5, 7) + 1).map(func(i: int) -> Dictionary:
		return {"shape": i, "color": i + 1, "notes": [i + 1, 1, i + 1] if i == 2 else [i + 1, 1]})
	_game.star_song.load_state({"fallen": true, "awake": true, "color": 1, "beats": 2, "worked": 0x1FE, "words": names}, false)


## Сколько заданий выполнила деревня: чаще всего — около порога, за которым открывается новый край.
func _help() -> void:
	for i in _game.village.size():
		_game.village[i] = [_rng.randi_range(0, 2) if _rng.randf() < 0.6 else 0, 0]


# ------------------------------------------------------------------ ДЕЛА

func _step() -> Dictionary:
	_notes.clear()
	var deed := _deed()
	var out := {"deed": deed, "sounds": _ears.take(), "said": _notes.duplicate(), "reply": _words.shown(deed.get("reply", ""))}
	_notes.clear()
	var wait: int = 250 if _rng.randf() < 0.01 else WAITS[_rng.randi_range(0, WAITS.size() - 1)]
	var noise := PackedFloat64Array()
	for frame in wait:
		_frame()
		noise.append_array(_ears.take())
	out.merge({"wait": wait, "noise": noise, "notes": _notes.duplicate(), "store": _store(), "window": _window(),
			"slots": _slots(), "lens": _lens()})
	return out


func _deed() -> Dictionary:
	var board: Vector2i = _voyage.board_cell
	if board.x < 0 and _rng.randf() < 0.3:
		return _board(board)   # без доски складу делать нечего
	if _voyage.loaded_for != "" and _rng.randf() < 0.3:
		return _turn()   # загружен — пора собирать груз в другой край
	match _rng.randi_range(0, 25):
		0, 1, 2:
			return {"do": "put", "reply": _voyage.put_cargo(_hero)}
		3, 4, 5:
			return {"do": "send", "reply": _voyage.put_cargo(_hero, true)}
		6, 7, 8:
			return {"do": "build", "reply": _voyage.build_rocket(_hero)}
		9:
			return _turn()
		10:
			var to: String = _biomes.ORDER[_rng.randi_range(0, 7)]
			return {"do": "course", "to": to, "reply": _voyage.pick_target(_hero, to)}
		11, 12:
			# Недостающее — в рюкзак: всё или кроме пары строк.
			var given: Array = []
			for id: int in _voyage.cargo_need:
				var short: int = _voyage.cargo_need[id] - _voyage.cargo_have.get(id, 0) - _hero.inv.count_of(id)
				if short > 0 and _rng.randf() < 0.85:
					given.append([id, short])
					_hero.inv.add(id, short)
			return {"do": "give", "given": given}
		13:
			var i: int = _rng.randi_range(0, _hero.inv.slots.size() - 1)
			_hero.inv.slots[i] = _parcel() if _rng.randf() < 0.6 else ItemStack.new()
			return {"do": "slot", "slot": i, "stack": _numbers(_hero.inv.slots[i])}
		14:
			var number: int = _rng.randi_range(0, _yard.size() - 1)
			var box: Node = _world.machines[_yard[number]]
			_fill(box, _plight == Plight.CRAMMED or _rng.randf() < 0.2)
			return {"do": "chest", "chest": number, "slots": box.slots.map(_numbers)}
		15:
			var number: int = _rng.randi_range(0, _yard.size() - 1)
			var box: Node = _world.machines[_yard[number]]
			box.owner_uid = [-1, 0, 0, 77][_rng.randi_range(0, 3)]
			box.stash = _rng.randf() < 0.4
			return {"do": "lock", "chest": number, "owner": box.owner_uid, "stash": box.stash}
		16, 17:
			var near: Vector2i = [board, _yard[_rng.randi_range(0, _yard.size() - 1)]][_rng.randi_range(0, 1)]
			if near.x < 0:
				near = _yard[0]
			_hero.global_position = _world.cell_to_world(near) + Vector2(_rng.randf_range(-150.0, 150.0), _rng.randf_range(-60.0, 0.0))
			return {"do": "move", "at": _hero.global_position}
		18, 19:
			return _dig(board)
		20:
			return _board(board)
		21:
			_help()
			return {"do": "help", "favors": _game.village.map(func(e: Array) -> int: return e[0])}
		22, 23, 24:
			return _buy()
		25:
			_game.day_number += 1   # посылку за рыбок присылают раз в день
			return {"do": "day"}
	return {}


## Посылка с недостающим. Рыбки в сценарии даром, а упавшее к ногам сразу убираем.
func _buy() -> Dictionary:
	var ids: Array = _voyage.cargo_need.keys().filter(func(id: int) -> bool: return _shop.cost(_voyage, id, _hero.inv) > 0)
	if ids.is_empty() or _rng.randf() < 0.1:
		ids = _voyage.cargo_need.keys() + [IDs.I.CLAW_PICK_IRON]   # их не продадут
	var id: int = ids[_rng.randi_range(0, ids.size() - 1)]
	var said: Array = [""]
	_hero.cargo_buy(id, func(text: String) -> void: said[0] = text)
	var fell: Array = []
	for e: Node in _save._item_nodes():
		fell.append([e.item_id, e.count])
		e.free()
	return {"do": "buy", "item": id, "reply": said[0], "fell": fell}


## Стрелка у надписи «Летим в…».
func _turn() -> Dictionary:
	var step: int = [-1, 1][_rng.randi_range(0, 1)]
	var to: String = _voyage.cycle_target(step)
	return {"do": "turn", "step": step, "to": to, "reply": _voyage.pick_target(_hero, to) if to != "" else ""}


## Клетка у котолёта: земля под ним, площадка рядом или небо над ней. Сундуков и досок не трогаем.
func _dig(board: Vector2i) -> Dictionary:
	var c: Vector2i = _voyage.rocket_cell + Vector2i(_rng.randi_range(-1, 1), 1)
	if _voyage.rocket_cell.x < 0 or _rng.randf() < 0.4:
		c = (board if board.x >= 0 else _yard[0]) + Vector2i(_rng.randi_range(-18, 18), _rng.randi_range(-16, 4))
	var id: int = BLOCKS[_rng.randi_range(0, BLOCKS.size() - 1)]
	if not _world.in_bounds(c.x, c.y) or _world.machines.has(c) or _world.get_tile_v(c) == IDs.T.BEDROCK:
		return {"do": "rest"}
	_world.set_tile(c.x, c.y, id)
	return {"do": "tile", "cell": c, "tile": id}


## Доску забирают, ставят новую или вторую.
func _board(board: Vector2i) -> Dictionary:
	var free: Array = _hero.inv.slots.filter(func(s: ItemStack) -> bool: return s.is_empty())
	if _world.machines.has(board) and not free.is_empty() and _rng.randf() < 0.5:
		var m: Node = _world.machines[board]
		_hero.global_position = _world.cell_to_world(board)
		_hero._try_pickup(board)
		m.free()
		return {"do": "take", "cell": board}
	var dx: int = _rng.randi_range(9, 13) if _plight == Plight.BARE else _rng.randi_range(-6, 6)
	var c: Vector2i = _yard[0] + Vector2i(dx, _rng.randi_range(-4, 0))
	return {"do": "board", "cell": c} if _place("Storage", c) else {"do": "rest"}


# ------------------------------------------------------------------ ЧТО ВЫШЛО

func _numbers(s: ItemStack) -> Array:
	return [s.id, s.count, s.dna]


## Склад и котолёт: доска, готов ли груз, котолёт, куда летим и список.
func _store() -> Array:
	return [_voyage.board_cell, _voyage.cargo_ready, _voyage.rocket_cell, _voyage.rocket_build, _voyage.loaded_for,
			_voyage.target_biome(), _voyage.cargo_fraction(), _voyage.cargo_lines_done(),
			_voyage.cargo_need.keys().map(func(id: int) -> Array: return [id, _voyage.cargo_need[id], _voyage.cargo_have.get(id, 0)])]


## Что написано в окне склада, на кнопке «Груз на склад» в окне сундука и на ценниках: сколько рыбок
## стоит каждая строка и почему её не купить с таким кошельком.
func _window() -> Array:
	var box: Node = _world.machines[_yard[_rng.randi_range(0, _yard.size() - 1)]]
	var sends: bool = _voyage.cargo_source(box, _hero)
	var prices: Array = _voyage.cargo_need.keys().map(func(id: int) -> int: return _shop.cost(_voyage, id, _hero.inv))
	var wallet: int = _rng.randi_range(0, 60)
	var sum: int = prices.max() if not prices.is_empty() else 0
	return _panel.dest_texts(_voyage, _voyage.target_biome()) + _panel.button_texts(_voyage, false) \
			+ [_yard.find(box.cell), _voyage.cargo_words([box]) if sends else "", sends and _voyage.cargo_closes(box),
			prices, wallet, _words.shown(_shop.denial(_voyage, wallet, sum)) if sum > 0 else ""]


## Что написано под линзой телескопа, если навести её на любой край: как он называется, можно ли его
## разглядеть, рассказ о нём, груз, зовёт ли кнопка «Летим туда!», слова бортового компьютера в кабине
## и Звёздочки в обсерватории, сейчас и ночью. И о чём рассказали письма Первой семёрки, кто из неё
## отозвался и светится ли новый мир.
func _lens() -> Array:
	var number: int = _rng.randi_range(0, 7)
	var land: String = _biomes.ORDER[number]
	_scope.sel = number
	var known: bool = _scope.known(number)
	var advice: Array = []
	var hour: float = _game.time_of_day
	_scope.cabin = false
	for time: float in [hour, NIGHT]:
		_game.time_of_day = time
		advice.append(_scope.plate_line())
	_game.time_of_day = hour
	_scope.cabin = true
	return [number, _biomes.name_of(land) if known else "Далёкий край", known, _scope.status_line(land),
			_scope.cargo_line(land), _scope._fly_shown(), _scope.plate_line(), advice[0], advice[1],
			["mountains", "hell", "bones"].map(func(name: String) -> bool: return _scope.told(name)),
			_call.lit(), _game.star_song.color if _call.gathered() else 0]


## Все ячейки рюкзака и сундуков двора подряд.
func _slots() -> PackedInt64Array:
	var out := PackedInt64Array()
	for s: ItemStack in _hero.inv.slots:
		out.append_array(_numbers(s))
	for c in _yard:
		for s: ItemStack in _world.machines[c].slots:
			out.append_array(_numbers(s))
	return out
