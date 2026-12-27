extends "res://tools/phantom_reference.gd"
## Эталон ADR-037: котик в гостях. В каждом крае он обходит домики: входит, лезет по лесенке, трогает вещи,
## спит на лежанке, покупает товар дня, болтает с хозяином и выходит. В ратуше сдаёт поручение города,
## а бывает, встаёт на крышу или на карниз её башни. По улице иногда бродят тени.
## В engine/target/rooms.bin — то же, что в phantom.bin, и после каждого кадра ещё дом, подсказка, жители,
## слова игры, ракеты салюта и что сделал бы щелчок рядом. То же самое повторяет
## engine/examples/verify_rooms.rs.
##
##     python3 -B tools/ci_tool.py res://tools/rooms_reference.gd --quit-after 2

const ROOMS_OUTPUT := "res://engine/target/rooms.bin"
## Номер смены в каждом крае: в кратные четырём одна из лавок Города продаёт редкость.
const DAYS: Array[int] = [5, 9, 2, 8, 14, 3, 7, 31]
const HOURS: Array[float] = [0.2, 0.3, 0.45, 0.62, 0.67, 0.9, 0.02]
## Припасы для печи пекарни и всякая всячина: рюкзак бывает полон.
const PANTRY: Array[int] = [IDs.I.FLOUR, IDs.I.EGG, IDs.I.CHERRY, IDs.I.APPLE, IDs.I.COCONUT, IDs.I.MILK, IDs.I.COAL, IDs.I.STONE,
	IDs.I.GLASS, IDs.I.LOG]
## Дома Города по делу: котик обходит их по очереди.
const ROUND: Array[String] = ["toys", "hall", "bakery", "green", "fish", "bank", "home"]
## О новом дне, ночи, ниндзя и подарках жителей клиент узнаёт иначе.
const OTHERS: Array[String] = ["День ", "Ночь", "Рассвет", "Пришли котики-ниндзя", "Чары треснули", "Звёздочка воткнулась",
	"Звёздочка ниндзя рассеяла тень", "Мятка дарит росток света", "Жители теперь знают тебя", "Лавка в Мурграде"]
## Начало того, что игра говорит о сне, по порядку `Plight` ядра.
const SLEEP: Array[String] = ["Котик устал и зевает", "Котик засыпает на ходу", "Котик свалился с ног", "Мур-р… Котик уснул",
	"Котик ещё бодрый", "Котик выспался", "Котик проснулся, но не выспался", "Котик проснулся раньше времени"]

var _notes: Array[String] = []
## Имена жителей: что они говорят, игра повторяет в ленте.
var _names: Array[String] = []
var _interiors: GDScript
var _houses: GDScript
var _hud: GDScript
var _biome := ""
## Куда идёт котик: точка на карте комнаты и этаж. Без цели этаж −1.
var _spot := 0.0
var _storey := -1
var _rest := 0
var _tap := 0
## Сколько вещей он ещё тронет в этом доме и сколько домов обошёл.
var _curious := 0
var _visits := 0
## Какие вещи он уже трогал: сначала он идёт к новым.
var _touched := {}
## Сколько приказов он ещё побудет на крыше.
var _perch := 0
var _fireworks: Node2D


func _run() -> void:
	# Секретики, рыбки и задание дня лежат в профиле того, кто снимает эталон, а телескоп открыл бы окно.
	var secrets: Array = [
		['Profile.read_flag("secrets", key)', 'Engine.get_meta("found").has(key)'],
		['Profile.write_flag("secrets", key)', 'Engine.get_meta("found")[key] = true'],
	]
	_interiors = _rewrite("res://scripts/entities/house_interior.gd", secrets + [
		["Game.wallet()", "0"],
		["UI.open_telescope(p)", "true"],
		['\t\t\t\tDailyTask.note("scope")', "\t\t\t\tpass"],
		['\t\t\tDailyTask.note("secret")', "\t\t\tpass"],
	])
	_rewrite("res://scripts/entities/player.gd", secrets)
	_rewrite("res://scripts/world/city_board.gd", [['DailyTask.note("errand")', "pass"]])
	_prepare()
	_fireworks = load("res://scripts/ui/firework_fx.gd").new()
	root.get_node("UI").fireworks = _fireworks
	_hud = load("res://scripts/ui/hud.gd")
	_houses = load("res://scripts/entities/village_house.gd")
	for npc: Dictionary in load("res://scripts/world/village.gd").NPCS:
		_names.append(npc["name"] + ":")
	_spend_nights(ROOMS_OUTPUT, "В гостях", 11000)
	_fireworks.free()


## Скрипт игры с заменами в тексте. Каждая должна найтись.
func _rewrite(path: String, swaps: Array) -> GDScript:
	var script: GDScript = load(path)
	for pair: Array in swaps:
		assert(script.source_code.contains(pair[0]), pair[0])
		script.source_code = script.source_code.replace(pair[0], pair[1])
	if script.reload() != OK:
		printerr("Не собрался ", path)
		quit(1)
	return script


func _hear(text: String, color: Color) -> void:
	super(text, color)
	for head in OTHERS + _names:
		if text.begins_with(head):
			return
	for i in SLEEP.size():
		if text.begins_with(SLEEP[i]):
			_notes.append("сон %d" % i)
			return
	_notes.append(text)


# ------------------------------------------------------------------ МИР

func _build_base(seed_value: int, biome: String, number: int) -> PackedByteArray:
	_save._clear_world_nodes()
	_biome = biome
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_threat.reset()
	_threat._rng.seed = _rng.randi()
	_length = 220 if biome == "city" else 60
	_game.day_number = DAYS[number]
	_game.time_of_day = HOURS[_rng.randi_range(0, 3)]
	_game.game_time = _rng.randf_range(300.0, 9000.0)
	Engine.set_meta("found", {})
	_storey = -1
	_rest = 0
	_tap = 0
	_curious = 4
	_visits = 0
	_perch = 0
	_game.city_board_key = ""
	_game.city_salute_key = ""
	_game.city_board_done = 4   # пятое поручение приносит звание
	_hero.vel = Vector2.ZERO
	_hero.hp = 90.0
	_hero.invuln = 0.0
	for i in _hero.inv.slots.size():
		var full: bool = _rng.randi_range(0, 5) > number % 3
		var item: int = PANTRY[_rng.randi_range(0, PANTRY.size() - 1)]
		_hero.inv.slots[i] = ItemStack.new(item, _rng.randi_range(1, 40)) if full else ItemStack.new()
	_hero.inv.selected = 0
	_hero.inv.seen_items = {}
	if number % 2 == 0:
		_hero.inv.mark_seen(IDs.I.CAULDRON)
	_hero.global_position = _porch(_world.village_houses[_rng.randi_range(0, _world.village_houses.size() - 1)])
	return _save.encode(_save.gather())


func _dress(number: int) -> Dictionary:
	_hero.quiet_finds = true   # «что это и зачем» клиент говорит сам, по `bag.seen`
	return super(number)


func _porch(house: Node2D) -> Vector2:
	return house.door_pos() + Vector2(0.0, 4.0)


## Куда теперь в гости. В других краях лавка одна, и котик заходит в неё через раз.
func _next_house() -> Node2D:
	var houses: Array = _world.village_houses
	var trade := ROUND[_visits % ROUND.size()]
	_visits += 1
	var next := houses.filter(func(house: Node2D) -> bool:
		return house.trade() == trade or _visits % 2 == 0 and _interiors.home_shop(house) != "")
	if not next.is_empty():
		houses = next
	return houses[_rng.randi_range(0, houses.size() - 1)]


## Над уступом дома, а в Городе — и над карнизом башни ратуши, куда котик обычно прилетает на крыльях.
func _roof(house: Node2D) -> Vector2:
	if _world.town_hall != null and _rng.randi_range(0, 1) == 0:
		var tower: Vector3 = _world.town_hall.tower_ledge()
		return Vector2(lerpf(tower.y, tower.z, _rng.randf()), tower.x - 24.0)
	var lines: Array = house.ledges()
	var line: PackedVector2Array = lines[_rng.randi_range(0, lines.size() - 1)]
	return (line[0] + line[line.size() - 1]) * 0.5 + Vector2(_rng.randf_range(-8.0, 8.0), -24.0)


## Раз в секунду, и три раза подряд: котика на улице относит к другой двери или на крышу, часы переводят,
## а к дому приходят тени.
func _order() -> Array:
	var lost: bool = _world.house_door_near(_hero.global_position, _houses.DOOR_REACH) == null
	_perch -= 1
	if _hero.house == null and _perch <= 0 and (_curious <= 0 or lost):
		_curious = _rng.randi_range(5, 9)
		var house := _next_house()
		var at: Vector2 = _porch(house) + Vector2(_rng.randf_range(-13.0, 13.0), 0.0)
		if _rng.randi_range(0, 3) == 0:
			at = _roof(house)
			_perch = 5
		_hero.global_position = at
		_hero.vel = Vector2.ZERO
		_hero._fall_from = -INF
		return ["move", at]
	match _rng.randi_range(0, 60):
		0:
			_game.time_of_day = HOURS[_rng.randi_range(0, HOURS.size() - 1)]
			return ["clock", _game.time_of_day]
		1:
			return [] if get_nodes_in_group("phantom").size() > 2 else _beckon(Vector2i(14, 6))
	return []


# ------------------------------------------------------------------ КОТИК

func _prowl() -> void:
	_hero._void_e_prev = true   # E мимо вещей открыла бы рюкзак
	for key: Key in KEYS:
		_held[key] = false
	_buttons[MOUSE_BUTTON_LEFT] = false
	_aim = _hero.global_position + Vector2(_rng.randf_range(-60.0, 60.0), _rng.randf_range(-60.0, 60.0))
	_hero.test_input["mouse"] = _aim
	_held[KEY_E] = _tap > 0
	_tap -= 1
	if _rng.randi_range(0, 200) == 0:
		_hero.inv.selected = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
	if _hero.sleeping:
		_held[KEY_D] = _rng.randi_range(0, 80) == 0
		return
	_held[KEY_W] = _perch > 0 and not _hero.on_ground   # уступ выше прежнего ловит только с «вверх»
	_rest -= 1
	if _rest > 0:
		_held[KEY_SPACE] = _rng.randi_range(0, 60) == 0
		return
	if _hero.house == null:
		if _curious > 0:   # иначе ждёт, пока его отнесёт к другому дому
			_press()
		return
	if _storey < 0:
		_choose()
	_climb()


func _press() -> void:
	if _hero.house != null:
		_touched[_hero.house.interior.item_near(_hero.global_position).get("kind", "")] = true
	_tap = _rng.randi_range(1, 7)
	_rest = _tap + _rng.randi_range(3, 25)
	_storey = -1


## Выбрать вещь, дверь, хозяина или место на лесенке.
func _choose() -> void:
	var room: Node2D = _hero.house.interior
	var things: Array = room.items
	if _curious <= 0:
		_spot = room.door_c * 16.0 + 8.0
		_storey = 0
		return
	_curious -= 1
	var fresh := things.filter(func(it: Dictionary) -> bool: return not _touched.has(it["kind"]))
	if not fresh.is_empty() and _rng.randi_range(0, 3) > 0:
		things = fresh
	var pick := _rng.randi_range(-2, things.size() - 1)
	if pick == -2:
		_spot = room.host_c * 16.0 + 8.0 + _rng.randf_range(-14.0, 14.0)
		_storey = 0
	elif pick == -1:
		_spot = _rng.randf_range(24.0, room.cols * 16.0 - 24.0)
		_storey = _rng.randi_range(0, room.floors - 1)
	else:
		var it: Dictionary = things[pick]
		_spot = (float(it["c"]) + float(it["w"]) * 0.5) * 16.0 + _rng.randf_range(-15.0, 15.0)
		_storey = int(it["f"])


## Дойти до места: на другой этаж — по лесенке. По дороге котик то подпрыгнет, то повиснет.
func _climb() -> void:
	var room: Node2D = _hero.house.interior
	var at: Vector2 = _hero.global_position - room.global_position
	var floor_y: float = room.floor_y(_storey) - 11.0
	var level: bool = absf(at.y - floor_y) < 2.0
	var goal := _spot
	if not level and room.ladder_c >= 0:
		goal = room.ladder_c * 16.0 + 8.0
		if absf(goal - at.x) < 7.0 and _rng.randi_range(0, 25) > 0:
			_held[KEY_W] = at.y > floor_y
			_held[KEY_S] = at.y < floor_y
	var span: Vector2i = room.span_of(room.floor_of(_hero.global_position))
	goal = clampf(goal, span.x * 16.0 + 7.0, span.y * 16.0 - 7.0)
	var gap := goal - at.x
	_held[KEY_A] = gap < -2.0
	_held[KEY_D] = gap > 2.0
	_held[KEY_SHIFT] = absf(gap) > 90.0 and _curious % 2 == 0
	if level and _rng.randi_range(0, 90) == 0:
		_held[KEY_SPACE] = true
	if absf(gap) <= 2.0 and (level or room.ladder_c < 0):
		_press()


## Котик в гостях, жители и слова игры. Щёлкают каждый кадр в другое место у котика.
func _extra() -> Array:
	var room: Node2D = _hero.house.interior if _hero.house != null else null
	var door = _world.house_door_near(_hero.global_position, _houses.DOOR_REACH)
	var host: Dictionary = _hero.interact_target() if room != null else {}
	var hint := ""
	if room != null:
		hint = room.hint_at(_hero.global_position, host.get("pos", Vector2.INF))
	elif door != null:
		hint = _door_hint(door)
	var number := int(roundf(_game.game_time * 60.0))
	var at: Vector2 = _hero.global_position + Vector2(number * 37 % 121 - 60, number * 53 % 101 - 60)
	var tap := 0
	if room != null or door != null:
		tap = int(not _hero.use_target(at, number % 2 == 0).is_empty())
	var folk := ""
	for cat: Node2D in _world.village_npcs:
		folk += "%s %s %d %d %s\n" % [_point(cat.global_position), _bits(cat.walk_anim), cat.facing, int(cat.show_name),
				cat.say_text if cat.say_t > 0.0 else ""]
	var out: Array = [_world.village_houses.find(_hero.house), hint, tap, _hero.on_ground, _hero.climbing, _hero.facing,
			_hero.invuln, _hero.sleeping, _world.explored.count(1), folk, "\n".join(_notes.filter(_is_told.bind(room != null))),
			"\n".join(_fireworks.rockets.map(func(r: Dictionary) -> String: return "%s %d" % [_point(r["p"]), r["seed"]]))]
	_notes.clear()
	_fireworks.rockets.clear()
	return out


## На улице вещи и жители говорят и о том, что сверяют другие системы.
func _is_told(words: String, inside: bool) -> bool:
	return inside or words.begins_with("Салют над ратушей") or words.begins_with("Секретик! На башне")


## Что плашка скажет у двери (HUD._hint_for).
func _door_hint(door: Node2D) -> String:
	var owner: int = door.owner_index()
	if owner == _houses.BAKERY:
		return _hud.HINT_BAKERY
	if owner == _houses.TOWN:
		return _hud.town_door_hint(door.trade())
	if owner < 0:
		return _hud.HINT_HOUSE_HOME
	var line: String = _hud.HINT_HOUSE_SHOP if _interiors.home_shop(door) != "" else _hud.HINT_HOUSE_IN
	return line % load("res://scripts/world/village.gd").shown_name(owner)
