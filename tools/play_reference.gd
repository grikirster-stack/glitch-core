extends "res://tools/load_reference.gd"
## Эталон ADR-037: игрок в живом мире. В каждом крае инструмент строит в небе запертую комнату —
## холмы, руда, пруд, двери, схемы на лучах, — ставит туда котика, пишет файл и открывает его.
## Дальше котик кадр за кадром бегает, копает, строит, крутит и забирает постройки, рубит, трясёт
## и сажает растения, черпает воду и подбирает вещи, а мир живёт.
## В engine/target/play.bin — файлы, ввод и что вышло после каждого кадра. То же самое повторяет
## engine/examples/verify_play.rs.
##
##     python3 -B tools/ci_tool.py res://tools/play_reference.gd --quit-after 2

const PLAY_OUTPUT := "res://engine/target/play.bin"
const ROOM := Vector2i(58, 21)
## Порядок бит — engine/examples/verify_play.rs.
const KEYS: Array[Key] = [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SPACE, KEY_SHIFT]
const SOFT: Array[int] = [IDs.T.DIRT, IDs.T.SAND, IDs.T.GRASS, IDs.T.LEAVES, IDs.T.STONE, IDs.T.COAL_ORE, IDs.T.COPPER_ORE]
const POCKETS: Array[int] = [IDs.I.BUCKET, IDs.I.BUCKET_WATER, IDs.I.APPLE, IDs.I.STONE, IDs.I.GLASS, IDs.I.LOG, IDs.I.LAMP,
	IDs.I.SHEATH, IDs.I.PLANK_WALL, IDs.I.DOOR, IDs.I.COAL, IDs.I.CRYSTAL, IDs.I.SPORE_FIBER, IDs.I.FLOWER, IDs.I.PETAL_Y,
	IDs.I.PETAL_RAINBOW, IDs.I.FLOUR, IDs.I.EGG, IDs.I.CHERRY, IDs.I.MILK]
## Рядом с остальными E открыла бы окно или позвала систему, которой в ядре ещё нет.
const TOUCHABLE: Array[String] = ["Accumulator", "Barrel", "Blinker", "Burner", "Button", "Collector", "ColorGlass", "Counter",
	"Delay", "Dispenser", "Ember", "FlowerLamp", "Latch", "Launcher", "Lever", "LightBud", "Mirror", "Mixer", "Pharos", "Piano",
	"Plate", "Press", "Prism", "RainbowCore", "Sensor", "Shutter", "SignalLamp", "Siren", "SporeBed", "Oven", "Cauldron",
	"CatBed", "Dynamite"]
## Лепестками правая кнопка вшивает нитку света в нашивку, а нашивки в ядре ещё нет.
const PETALS: Array[int] = [IDs.I.PETAL_R, IDs.I.PETAL_G, IDs.I.PETAL_Y, IDs.I.PETAL_B, IDs.I.PETAL_M, IDs.I.PETAL_C, IDs.I.PETAL_W,
	IDs.I.PETAL_RAINBOW]
const GROVE: Array[String] = ["sakura", "apple", "bush", "rubber", "wheat", "palm", "spruce", "mushroom", "nest", "cow", "boletus"]
## Порядок видов — `Shadow::ALL` ядра.
const SHADES: Array[String] = ["echo", "swarm", "shade", "burrower", "doppel"]
## Начало того, что игра говорит о канатке, и номер `Lift` ядра.
const LIFT_WORDS: Dictionary[String, int] = {
	"Ты в гондоле": 1,
	"Гондола едет — ": 2,
	"Гондола едет к этой опоре": 3,
	"К опоре не идёт канат": 4,
	"Гондолу вешают у опоры с канатом: две опоры и трос": 4,
	"На этом канате нет гондолы": 5,
	"Канат натянут": 6,
	"Рядом нет второй опоры": 7,
	"Опора стоит. Поставь вторую": 7,
	"Эти опоры уже связаны": 8,
	"К опоре уже идут два каната": 9,
	"Опоры уже на одном канате": 10,
	"Далеко: канат": 11,
	"Гондоле не пройти": 12,
	"Опора рядом есть": 13,
	"Гондола на канате! E": 14,
	"Гондола на канате! Она возит": 18,
	"Ящик заказа у опоры": 19,
	"Гондолу вешают у опоры с канатом: наведи": 15,
	"Далеко": 16,
	"На этом канате уже есть гондола": 17,
}
const LIFT := 100
const ROPED := 6

var _held := {}
var _buttons := {}
var _aim := Vector2.ZERO
var _drag := Vector2.ZERO
var _aim_left := 0
var _works := false
## Ходов теней с начала выгрузки. По ним стареет то, что они запомнили.
var _moves := 0
## Что игра в этом кадре сказала о самом котике: номер `Plight` ядра. 0 — ничего.
var _told := 0
## Сколько раз котика подбросил трамплин, и он в числах сразу после своего хода: к концу кадра под лапы
## могла натечь вода, а санки — вернуться из мешка.
var _launches := 0
var _ride: Array = []
## Что игра в этом кадре сказала о ядре, по биту на каждое слово.
var _sparkled := 0
## Были ли капли и кляксы «Плюха» к началу кадра: новая капля полетит со следующего.
var _splashing := false
## Сколько секунд живёт каждая комната.
var _seconds := 24
## Следы на экране: радужный след кота и столб над ядром светят, и тени их видят. Здесь их нет.
var _fx: Node2D = null


func _run() -> void:
	_prepare()
	_play_rooms(PLAY_OUTPUT, "Игрок в живом мире")


func _play_rooms(output: String, title: String) -> void:
	var rooms: Array = []
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	for i in biomes.size():
		_rng.seed = 7000 + i
		seed(7000 + i)   # этим случаем игра подбрасывает выпавшие вещи
		_threat._rng.seed = 7000 + i   # а этот уходит в файл комнаты: без него каждый запуск снимал бы новую ночь
		var file := _build_room(SEEDS[i % SEEDS.size()], biomes[i], i % 2 == 1)
		if not _open(file):
			return
		var room := _dress(i)
		room["file"] = file
		room["book"] = _open_book()
		room["skills"] = Skills.pack(_hero.skills)
		room["seconds"] = _play()
		room["lived"] = var_to_bytes(_save.gather())
		room["read"] = _hero.recipe_book()
		room.merge(_sum_up())
		rooms.append(room)
	print("%s — %d комнат по %d кадров, кадр %d мкс" % [title, rooms.size(), _seconds * 60,
			_spent / (rooms.size() * _seconds * 60)])
	_finish(output, {"rooms": rooms, "tires": _game.fatigue_on()})


## За рюкзаком нового котика игра следит с первого же кадра: поднятая шкатулка теней открывается сразу.
func _open(file: PackedByteArray) -> bool:
	if not super(file):
		return false
	_threat._bind_inventory()
	return true


## Записать что-то своё после кадра и отдать записанное в конце секунды.
func _note_frame() -> void:
	pass


func _noted() -> Dictionary:
	return {}


## Что ещё сверить, когда комната сыграна.
func _sum_up() -> Dictionary:
	return {}


## Книга рецептов этого котика: в каких краях он уже сварил зелье. Настоящая лежит в профиле.
func _open_book() -> int:
	var Album: GDScript = load("res://scripts/core/recipe_album.gd")
	Album.forget()
	Album._load()
	Album._known = {}
	for land: String in Album.lands():
		if _rng.randi_range(0, 2) > 0:
			Album._known[land] = true
	return Album.mask()


# ------------------------------------------------------------------ КОМНАТА

## garden — построек мало, а растений и семечек много.
func _build_room(seed_value: int, biome: String, garden: bool) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_game.time_of_day = _rng.randf()
	_game.day_number = 1
	_game.game_time = _rng.randf_range(300.0, 9000.0)
	_game.light_blooms = _rng.randi_range(0, 1)
	_game.brew_state = _rng.randi_range(0, 3)
	var home: int = SEEDS[_rng.randi_range(0, 2)]
	_game.voyage.home_seed = seed_value if biome == "meadow" else home   # дом всегда на лугу
	var room := Rect2i(_free_sky(), ROOM)
	for y in range(room.position.y, room.end.y):
		for x in range(room.position.x, room.end.x):
			_world.set_tile(x, y, IDs.T.AIR if room.grow(-1).has_point(Vector2i(x, y)) else IDs.T.BEDROCK)
	_furnish(room.grow(-1), 6 if garden else 40)
	_plant_room(room.grow(-1), 1 if garden else 4)
	for i in 14:
		var stack := ItemStack.new(POCKETS[_rng.randi_range(0, POCKETS.size() - 1)], _rng.randi_range(1, 30))
		var e: Node2D = _items.drop(stack.id, stack.count, _world.cell_to_world(_inside(room)))
		e.despawn = _rng.randf() < 0.7
		e.age = [0.0, _rng.randf_range(280.0, 299.0)][_rng.randi_range(0, 1)]
	_hero.global_position = _world.cell_to_world(_inside(room))
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	_hero.perks = _rng.randi() & 0xFF
	for i in _hero.inv.slots.size():
		var id: int = POCKETS[_rng.randi_range(0, POCKETS.size() - 1)]
		if _rng.randi_range(0, 2) == 0:
			id = _machines.machine_item_id(CIRCUIT[_rng.randi_range(0, CIRCUIT.size() - 1)])
		_hero.inv.slots[i] = ItemStack.new(id, _rng.randi_range(1, 60)) if _rng.randi_range(0, 3) > 0 else ItemStack.new()
		if _rng.randi_range(0, 2) < (2 if garden else 1):
			id = SEEDS_OF[_rng.randi_range(0, SEEDS_OF.size() - 1)]
			var dna: int = load("res://scripts/entities/plant.gd").seed_memory(id, _dna()) if _rng.randi_range(0, 1) == 0 else 0
			_hero.inv.slots[i] = ItemStack.new(id, _rng.randi_range(1, 30), dna)
	# Под лапой — дары для котла: рецепт этого мира и, чуть дальше, какого-нибудь другого края.
	var Brew: GDScript = load("res://scripts/core/brew.gd")
	var lands: Array = load("res://scripts/world/biomes.gd").ORDER
	var gifts: Array = Brew.recipe(seed_value, biome) + Brew.land_recipe(_game.voyage.home_seed, lands[_rng.randi_range(0, 7)])
	for i in gifts.size():
		_hero.inv.slots[i] = ItemStack.new(gifts[i], _rng.randi_range(3, 30))
	_hero.inv.slots[_hero.inv.hotbar_size] = ItemStack.new(IDs.I.CLAW_PICK_CRYSTAL, 1)
	return _save.encode(_save.gather())


## Растения комнаты — взрослые, юные, ростки — и немного травы, чтобы было куда сажать.
func _plant_room(room: Rect2i, gap: int) -> void:
	for x in range(room.position.x, room.end.x):
		var y := room.position.y + 1
		while y < room.end.y - 1 and not _world.is_solid_cell(Vector2i(x, y)):
			y += 1
		if _world.get_tile(x, y - 1) != IDs.T.AIR or _world.machines.has(Vector2i(x, y - 1)):
			continue
		if _rng.randi_range(0, 2) > 0:
			_world.set_tile(x, y, [IDs.T.GRASS, IDs.T.DIRT, IDs.T.MOSS, IDs.T.SAND][_rng.randi_range(0, 3)])
		if _rng.randi_range(0, gap) == 0:
			var kind := GROVE[_rng.randi_range(0, GROVE.size() - 1)]
			var born: float = -2.0 if _rng.randi_range(0, 1) == 0 else _game.game_time - _rng.randf_range(0.0, 260.0)
			_world.add_planted(kind, x, y, born, _dna() if _rng.randi_range(0, 1) == 0 else 0, NICKS[_rng.randi_range(0, 2)])
	_game._ensure_flora()
	for i in _game.flora.size():
		_game.flora[i] = _rng.randi_range(0, _game.flora[i])


## Место под комнату, где генератор ничего не построил и не подвесил.
func _free_sky() -> Vector2i:
	while true:
		var at := Vector2i(_rng.randi_range(6, _world.W - ROOM.x - 6), 2)
		var room := Rect2i(at, ROOM).grow(3)
		var free := true
		for y in range(0, room.end.y):
			for x in range(room.position.x, room.end.x):
				free = free and _world.get_tile(x, y) == IDs.T.AIR and not _world.machines.has(Vector2i(x, y))
		for l: Vector3i in _world.lianas:
			free = free and not room.intersects(Rect2i(l.x, l.y, 1, l.z))
		if free:
			return at
	return Vector2i.ZERO


func _inside(room: Rect2i) -> Vector2i:
	while true:
		var c := room.position + Vector2i(_rng.randi_range(2, room.size.x - 3), _rng.randi_range(2, room.size.y - 3))
		if _world.get_tile_v(c) == IDs.T.AIR and _world.get_tile(c.x, c.y - 1) == IDs.T.AIR and not _world.machines.has(c):
			return c
	return Vector2i.ZERO


## Холмы с рудой, пруд с водой, лужа лавы, полки и двери в воздухе, постройки света.
func _furnish(room: Rect2i, circuit: int) -> void:
	var top := room.end.y - 6
	for x in range(room.position.x, room.end.x):
		if _rng.randi_range(0, 2) == 0:
			top = clampi(top + _rng.randi_range(-2, 2), room.end.y - 10, room.end.y - 3)
		for y in range(top, room.end.y):
			_world.set_tile(x, y, SOFT[_rng.randi_range(0, SOFT.size() - 1)])
	for number in 3:
		var corner := Vector2i(_rng.randi_range(room.position.x + 2, room.end.x - 8), room.end.y - 7)
		for y in range(corner.y, corner.y + 4):
			for x in range(corner.x, corner.x + 5):
				_world.set_tile(x, y, IDs.T.WATER if number > 0 else IDs.T.LAVA)
	for i in 60:
		var c := _inside(room)
		_world.set_tile(c.x, c.y, [IDs.T.GLASS, IDs.T.LOG, IDs.T.LIGHT_DOOR, IDs.T.LIGHT_DOOR, IDs.T.DOOR_OPEN][_rng.randi_range(0, 4)])
	for i in circuit:
		_build(CIRCUIT[_rng.randi_range(0, CIRCUIT.size() - 1)], _inside(room))
	for i in 6:
		_farm(_inside(room))
	# Плитки, печки и котлы — там, где котик ходит.
	for i in 14:
		var c := _inside(room)
		while not _world.is_solid_cell(c + Vector2i.DOWN) and c.y < room.end.y - 1:
			c.y += 1
		if _world.get_tile_v(c) == IDs.T.AIR:
			_build("Plate" if i < 8 else ["Cauldron", "Cauldron", "Oven"][i % 3], c)


# ------------------------------------------------------------------ ИГРА

func _play() -> Array:
	_world._lava_timer = 0.0
	_world.lava_ticks = 0
	for m in _world.machines.values():
		if not WORKING.has(m.kind) and m.get("_light") is Dictionary:
			_world.remove_light_source(m._light)
	for key: Key in KEYS + [KEY_X, KEY_E]:
		_held[key] = false
	_buttons = {MOUSE_BUTTON_LEFT: false, MOUSE_BUTTON_RIGHT: false}
	_hero.test_input = {"keys": _held, "mouse": Vector2.ZERO, "mouse_buttons": _buttons}
	_aim_left = 0
	_works = false
	_launches = 0
	# Кадры физики здесь стоят, и право правой кнопки «нажать, как E» решилось бы раз на всю игру.
	_hero._use_frame = Engine.get_physics_frames()
	_ears.take()
	_shades.dice.seed = 1
	_game._ensure_flora()   # в игре до первого хода котика хоть один кадр да пройдёт
	var out: Array = []
	for second in _seconds:
		var calls := _call_shades()
		var input := PackedFloat64Array()
		var tosses := PackedFloat64Array()
		var frames := PackedFloat64Array()
		var sounds: Array = []
		var hums: Array = []
		var shades := PackedFloat32Array()
		var ninjas := PackedFloat64Array()
		var wilds := PackedFloat64Array()
		for frame in 60:
			_decide()
			_let_go()
			_spare()
			var bits := 0
			for i in KEYS.size():
				bits |= int(_held[KEYS[i]]) << i
			bits |= int(_buttons[MOUSE_BUTTON_LEFT]) << 6 | int(_buttons[MOUSE_BUTTON_RIGHT]) << 7 | int(_held[KEY_X]) << 8 \
					| int(_held[KEY_E]) << 9 | int(_held.get(KEY_Q, false)) << 10
			input.append_array([bits, _aim.x, _aim.y, _hero.inv.selected, _hero.hp, _hero.fatigue])
			_told = 0
			_sparkled = 0
			var start := Time.get_ticks_usec()
			for e: Node2D in _whole_frame():
				tosses.append_array([e.vel.x, e.vel.y, e.count])
			_spent += Time.get_ticks_usec() - start
			_note_frame()
			sounds.append(_ears.take())
			hums.append(_ears.hums())
			frames.append_array([_hero.global_position.x, _hero.global_position.y, _hero.vel.x, _hero.vel.y, _hero.hp,
					_hero.air, _hero.fatigue, _told, _hero.mining_cell.x, _hero.mining_cell.y, _hero.mining_progress,
					_save._item_nodes().size()])
			frames.append_array(Array(_trace()) + _cabins() + _ride + _rainbow())
			shades.append_array(_all_shades())
			ninjas.append_array(_all_ninjas())
			wilds.append_array(_all_wilds())
		out.append({
			"calls": calls,
			"shades": shades,
			"ninjas": ninjas,
			"wilds": wilds,
			"input": input,
			"tosses": tosses,
			"frames": frames,
			"sounds": sounds,
			"hums": hums,
			"tiles": _world.tiles.duplicate(),
			"fluid": _world.fluid.duplicate(),
			"backs": _world.sheath.duplicate(),
			"explored": _world.explored.duplicate(),
			"buildings": "\n".join(_world.machines.values().map(_building)),
			"rays": _rays(),
			"loot": _things(),
			"hero": _hero_line(),
			"plants": _all_plants(),
			"graves": _all_graves(),
			"waters": _all_waters(),
			"critters": _all_critters(),
		}.merged(_noted()))
	return out


## Игра сказала о канатке: какой это `Lift` ядра.
func _hear_lift(text: String) -> void:
	for start: String in LIFT_WORDS:
		if not text.begins_with(start):
			continue
		# «Далеко» говорят и лапы, когда до клетки не достать, и постройка, которую крутят.
		var hangs: bool = _hero.inv.selected_stack().id == IDs.I.GONDOLA and _aim.distance_to(_hero.global_position) <= _hero.REACH
		if text != "Далеко" or hangs:
			_told = LIFT + LIFT_WORDS[start] + (LIFT * text.to_int() if LIFT_WORDS[start] == ROPED else 0)
		return


## Канатка в числах: в какой гондоле котик, сколько их едет и где они все.
func _cabins() -> Array:
	var moving := 0
	var at := Vector2.ZERO
	for cab: Dictionary in _world.cableway.cabins:
		moving += int(cab["st"])
		at += _world.cableway.cabin_floor(cab)
	return [_hero.riding, moving, at.x, at.y]


## Лыжник в числах: что у него под лапами, подбросило ли его, какая доля трюка прошла, куда спускается
## горка, уклон снежной крыши и на сколько горка ниже ступней.
func _rides() -> Array:
	if _hero.dead:
		return [0, 0, 0, 0, 0, 0]
	var launched: bool = _hero.ski_jumps != _launches
	_launches = _hero.ski_jumps
	var foot: Vector2 = _hero.foot_point()
	var stands: bool = _hero.on_ground
	return [_hero.ride_gear(), int(launched), _hero.ski_trick / _hero.SKI_FLIP_TIME if _hero.tricking() else 0.0,
			_world.slope_down_dir(foot) if stands else 0, _hero.roof_snow_dy(), roundf(_world.slope_sink(foot)) if stands else 0.0]


## Радужное ядро в числах: дуги, отсчёт сигнала, сколько раз он уходил, что о нём сказано, сколько
## света выпил кот и как он летит.
func _rainbow() -> Array:
	var out := [_game.core_arcs, _game.relay_timer if _game.relay_active else -1.0, _game.signal_sends, _sparkled,
			_game.cat_charge]
	for cat: Node2D in get_nodes_in_group("rainbow_cat"):
		return out + [cat.global_position.x, cat.global_position.y, cat.vel.x, cat.vel.y, cat.facing, int(cat.state), cat.quiet,
				_fx.cat_pts.size() if _fx != null else 0]
	return out + [0, 0, 0, 0, 0, 0, 0, 0]


## Правая кнопка — только там, где она дело ядра. Постройку, которая не крутится, она открывает,
## как E, — это решает клиент. Мячи, склянки, нашивки и ящик червя ждут своих систем.
func _let_go() -> void:
	var pointed: Node = _world.machines.get(_world.world_to_cell(_aim))
	var held: ItemStack = _hero.inv.selected_stack()
	var place: String = root.get_node("DB").item_place(held.id) if not held.is_empty() else ""
	var own: bool = place.get_slice(":", 0) in ["", "tile", "sheath", "bucket", "machine"] or place == "throw:star"
	var turns: bool = pointed == null or pointed.can_turn and pointed.kind != "RequestBox"
	if not turns or not own or held.id in PETALS:
		_buttons[MOUSE_BUTTON_RIGHT] = false


## Кого позвать к котику в начале секунды. Здесь теней выпускает только ночь.
func _call_shades() -> Array:
	return []


## Позвать тень на пол недалеко от котика. Пустой ответ — места не нашлось.
func _beckon(reach: Vector2i) -> Array:
	var c: Vector2i = _world.world_to_cell(_hero.global_position)
	for attempt in 200:
		var at := c + Vector2i(_rng.randi_range(-reach.x, reach.x), _rng.randi_range(-reach.y, reach.y))
		if _stands(at):
			var kind := SHADES[_rng.randi_range(0, 4)]
			_threat.telegraph(at, kind, _threat._seek_opts(kind, {}))
			return ["call", at, SHADES.find(kind)]
	return []


## Пусто, а под ногами пол.
func _stands(c: Vector2i) -> bool:
	return _world.in_bounds(c.x, c.y) and _world.get_tile_v(c) == IDs.T.AIR and _world.get_tile(c.x, c.y - 1) == IDs.T.AIR \
			and _world.is_solid_cell(c + Vector2i.DOWN)


## Здесь котик не гибнет: про это — tools/rest_reference.gd.
func _spare() -> void:
	if _hero.hp < 40.0:
		_hero.hp = _hero.max_hp()


## Тени в числах, как `Phantom::numbers` ядра. Сначала — сколько их.
func _all_shades() -> Array:
	var pack := get_nodes_in_group("phantom")
	var out: Array = [pack.size()]
	for p: Node2D in pack:
		out.append_array([SHADES.find(p.kind), p.state, p.global_position.x, p.global_position.y, p.vel.x, p.vel.y, p.facing,
				int(p.on_ground), p.hp, p.stun, int(p.frozen), p.jitter, p.pack_id, p.path.size() - p.path_i, p._forced_flee,
				p.approach_t, p._touch_s, p._breath, p.loot_fish])
	return out


## Кадр Godot целиком: сначала физика — гондолы, котик, вещи, тени, птицы и ниндзя, — потом мир.
## Возвращает вещи, которые выпали в этом кадре, и от лап, и от построек: двигаться они начнут со
## следующего.
func _whole_frame() -> Array:
	# Мешок ядро держит отдельно от вещей и двигает после них. В игре порядок — кто раньше выпал.
	var is_sack := func(e: Node2D) -> bool: return not e.bag.is_empty()
	var is_thing := func(e: Node2D) -> bool: return e.bag.is_empty()
	var before: Array = _save._item_nodes()
	before = before.filter(is_thing) + before.filter(is_sack)
	var built: Array = _world.machines.values()
	var stars := get_nodes_in_group("shuriken")
	var flasks := get_nodes_in_group("water_flask")
	var splash := get_first_node_in_group("bird_splash_fx")
	_splashing = splash != null and splash.is_physics_processing()
	_world.cableway._physics_process(FRAME)
	_move_hero()
	for e: Node2D in before:
		e._nap = 0   # дремота ждущих кучек берегла время GDScript, в ядре её нет
		e._physics_process(FRAME)
	var laid: Array = _save._item_nodes()
	_haunt(stars, flasks)
	# Останется ли от постройки, которую сломала тень, предмет, решает общий случай игры. Правило
	# сверено в registry, здесь такой вещи нет ни там, ни там. А ящик, который опрокинул дикий червь, цел всегда.
	var is_box_broken := built.any(func(m: Node2D) -> bool: return m.kind == "RequestBox" and m.hp <= 0.0)
	for e: Node2D in _save._item_nodes():
		if not laid.has(e) and e.bag.is_empty() and (e.item_id != IDs.I.REQUEST_BOX or is_box_broken) \
				and String(root.get_node("DB").item_place(e.item_id)).begins_with("machine:"):
			e.free()
	# Звёздочку, которая воткнулась в стену, случай не подбрасывает.
	var fresh: Array = _save._item_nodes().filter(func(e: Node2D) -> bool: return not before.has(e) and not e.pinned)
	# Конец кадра физики: снятое и съеденное исчезает по-настоящему.
	var cats := get_nodes_in_group("rainbow_cat") + get_nodes_in_group("bird")
	for node: Node in before + built + get_nodes_in_group("phantom") + get_nodes_in_group("cat_mob") + stars + cats + flasks:
		if node.is_queued_for_deletion():
			node.free()
	var count := current_scene.get_child_count()
	_frame()
	return fresh.filter(is_sack) + fresh.filter(is_thing) + _fallen(count)


## Ход котика.
func _move_hero() -> void:
	_hero._physics_process(FRAME)
	_ride = _rides()


## Ход теней, птиц, Большого Мура, котёнка, ниндзя, диких червей, звёздочек, радужного кота и склянок, потом капель и
## клякс, а за ними красных маяков: у маяков приоритет физики ниже.
func _haunt(stars: Array, flasks: Array) -> void:
	_shades.now_ms = _moves * 1000 / 60
	_moves += 1
	var ui: Node = root.get_node("UI")
	for foe: Node2D in get_nodes_in_group("phantom") + get_nodes_in_group("bird") + _mobs("GIANT") + _mobs("KITTEN") \
			+ _mobs("NINJA") + _mobs("WORM") + stars + get_nodes_in_group("rainbow_cat") + flasks:
		# Котёнок мяукает герою экрана, а экрана здесь нет.
		ui.player = _hero if foe.is_in_group("kitten") else null
		foe._physics_process(FRAME)
	ui.player = null
	if _splashing:
		get_first_node_in_group("bird_splash_fx")._physics_process(FRAME)
	for m: Node2D in _world.machines.values():
		if m.kind == "Pharos":
			m._physics_process(FRAME)


## Рубить растение рядом, иногда уводя с него курсор, или посадить семечко из лапы.
func _aim_garden(dig: bool) -> void:
	if dig:
		var grove: Array = _world.plants.filter(func(p: Node2D) -> bool:
			return p.alive and p.global_position.distance_to(_hero.global_position) < 90.0)
		if not grove.is_empty():
			_aim = grove[_rng.randi_range(0, grove.size() - 1)].global_position + Vector2(_rng.randf_range(-12.0, 12.0), -8.0)
			_drag *= 0.3
			_aim_left = 110
		return
	var kind: String = _world.seed_kind(_hero.inv.selected_stack().id)
	for attempt in 60 if kind != "" else 0:
		_aim = _hero.global_position + Vector2(_rng.randf_range(-5.0, 5.0), _rng.randf_range(-5.0, 5.0)) * 16.0
		if _world.seed_denial(kind, _world.world_to_cell(_aim)) == "":
			break


## У печки или котла рядом — взять в лапу что попало и нажать E.
func _visit_kitchen() -> void:
	for m: Node2D in _world.machines.values():
		if m.kind in ["Oven", "Cauldron"] and m.global_position.distance_to(_hero.global_position) < 43.0:
			_hero.inv.selected = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
			_aim = m.global_position
			_held[KEY_E] = true
			return


## Живой игрок: то идёт, то стоит и работает — держит кнопку, ведёт курсор, меняет вещь в лапе.
func _decide() -> void:
	if _rng.randi_range(0, 180 if _works else 50) == 0:
		_works = not _works
		_held[KEY_D] = not _works and _rng.randi_range(0, 9) < 6
		_held[KEY_A] = not _works and not _held[KEY_D]
		_held[KEY_SHIFT] = _rng.randi_range(0, 2) == 0
	_held[KEY_SPACE] = _rng.randi_range(0, 40) == 0 or (_held[KEY_SPACE] and _rng.randi_range(0, 12) > 0)
	_held[KEY_S] = _rng.randi_range(0, 90) == 0
	if _rng.randi_range(0, 80) == 0:
		_hero.inv.selected = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
		_aim_left = 0
	_aim_left -= 1
	# Копать и рубить тут больше нечего — берётся за другое место.
	if _buttons[MOUSE_BUTTON_LEFT] and _hero.dig_target(_aim).x < 0 and _hero._plant_aimed(_aim) == null:
		_aim_left = mini(_aim_left, _rng.randi_range(0, 6))
	if _aim_left <= 0:
		var dig: bool = _rng.randi_range(0, 9) < 6
		_buttons[MOUSE_BUTTON_LEFT] = dig
		_buttons[MOUSE_BUTTON_RIGHT] = not dig
		_aim_left = _rng.randi_range(30, 120) if dig else _rng.randi_range(3, 20)
		_drag = Vector2(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5)) if _rng.randi_range(0, 3) == 0 else Vector2.ZERO
		var near: Array = _world.machines.values().filter(func(m: Node2D) -> bool:
			return m.global_position.distance_to(_hero.global_position) < 80.0)
		var machine: bool = not dig and not near.is_empty() and _rng.randi_range(0, 2) == 0
		if machine:
			_aim = near[_rng.randi_range(0, near.size() - 1)].global_position
		for attempt in 0 if machine else 40:
			_aim = _hero.global_position + Vector2(_rng.randf_range(-5.5, 5.5), _rng.randf_range(-5.5, 5.5)) * 16.0
			if (_hero.dig_target(_aim).x >= 0) if dig else (_hero.place_denial(_world.world_to_cell(_aim)) == ""):
				break
		if not machine and _rng.randi_range(0, 3) > 0:
			_aim_garden(dig)
	_aim += _drag
	_held[KEY_X] = _world.machines.has(_world.world_to_cell(_aim)) and _rng.randi_range(0, 30) == 0
	_held[KEY_E] = _rng.randi_range(0, 40) == 0 or (_held[KEY_E] and _rng.randi_range(0, 40) > 0)
	if _world.plant_near(_hero.global_position, 34.0) != null:
		_held[KEY_E] = _rng.randi_range(0, 9) == 0
	if _rng.randi_range(0, 25) == 0:
		_visit_kitchen()
	_hero._void_e_prev = true   # E мимо построек открыла бы рюкзак
	for m: Node2D in _world.machines.values():
		if m.kind not in TOUCHABLE and m.global_position.distance_to(_hero.global_position) < 70.0:
			_held[KEY_E] = false
		# Кадры физики здесь стоят, а по ним постройки узнают новое нажатие.
		for mark: String in ["_interact_frame", "_lamp_frame"]:
			if mark in m:
				m.set(mark, m.get(mark) - 1)
	_hero.test_input["mouse"] = _aim
