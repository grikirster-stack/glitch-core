extends SceneTree
## Эталон ADR-037: постройки в лапах и под ударом. Настоящий герой ставит, крутит и забирает их,
## держит E, удары ломают, налёт останавливает. В engine/target/registry.bin — файлы миров
## и действия: что сделано, что ответила игра, что упало на землю, рюкзак, постройки, лучи и свет
## после каждого.
## То же самое повторяет engine/examples/verify_registry.rs.
##
##     python3 -B tools/ci_tool.py res://tools/registry_reference.gd --quit-after 2

const OUTPUT := "res://engine/target/registry.bin"
const WORLDS := [[31337, "meadow"], [4242, "snow"], [12345, "city"], [31337, "hell"]]
const ACTIONS := 1800
const DT := 1.0 / 60.0
## Дворы в небе, где стоит и меняется всё, и сколько в каждом построек.
const YARDS := 5
const YARD := Vector2i(24, 9)
const CROWD := 34
## Постройки, за которыми не стоит целая система: остальных в ядре ещё нет.
const KINDS: Array[String] = ["Accumulator", "Barrel", "Blinker", "Burner", "Button", "CatBed", "Cauldron", "Chest",
	"Collector", "ColorGlass", "Counter", "Delay", "Dispenser", "Ember", "FlowerLamp", "Goal", "Hoop", "Latch", "Launcher",
	"Lever", "LightBud", "Mirror", "Mixer", "Neuron", "Oven", "Pharos", "Piano", "Plate", "Press", "Prism", "RainbowCore",
	"RainbowCore", "Scoreboard", "Screen", "Sensor", "Shutter", "SignalLamp", "Siren", "SporeBed", "Storage", "WormFeeder"]
## Их во дворе всегда по одной сверх случайных: E у них делает больше всего разного.
const FARM: Array[String] = ["Barrel", "Dispenser", "FlowerLamp", "LightBud", "LightBud", "Press", "Press", "Siren", "SporeBed",
	"Oven", "Oven", "Oven", "Cauldron", "Cauldron"]
## Постройки, у которых E уже работает и в ядре. У остальных сверяем только, кому E достанется.
const USABLE: Array[String] = ["Accumulator", "Barrel", "Blinker", "Burner", "Button", "ColorGlass", "Counter", "Delay",
	"Dispenser", "Ember", "FlowerLamp", "Latch", "Launcher", "Lever", "LightBud", "Mirror", "Pharos", "Plate", "Press",
	"RainbowCore", "Sensor",
	"Shutter", "SignalLamp", "Siren", "SporeBed", "Oven", "Cauldron", "Piano"]
## Что кладут в печку и в котёл, и то, что они не берут.
const SUPPLIES: Array[int] = [IDs.I.FLOUR, IDs.I.FLOUR, IDs.I.EGG, IDs.I.EGG, IDs.I.COAL, IDs.I.COAL, IDs.I.CHERRY, IDs.I.APPLE,
	IDs.I.COCONUT, IDs.I.MILK, IDs.I.MUSHROOM, IDs.I.SEED_SPRUCE, IDs.I.FLOWER, IDs.I.WHEAT, IDs.I.BREAD, IDs.I.COOKIE, IDs.I.CLAY]
## Цели E из Player и их имена — Deed из engine/src/world/touch.rs.
const DEEDS := {
	"door": "Door", "repair": "Repair", "dismantle": "Dismantle", "chest": "Open", "neuron": "Open", "storage": "Open",
	"bed": "Open", "spore_bed": "Collect", "press": "Collect", "load": "Load", "burner": "Use", "accumulator": "Use",
	"logic": "Use", "siren": "Use", "lens": "Use", "pharos": "Use", "gift": "Use", "beacon": "Launch",
}
const HELD: Array[int] = [IDs.I.NONE, IDs.I.NONE, IDs.I.NONE, IDs.I.STONE, IDs.I.SCRAP, IDs.I.COAL, IDs.I.COAL, IDs.I.COPPER_ORE,
	IDs.I.CRYSTAL, IDs.I.LENS, IDs.I.APPLE, IDs.I.BUCKET, IDs.I.SPORE_FIBER, IDs.I.FLOWER]
const PETALS: Array[int] = [IDs.I.PETAL_R, IDs.I.PETAL_G, IDs.I.PETAL_Y, IDs.I.PETAL_B, IDs.I.PETAL_M, IDs.I.PETAL_C, IDs.I.PETAL_W,
	IDs.I.PETAL_RAINBOW]
const BLOCKS: Array[int] = [IDs.T.STONE, IDs.T.STONE, IDs.T.GRASS, IDs.T.DIRT, IDs.T.MOSS, IDs.T.WATER, IDs.T.LAVA,
	IDs.T.LIGHT_DOOR, IDs.T.DOOR, IDs.T.DOOR_OPEN]
const SOIL: Array[int] = [IDs.T.GRASS, IDs.T.DIRT, IDs.T.MOSS]
const FUEL: Array[int] = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL]
## Отказы словами игры и их имена из engine/src/world/registry.rs и engine/src/paws.rs.
const WORDS := {
	"Далеко": "Far", "Занято": "Busy", "Пересекается с героем": "Hero",
	"В воде и в лаве": "Wet", "Тут тесно": "Cramped", "Воротам нужно место": "Cramped", "Кольцу": "Cramped",
	"Над ростком света": "Cramped", "Росток света сажают": "Soil", "Это часть базы": "Permanent",
	"Это постройка базы": "Permanent", "Это штука соседа": "Kept", "не пуст": "NotEmpty", "Это доска порта": "Shared",
	"Забрано": "Taken", "Рюкзак полон": "Dropped", "и линза": "Lens", "полна": "Full", "Ремонт": "Repaired",
	"Горелка жжёт топливо": "Unfit", "Бочке нужно": "Status", "дождя не бывает": "Status", "Бочка копит": "Status",
	"Нужно пустое ведро": "Status", "Сирена заряжается": "Status", "Сирене нужен": "Status", "Росток света растёт": "Status",
	"Темно: росток": "Status", "помят после": "Status", "Фонарик-цветок пуст": "Status", "другой лепесток": "Status",
	"Такой лепесток": "Status", "Сорвано": "Plucked", "новый цветок": "Herbarium", "Раздатчик с цветком": "Tied",
	"Цветок снят": "Untied", "Печка стоит": "Status", "Заложено!": "Stocked", "Не хватает": "Lacking",
	"Котёл варит": "Status", "Прошлая варка": "Status", "Садовница назвала": "Status", "Секретный рецепт этого": "Status",
	"Из твоей книги": "Status", "Это в котёл не": "Unfit", "Это дар другого": "Unfit", "В котле уже": "Repeated",
	"Котёл закипел": "Boiled", "В котле:": "Added", "Из котла снова": "Returned", " из 6. Дальше ": "Dim", "зажглась (": "Lit",
	"Чинят камнем": "Arm",
}

var _world: Node
var _game: Node
var _save: GDScript
var _machines: GDScript
var _plates: GDScript
var _items: GDScript
var _hero: Node2D
var _ears: Node   # engine/tools/sound_spy.gd
var _rng := RandomNumberGenerator.new()
var _yards: Array[Vector2i] = []
## Постройки, которых коснулось последнее действие.
var _touched: Array[Node] = []
var _said: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Классы игры обращаются к автозагрузкам: в режиме --script они есть только сейчас.
	_world = root.get_node("World")
	_game = root.get_node("Game")
	_save = load("res://scripts/core/save.gd")
	_machines = load("res://scripts/machines/machine_base.gd")
	_plates = load("res://scripts/machines/machine_plates.gd")
	_items = load("res://scripts/entities/item_entity.gd")
	_game.connect("notification", _heard)
	_world.blind = true
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	_game.player = _hero
	_game.local_player = _hero
	_game.players = [_hero]
	_ears = load("res://engine/tools/sound_spy.gd").install(self, _hero)
	var cases: Array = []
	for world: Array in WORLDS:
		var file := _build_world(world[0], world[1])
		if not _save.apply(_save.decode(file)):
			printerr("Игра не открыла свой файл: ", _save.last_error)
			quit(1)
			return
		var bag := _pack()
		var book := _open_book()
		var steps: Array = []
		for i in ACTIONS:
			steps.append(_step())
		cases.append({"file": file, "bag": bag, "book": book, "steps": steps})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var out := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if out == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	out.store_buffer(var_to_bytes(cases))
	var ok := out.get_error() == OK
	out.close()
	print("Постройки в лапах — %d миров по %d действий в %s" % [cases.size(), ACTIONS, OUTPUT])
	quit(0 if ok else 1)


## Рассказ постройки о себе бывает из нескольких строк, он считается за один.
func _heard(text: String, _color: Color) -> void:
	if text.contains("Припасы прошлой"):
		_said.append("Swapped")
		return
	for word: String in WORDS:
		if text.contains(word) and not (WORDS[word] == "Status" and _said.has("Status")):
			_said.append(WORDS[word])


## Книга рецептов этого котика. Настоящая лежит в профиле.
func _open_book() -> int:
	var Album: GDScript = load("res://scripts/core/recipe_album.gd")
	Album._load()
	Album._known = {}
	for land: String in Album.lands():
		if _rng.randf() < 0.5:
			Album._known[land] = true
	return Album.mask()


# ------------------------------------------------------------------ МИР

func _build_world(seed_value: int, biome: String) -> PackedByteArray:
	_rng.seed = seed_value + biome.hash()
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.time_of_day = 0.3   # день: коллекторы светят
	_game.game_time = 100.0
	_game.brew_state = _rng.randi_range(0, 3)
	_game.voyage.home_seed = 4242
	_game.core_arcs = 0
	_game.relay_active = false
	_game.objective_stage = 6   # о целях свободной игры молчим: их сверяет now_reference.gd
	_yards.clear()
	for number in YARDS:
		_yards.append(Vector2i(40 + 115 * number, 14))
		_lay(_yards[number])
	_save.title = ""
	# Почти весь гербарий уже собран: последний цветок приносит салют.
	_hero.inv.seen_items = {}
	for petal in PETALS:
		if _rng.randf() < 0.7:
			_hero.inv.seen_items[petal] = true
	return _save.encode(_save.gather())


## Двор: редкие блоки, маяки под лучами горелок и всё остальное вперемешку.
func _lay(corner: Vector2i) -> void:
	for y in range(-3, YARD.y + 1):
		for x in YARD.x:
			var id: int = BLOCKS[_rng.randi_range(0, BLOCKS.size() - 1)] if _rng.randf() < 0.13 else IDs.T.AIR
			_world.set_tile(corner.x + x, corner.y + y, id)
	for number in 3:
		# Купола соседних маяков пересекаются. Два маяка из трёх забрать нельзя.
		var at := corner + Vector2i(3 + number * 6, _rng.randi_range(3, 5))
		for x in 4:
			_world.set_tile(at.x + x, at.y, IDs.T.AIR)
		_furnish("Pharos", at + Vector2i(3, 0), {"lens": _rng.randf() < 0.6, "permanent": number > 0})
		_furnish("Burner", at, {"dir": 0, "burn_left": 60.0, "color": [6, 6, 6, 2, 5, 3, 4][_rng.randi_range(0, 6)],
				"permanent": number > 0, "turn_free": false})
	for i in CROWD:
		_furnish(KINDS[_rng.randi_range(0, KINDS.size() - 1)], _spot(corner), {})
	for kind in FARM:
		_furnish(kind, _spot(corner), {})


func _spot(corner: Vector2i) -> Vector2i:
	return corner + Vector2i(_rng.randi_range(-1, YARD.x), _rng.randi_range(-4, YARD.y))


## Поставить постройку, которая уже пожила: с начинкой, ссадинами и хозяином.
func _furnish(kind: String, c: Vector2i, own: Dictionary) -> void:
	if not _machines.place_machine(kind, c):
		return
	var m: Node = _world.machines[c]
	var state: Dictionary = m.save_state()
	state.merge(_filling(kind), true)
	if m.can_turn:
		state["dir"] = _rng.randi_range(0, m.turn_steps - 1)
	state["raid_stopped"] = _rng.randf() < 0.2
	# Остановленную мог подлечить зелёный маяк: целую чинят тоже.
	state["hp"] = _rng.randi_range(1, 10) * 10.0 if _rng.randf() < 0.7 else 100.0
	state["permanent"] = _rng.randf() < 0.1
	state["turn_free"] = state["permanent"] and _rng.randf() < 0.5
	state["kept"] = state["permanent"] and _rng.randf() < 0.5
	state.merge(own, true)
	m.load_state(state)


func _filling(kind: String) -> Dictionary:
	var amount := _rng.randi_range(0, 3)
	match kind:
		"Accumulator":
			return {"stored": amount * 20.0, "color": [1, 2, 4, 7][amount], "mode": _rng.randi_range(0, 1)}
		"Barrel":
			return {"water": [0.5, 1.0, 2.5, 4.0][amount]}
		"Burner":
			if amount == 3:
				return {"fuel": [[IDs.I.COAL, 12]], "color": 1, "burn_left": 60.0}
			var fuel := range(amount).map(func(i: int) -> Array: return [FUEL[i], _rng.randi_range(1, 6)])
			return {"fuel": fuel, "color": 1 << _rng.randi_range(0, 2), "burn_left": _rng.randi_range(0, 1) * 60.0}
		"Cauldron":
			var gifts: Array = load("res://scripts/core/brew.gd").COMMON.map(func(row: Array) -> int: return row[1])
			return {"pot": gifts.slice(0, amount), "brewing": _rng.randf() < 0.5, "job": 2.0, "last": gifts, "last_hits": amount}
		"Chest":
			return {"slots": range(amount).map(func(_i: int) -> Array: return _stack()),
					"owner_uid": _rng.randi_range(-1, 1) * 77, "stash": _rng.randf() < 0.3}
		"ColorGlass":
			return {"filter": _rng.randi_range(1, 6)}
		"Counter":
			return {"value": 1}
		"Dispenser":
			return {"gift": amount > 1}
		"Ember":
			return {"coal": [0, 3, 7, 8][amount], "color": 1 << _rng.randi_range(0, 2)}
		"FlowerLamp":
			return {"petal": _rng.randi_range(0, 8)}
		"Lever", "Sensor", "Plate":
			return {"on": amount > 1}
		"LightBud":
			var share := [0.0, 0.1, 0.1, 0.0, 0.2, 0.0, 0.0, 0.05]
			share.shuffle()
			return {"bloom": maxi(0, _rng.randi_range(-3, 8)), "grow": amount * 0.25, "share": share, "harvests": amount,
					"seen": amount > 1, "owner_uid": _rng.randi_range(-1, 1)}
		"Mirror":
			return {"half": amount > 1}
		"Oven":
			var parts: Array = load("res://scripts/machines/oven.gd").all_part_ids()
			var stock := {parts[amount]: amount, parts[0]: 2}
			if _rng.randf() < 0.6:
				# Припасов почти на все четыре закладки.
				for id: int in [IDs.I.FLOUR, IDs.I.EGG, IDs.I.COAL, IDs.I.CHERRY, IDs.I.APPLE, IDs.I.MILK, IDs.I.COCONUT]:
					stock[id] = _rng.randi_range(6, 9)
			return {"stock": stock, "in_work": {parts[1]: amount + 1}, "job": 1.0, "baking": _rng.randf() < 0.5,
					"bake": _rng.randi_range(0, 4), "in_oven": _rng.randi_range(0, 4)}
		"Pharos":
			return {"lens": amount > 1}
		"Press":
			return {"batch": [0, 0, 2, 2][amount], "queued": _rng.randi_range(0, 2), "job": amount * 2.5,
					"out_buf": maxi(0, _rng.randi_range(-6, 8))}
		"Siren":
			return {"charge": [0.0, 7.4, 19.995, 20.0][amount], "charging": amount == 1}
		"SporeBed":
			return {"tray": amount, "grow": amount * 1.5}
		"Storage":
			return {"port": Vector2i(5, 5)} if amount == 3 else {}
		"WormFeeder":
			return {"stock": [IDs.I.APPLE, IDs.I.CHERRY, IDs.I.PIE].slice(0, amount)}
	return {}


func _stack() -> Array:
	if _rng.randf() < 0.3:
		return [IDs.I.SEED_APPLE, _rng.randi_range(1, 9), 0x3421]
	return [_rng.randi_range(IDs.I.CHEST + 1, 60), _rng.randi_range(1, 99)]   # сундук в сундуке сбил бы с толку "spared"


## Рюкзак: просторный или забитый до последней ячейки.
func _pack() -> PackedInt64Array:
	var full := _rng.randf() < 0.4
	for i in _hero.inv.slots.size():
		var filled := full or _rng.randf() < 0.3
		_hero.inv.slots[i] = ItemStack.new(IDs.I.GLASS, 99) if filled else ItemStack.new()
		if _rng.randf() < 0.4:
			_hero.inv.slots[i] = ItemStack.new(SUPPLIES[_rng.randi_range(0, SUPPLIES.size() - 1)], _rng.randi_range(1, 9))
	return _bag()


# ------------------------------------------------------------------ ДЕЙСТВИЯ

func _step() -> Dictionary:
	_said.clear()
	_touched.clear()
	_ears.take()
	var before := _world.get_child_count()
	var act := _act()
	var drops: Array = []
	for i in range(before, _world.get_child_count()):
		var node: Node = _world.get_child(i)
		if node.get_script() == _items:
			drops.append(node)
	var things := drops.map(func(e: Node2D) -> Array: return [e.item_id, e.count, e.dna, e.global_position, not e.despawn])
	if act["do"] == "hit" and not _world.machines.has(act["cell"]):
		# Повезло ли предмету сломанной постройки, видно по последней вещи на земле.
		act["spared"] = not drops.is_empty() and drops[-1].item_id == act["item"]
	for e: Node2D in drops:
		e.free()
	for m: Node in _touched:
		if is_instance_valid(m) and m.is_queued_for_deletion():
			m.free()   # в игре — в конце кадра, вместе с ним гаснет лампа
	_world._light_door_wait = 0.0
	_world._beams_tick()
	return {
		"act": act,
		"said": _said.duplicate(),
		"sounds": _ears.take(),
		"drops": things,
		"bag": _bag(),
		"building": _building(_world.machines[act["cell"]]) if _world.machines.has(act["cell"]) else "",
		"buildings": "\n".join(_world.machines.values().map(_building)).hash(),
		"rays": _rays(),
		"core": [_game.core_arcs, _game.core_cell],
		"light": _world.light_at(act["cell"]),
		"doors": _world.tiles.count(IDs.T.DOOR_OPEN),
	}


## Случайное действие. Чаще всего герой ставит и крутит.
func _act() -> Dictionary:
	var all: Array = _world.machines.values().filter(func(m: Node) -> bool: return KINDS.has(m.kind))
	var m: Node = all[_rng.randi_range(0, all.size() - 1)]
	_touched.append(m)
	var c: Vector2i = m.cell
	match _rng.randi_range(0, 29):
		0, 1, 2, 3, 4, 5, 6, 7:
			if _rng.randf() < 0.7:
				c = _spot(_yards[_rng.randi_range(0, YARDS - 1)])
			var kind: String = KINDS[_rng.randi_range(0, KINDS.size() - 1)]
			while kind == "LightBud" and _rng.randf() < 0.95 and _world.get_tile(c.x, c.y + 1) not in SOIL:
				c = _spot(_yards[_rng.randi_range(0, YARDS - 1)])
			var act := _hold(_machines.machine_item_id(kind), c, 60.0)
			act["do"] = "hand"
			_hero._do_place(c, true)
			return act
		8, 9, 10, 11, 12:
			var act := _hold(IDs.I.NONE if _rng.randf() < 0.5 else IDs.I.STONE, c, 60.0)
			act["do"] = "take"
			_hero._try_pickup(c)
			return act
		13, 14, 15:
			var amount: float = [10.0, 45.0, 120.0, 0.0][_rng.randi_range(0, 3)]
			m.take_damage(amount)
			return {"do": "hit", "cell": c, "amount": amount, "item": _machines.machine_item_id(m.kind)}
		16:
			# Горелка сменила цвет: маяки перед ней то синеют, то гаснут, купола встают в другом порядке.
			var burners: Array = all.filter(func(b: Node) -> bool: return b.kind == "Burner" and b.burning())
			if not burners.is_empty():
				var burner: Node = burners[_rng.randi_range(0, burners.size() - 1)]
				burner.color = 6 if burner.color != 6 else 3
				_world.beams.mark_dirty()
				return {"do": "flame", "cell": burner.cell, "color": burner.color}
		17:
			# Светит ли солнце, огонёк узнаёт в своём кадре, а кадров здесь нет.
			if m.kind != "Ember":
				m.raid_stop()
				return {"do": "halt", "cell": c}
		18, 19, 20, 21, 22, 23, 24, 25, 26:
			return _use(c)
		27:
			# Правая кнопка или палец с киркой: по вещи — это E, а не работа для лап. Помятую налётом
			# чинят и по облачку над ней.
			var act := _hold(HELD[_rng.randi_range(0, HELD.size() - 1)], c, 60.0)
			var placing := _rng.randf() < 0.6
			_plates._frame = -1   # кадры здесь стоят, а лесенку табличек игра помнит до следующего
			act["do"] = "tap"
			act["placing"] = placing
			act["at"] = _cloud(m) if m.raid_stopped and act["slot"] % 2 == 0 else _world.cell_to_world(c)
			act["tap"] = _tap(act["at"], placing)
			return act
		28:
			# Дуг в ядре то не хватает, то горят все, а то и отсчёт уже идёт.
			_game.core_arcs = [0, 0x3F, 0x3F, _rng.randi_range(0, 0x3F)][_rng.randi_range(0, 3)]
			_game.relay_active = _rng.randf() < 0.3
			return {"do": "arcs", "cell": c, "arcs": _game.core_arcs, "relay": _game.relay_active}
	return {"do": "pack", "cell": c, "bag": _pack()}


## Середина облачка над помятой постройкой.
func _cloud(m: Node2D) -> Vector2:
	return m.global_position + _machines.MEND_PLATE.get_center() - Vector2(0.0, _plates.lift(m))


## Чем станет нажатие в этой точке: Tap из engine/src/world/touch.rs. Пусто — решают лапы. Камень для
## облачка котик берёт в лапу сам, а рюкзак здесь остаётся каким был.
func _tap(at: Vector2, placing: bool) -> String:
	var held: int = _hero.inv.selected
	var slots: Array = _hero.inv.slots.duplicate()
	var armed: bool = _hero._hand_mends()
	var answered: bool = _hero.take_to_mend(at, placing)
	var arms: bool = not armed and (_hero._hand_mends() or _said.has("Arm"))
	_hero.inv.selected = held
	_hero.inv.slots.assign(slots)
	_said.clear()
	if arms:
		return "Arm"
	if answered:
		return "Far"
	var target: Dictionary = _hero.use_target(at, placing)
	if not target.is_empty():
		return "Mend" if target["kind"] == "repair" else "Use"
	# «Подойди к двери» — про домик Мурграда, а домиков в этой выгрузке нет.
	return "Far" if placing and _hero._use_far(at).contains("Подойди ближе") else ""


## Нажать E у постройки и подержать. Курсор на ней, рядом или на двери неподалёку, и в долгом нажатии
## он иногда переходит дальше.
func _use(c: Vector2i) -> Dictionary:
	var item: int = HELD[_rng.randi_range(0, HELD.size() - 1)]
	if _rng.randf() < 0.4:
		var petal: int = PETALS[_rng.randi_range(0, PETALS.size() - 1)]
		var supply: int = SUPPLIES[_rng.randi_range(0, SUPPLIES.size() - 1)]
		item = {"Barrel": IDs.I.BUCKET, "Burner": IDs.I.COAL, "Dispenser": IDs.I.FLOWER, "Ember": IDs.I.COAL, "FlowerLamp": petal,
				"Pharos": IDs.I.LENS, "Press": IDs.I.SPORE_FIBER, "Oven": supply, "Cauldron": supply}.get(_world.machines[c].kind, item)
	var act := _hold(item, c, 34.0)
	act["do"] = "use"
	_hero.building_cell = c if _rng.randf() < 0.6 else _near(c)
	_hero._e_used = false
	_hero._dismantle_t = 0.0
	_hero._repair_cd = 0.0
	var steps: Array = []
	var hold: int = [1, 1, 1, 1, 2, 2, 30, 58][_rng.randi_range(0, 7)]
	for frame in hold:
		if frame > 0 and _rng.randf() < 0.04:
			_hero.building_cell = _near(c)
		var target: Dictionary = _hero.interact_target()
		var kind: String = target.get("kind", "")
		var deed: String = DEEDS.get(kind, "")
		var m: Node = target.get("node")
		if kind != "" and (deed == "" or m != null and m.kind not in KINDS or deed == "Load" and m.kind not in USABLE):
			break   # житель, дерево, канатка, печка: до них очередь в ядре ещё не дошла
		var step := {"aim": _hero.building_cell, "deed": deed, "cell": target.get("cell", Vector2i(-1, -1))}
		steps.append(step)
		if deed == "Open" or deed == "Use" and m.kind not in USABLE or deed == "Repair" and m.kind == "Ember":
			break
		if m != null and m not in _touched:
			_touched.append(m)
		_hero._repair_cd = maxf(0.0, _hero._repair_cd - DT)
		_hero._do_interact(DT, frame == 0)
		step["progress"] = _hero.task_progress
		_next_frame()
	_next_frame()
	act["steps"] = steps
	return act


## Кадры физики здесь стоят, а по ним горелка, накопитель и маяк узнают новое нажатие. Сдвигаем
## то, что они запомнили.
func _next_frame() -> void:
	for m: Node in _touched:
		for mark: String in ["_interact_frame", "_lamp_frame"]:
			if mark in m:
				m.set(mark, m.get(mark) - 1)


func _near(c: Vector2i) -> Vector2i:
	return c + Vector2i(_rng.randi_range(-2, 2), _rng.randi_range(-2, 2))


## Встать не дальше reach от клетки и взять в лапу вещь.
func _hold(item: int, c: Vector2i, reach: float) -> Dictionary:
	_hero.global_position = _world.cell_to_world(c) + Vector2(_rng.randf_range(-reach, reach), _rng.randf_range(-reach, reach))
	var slot: int = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
	var count: int = 0 if item == IDs.I.NONE else [1, 2, 9][_rng.randi_range(0, 2)]
	_hero.inv.selected = slot
	_hero.inv.slots[slot] = ItemStack.new(item, count)
	return {"cell": c, "hero": _hero.global_position, "slot": slot, "item": item, "count": count}


# ------------------------------------------------------------------ ЧТО ВЫШЛО

func _bag() -> PackedInt64Array:
	var out := PackedInt64Array([_hero.inv.selected])
	for slot: ItemStack in _hero.inv.slots:
		out.append_array([slot.id, slot.count, slot.dna])
	return out


func _building(m: Node) -> String:
	var line := "%s %d %d, %d, %s of %s, %s %s %s %s" % [m.kind, m.cell.x, m.cell.y, m.dir, m.hp, m.max_hp, m.permanent,
			m.turn_free, m.kept, m.raid_stopped]
	match m.kind:
		"Accumulator":
			line += ", %d %d %s" % [m.color, m.mode, m.stored]
		"Barrel":
			line += ", %s" % m.water
		"Burner":
			line += ", %s %s %d %s" % [m.fuel, m.burn_left, m.color, m.enabled]
		"Button":
			line += ", %s %s" % [m.on, m.hold_left]
		"Cauldron":
			line += ", %s %s %s, %s %d" % [m.pot, m.brewing, m.job, m.last, m.last_hits]
		"Chest":
			line += ", owner %d" % m.owner_uid
		"ColorGlass":
			line += ", %d" % m.filter
		"Counter":
			line += ", %d" % m.value
		"Dispenser":
			line += ", %s" % m.gift
		"Ember":
			line += ", %d %d" % [m.coal, m.color]
		"FlowerLamp":
			line += ", %d" % m.petal
		"Latch", "Lever":
			line += ", %s" % m.on
		"LightBud":
			line += ", %s %d %d %d %d" % [m.progress, m.bloom, m.lit, m.lead(), m.harvests]
		"Mirror":
			line += ", %s" % m.half
		"Oven":
			line += ", %s %s, %d %d, %s %s, %s" % [_rows(m.stock), _rows(m._in_work), m.bake, m.in_oven, m.baking, m.job, m.progress]
		"Pharos":
			line += ", %d %s %s %s %s" % [m.color, m.lens, m.dome_up, m.dome_hp, m.lamp_off]
		"Press":
			line += ", %d %d %s %d %s" % [m.batch, m.queued, m.progress, m.out_buf, "сломан" if m.raid_stopped else m.status_text()]
		"Shutter":
			line += ", %d" % m.mode
		"Siren":
			line += ", %s %s" % [m.charge, m.charging]
		"SporeBed":
			line += ", %d %s %s %s" % [m.tray, m.grow, m.progress, m.lit]
	return line


func _rows(counts: Dictionary) -> Array:
	return counts.keys().map(func(id: int) -> Array: return [id, counts[id]])


func _rays() -> PackedInt32Array:
	var out := PackedInt32Array()
	for s in _world.beams.segments:
		out.append_array([s["from"].x, s["from"].y, s["to"].x, s["to"].y, s["dir"], s["color"], s["air"], int(s.get("faint", false))])
	return out
