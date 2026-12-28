extends "res://tools/now_reference.gd"
## Эталон ADR-037: «Кто стучит?». На лугах, у Большого дерева, котик проживает начало истории целиком: в сумерки
## колокольчик звонит сам, он отвечает — сразу, невпопад или лампой, — расспрашивает жителей, читает дневник, берёт
## росток света, сажает его и светит горелкой. То он слушается карточки «Сейчас», то делает своё: уходит в шахту и
## далеко от двора, крутит горелку, заставляет её луч, мнёт росток и чинит его. В каждом четвёртом мире — Снег: там
## стучать некому, а лампе отвечают, если котик читал письмо фонарщика.
## В engine/target/knock.bin — то же, что в now.bin, а у каждого дела ещё история: докуда она дошла, что сказала
## игра, какие удары прозвучали, что написано у колокольчика и какой свет видно. Повторяет это
## engine/examples/verify_knock.rs.
##
##     python3 -B tools/ci_tool.py res://tools/knock_reference.gd --quit-after 2

const KNOCK_OUTPUT := "res://engine/target/knock.bin"
## Сколько кадров горит и не горит лампа: позывной, он же дважды и то, что на него похоже.
const BLINKS: Array = [[24, 20, 24, 20, 60, 20], [24, 20, 24, 20, 60, 20], [24, 20, 24, 20, 60, 40, 24, 20, 24, 20, 60, 20],
	[24, 20, 60, 20], [24, 20, 24, 20, 24, 20, 60, 20], [24, 100, 24, 20, 60, 20]]
const SPECTACLE: Array[String] = ["knock_ding", "knock_dong", "knock_deep", "knock_purr"]
const ELDER := 0


## Куда рисует стук: ореолы и точки по порядку.
class Drawing:
	var list: Array = []

	func draw_texture_rect(_texture: Texture2D, rect: Rect2, _tile: bool, color: Color) -> void:
		list.append([true, rect.position, rect.size, color])

	func draw_rect(rect: Rect2, color: Color) -> void:
		list.append([false, rect.position, rect.size, color])


var _tech: Node
var _pen := Drawing.new()
## Копия звона, которая рисует в запись.
var _picture: Node2D
var _calm: GDScript
## Рычаг между горелкой и лампой: им мигают. Горелка — первая в списке.
var _switch := Vector2i(-1, -1)
var _lines: Array = []
var _knocks: Array = []
## Какие звуки записывать.
var _heeds := SPECTACLE


func _run() -> void:
	_prepare_story()
	_ask_worlds(KNOCK_OUTPUT, "История «Кто стучит?»", 160, 8)


func _prepare_story() -> void:
	_prepare_card()
	_tech = root.get_node("Tech")
	_game.connect("notification", func(text: String, _color: Color) -> void: _lines.append(text))
	# Перекличку и письма край знает, а карточка о них в ядре ещё молчит.
	load("res://scripts/world/roll_call.gd").staged = true
	_reword("res://scripts/world/farm_goal.gd", {"_part_turn(LetterGoal.step(p), _letter_day)": "false"})
	_calm = load("res://scripts/ui/glitch_fx.gd")
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	Recorder.pen = _pen
	_picture = Recorder.open_node("res://scripts/entities/knock_fx.gd", {
		"not PixelCanvas.can_draw()": "false",
		"dots(self, ": "dots(Pen.pen, ",
	}).new()


func _finish(path: String, data: Dictionary) -> void:
	super(path, data.merged({"gifts": _gifts()}))


## Росток под колокольчиком в разные секунды.
func _gifts() -> Array:
	var bell: Node2D = load("res://engine/tools/draw_recorder.gd").open_node("res://scripts/entities/yard_bell.gd").new()
	var out: Array = []
	for i in 40:
		_pen.list = []
		bell._t = _rng.randf_range(0.0, 900.0)
		bell._draw_gift()
		out.append([bell._t, _pen.list])
	bell.free()
	_picture.free()
	return out


func _land(number: int) -> String:
	return "snow" if number % 4 == 3 else "meadow"


func _settle(number: int) -> PackedByteArray:
	_tech.reset()
	_game.knock.reset()
	if number % 4 == 3:
		_tech.read_chapters = Array([], TYPE_INT, "", null) if number % 8 == 7 else Array([9], TYPE_INT, "", null)
	elif _rng.randi_range(0, 3) == 0:
		_tech.read_chapters = Array([1], TYPE_INT, "", null)
	return super(number)


func _yard() -> void:
	super()
	_switch = Vector2i(-1, -1)
	var camp: Vector2i = _world.beacon_cell
	for i in 60:
		var c := _ground(camp.x + _rng.randi_range(-30, 30)) - Vector2i(0, _rng.randi_range(5, 12))
		var row: Array = [c - Vector2i(1, 0), c, c + Vector2i(1, 0)]
		if row.any(func(at: Vector2i) -> bool: return _world.get_tile_v(at) != IDs.T.AIR or _world.machines.has(at)):
			continue
		if _place("Burner", row[0]) and _place("Lever", c) and _place("SignalLamp", row[2]):
			_switch = c
			_burners.push_front(c - Vector2i(1, 0))
		break


# ------------------------------------------------------------------ ДЕЛА

func _deed() -> Array:
	match _rng.randi_range(0, 27):
		0, 1, 2, 3, 4, 5, 6, 7, 8:
			return _obey()
		9, 10:
			return _ring()
		11:
			return _talk(_rng.randi_range(0, _game.village.size() - 1))
		12, 13, 14:
			return _hour([0.63, 0.66, 0.72, 0.9][_rng.randi_range(0, 3)])
		15, 16:
			return _morning()
		17, 18:
			return _blink()
		19:
			return _hurt()
		20:
			return _grow([0.0, 0.2, 0.7, 0.9999][_rng.randi_range(0, 3)])
		21, 22:
			return _go(_home())
		23, 24, 25:
			_game.game_time += 65.0
			_hud._bag_t -= 65.0
			return ["later", 65.0]
	return super()


func _wait_after(deed: Array) -> int:
	if deed[0] in ["ring", "blink", "morning", "clock"]:
		return [2, 16, 40, 90][_rng.randi_range(0, 3)]
	return super(deed)


## Сделать то, о чём просит карточка истории: так она проходит все свои шаги.
func _obey() -> Array:
	var item: int = maxi(0, _hud.card_icon)
	var at: Vector2 = _hud.card_at if _hud.card_at != Vector2.INF else _hero.global_position
	var c: Vector2i = _world.world_to_cell(at)
	match _hud.card_text:
		"Ответь на стук", "Загляни под колокольчик":
			return _ring()
		"Спроси, кто стучит":
			return _talk(ELDER)
		"Прочитай терминал":
			if _world.terminals.has(c):
				return _read(c)
		"Посади росток света":
			return _put("LightBud", item, _ground(_world.beacon_cell.x + _rng.randi_range(-26, 26)), 1)
		"Поставь горелку у ростка":
			var far: int = _rng.randi_range(1, 6)
			return _put("Burner", item, c + [Vector2i(far, 0), Vector2i(-far, 0), Vector2i(far, -far), Vector2i(far, -2)][_rng.randi_range(0, 3)], 0)
		"Сделай горелку":
			var recipe: Dictionary = root.get_node("DB").find_recipe_for(item)
			for id: int in recipe["in"]:
				_hero.inv.remove_id(id, recipe["in"][id])
			_hero.inv.add(item, 1)
			return ["craft", item]
		"Переставь горелку":
			if _world.machines.has(c):
				var m: Node = _world.machines[c]
				var before: Array = _save._item_nodes()
				m.fuel = []
				_hero._try_pickup(c)
				if m.is_queued_for_deletion():
					m.free()
				return ["shift", c, _tosses(before)]
		"Поверни горелку к ростку":
			for i in _burners.size():
				if _burners[i] == c:
					var m: Node = _world.machines[c]
					var bud: Vector2i = _bud_near(c)
					return _stoke_as(i, m.fuel.duplicate(true), m.burn_left, m.color, m.enabled, _world.beams.DIR.find((bud - c).sign()))
		"Положи уголь в горелку", "Включи горелку":
			for i in _burners.size():
				if _burners[i] == c:
					var m: Node = _world.machines[c]
					return _stoke_as(i, [[IDs.I.COAL, _rng.randi_range(1, 12)]], 20.0, 1, true, m.dir)
		"Убери блоки перед лучом":
			var way: Vector2i = _world.beams.DIR[_world.machines[c].dir]
			for step in range(1, 24):
				var wall: Vector2i = c + way * step
				if _world.is_solid_cell(wall) and not _world.machines.has(wall) and _world.get_tile_v(wall) != IDs.T.BEDROCK:
					_world.set_tile(wall.x, wall.y, IDs.T.AIR)
					return ["tile", wall, IDs.T.AIR]
		"Почини росток света":
			_world.machines[c].raid_restart()
			return ["mend", c]
	if _hud.card_text.begins_with("Накопай") or _hud.card_text.begins_with("Возьми из сундука"):
		var short: int = maxi(1, _hud.card_need - _hud.card_have)
		_hero.inv.add(item, short)
		return ["give", [[item, short]]]
	return ["rest"]


func _bud_near(c: Vector2i) -> Vector2i:
	var best := c
	var least := INF
	for m: Node2D in _world.machines.values():
		if m.kind == "LightBud" and Vector2(m.cell - c).length() < least:
			least = Vector2(m.cell - c).length()
			best = m.cell
	return best


## Поставить постройку из рюкзака рядом с этой клеткой. down — на сколько рядов ниже нужна земля.
func _put(kind: String, item: int, near: Vector2i, down: int) -> Array:
	for i in 40:
		var c := near + Vector2i(_rng.randi_range(-3, 3) if i > 0 else 0, -_rng.randi_range(0, 3) if down == 0 and i > 0 else 0)
		if down > 0:
			c = _ground(c.x)
		if kind == "LightBud" and load("res://scripts/machines/light_bud.gd").soil_denial(c) != "":
			continue
		if not _place(kind, c):
			continue
		_hero.nick = "Игрок"
		_hero._stamp_placed(kind, c)
		_hero.inv.remove_id(item, 1)
		if kind == "Burner":
			_burners.append(c)
		return ["raise", kind, c, item]
	return ["rest"]


func _read(c: Vector2i) -> Array:
	var before: Array = _save._item_nodes()
	_hero.global_position = _world.cell_to_world(c)
	_hero._read_terminal(c)
	return ["study", c, _hero.global_position, _tosses(before)]


## Что выпало из полного рюкзака и как подпрыгнуло: это случай.
func _tosses(before: Array) -> PackedFloat64Array:
	var tosses := PackedFloat64Array()
	for e: Node2D in _save._item_nodes():
		if not before.has(e):
			tosses.append_array([e.vel.x, e.vel.y, e.count])
	return tosses


## Котик у колокольчика нажимает E.
func _ring() -> Array:
	var bell: Node2D = _world.yard_bell
	if bell == null or not _world.yard_stands():
		return ["rest"]
	var before: Array = _save._item_nodes()
	_hero.global_position = _home()
	_hero._ring_bell(bell)
	return ["ring", _hero.global_position, _tosses(before)]


func _home() -> Vector2:
	var camp: Vector2 = _world.cell_to_world(_world.beacon_cell)
	return camp + Vector2(-11.0 + _rng.randf_range(-9.0, 9.0), -2.0)


## Спросить жителя. За наградой котик не приходит: она падает из полного рюкзака куда придётся.
func _talk(npc: int) -> Array:
	var ready: bool = _village.marker(_game.village, npc, _hero.inv) == "?"
	if ready or npc >= _world.village_npcs.size():
		return ["rest"]
	return ["talk", npc, load("res://scripts/core/tr.gd").shown(_game.village_talk(_hero, npc))]


func _hour(time: float) -> Array:
	if _world.beams.dirty:
		return ["rest"]
	_game.time_of_day = time
	return ["clock", time]


func _morning() -> Array:
	if _world.beams.dirty:
		return ["rest"]
	_game.day_number += 1
	_game.time_of_day = 0.12
	return ["morning", _game.day_number, 0.12]


func _go(at: Vector2) -> Array:
	_hero.global_position = at
	return ["move", at]


## Помигать лампой: рычаг щёлкает через столько кадров.
func _blink() -> Array:
	if _switch.x < 0 or not _world.machines.has(_switch) or not _world.machines.has(_burners[0]):
		return ["rest"]
	var fuel := _stoke_as(0, [[IDs.I.COAL, 12]], 20.0, 1, true, 0)
	if _rng.randi_range(0, 4) > 0:
		_hero.global_position = _world.cell_to_world(_switch - Vector2i(_rng.randi_range(-20, 20), 2))
	var spans: Array = BLINKS[_rng.randi_range(0, BLINKS.size() - 1)]
	for frames: int in spans:
		_world.machines[_switch].set_on(not _world.machines[_switch].on)
		for frame in frames:
			_frame()
		_hud._bag_t -= frames * FRAME
	return ["blink", _switch, spans, _hero.global_position, fuel]


func _stoke_as(number: int, fuel: Array, left: float, color: int, on: bool, dir: int) -> Array:
	var m: Node = _world.machines[_burners[number]]
	m.fuel = fuel
	m.burn_left = left
	m.color = color
	m.enabled = on
	m.dir = maxi(0, dir)
	m._lit = m.burning()   # иначе горелка решит, что её луч прежний
	m._lit_color = m.color if m._lit else 0
	_world.beams.dirty = true
	return ["burner", number, m.fuel.duplicate(true), m.burn_left, m.color, m.enabled, m.dir]


## Помять росток или остановить горелку, как это делает налёт.
func _hurt() -> Array:
	var buds: Array = _world.machines.values().filter(func(m: Node) -> bool: return m.kind == "LightBud" and not m.raid_stopped)
	if buds.is_empty():
		return ["rest"]
	var bud: Node = buds[_rng.randi_range(0, buds.size() - 1)]
	bud.raid_stopped = true
	return ["hurt", bud.cell]


func _grow(share: float) -> Array:
	var buds: Array = _world.machines.values().filter(func(m: Node) -> bool: return m.kind == "LightBud" and m.bloom == 0)
	if buds.is_empty():
		return ["rest"]
	var bud: Node = buds[_rng.randi_range(0, buds.size() - 1)]
	bud.grow = share
	bud.progress = share
	return ["grow", bud.cell, share]


# ------------------------------------------------------------------ ЧТО ВИДНО И СЛЫШНО

func _frame() -> void:
	_ears.take()
	super()
	if _world.yard_neighbour != null:
		_world.yard_neighbour._process(FRAME)   # облачко над крыльцом гаснет само
	_listen()


func _listen() -> void:
	var heard: PackedFloat64Array = _ears.take()
	for i in range(0, heard.size(), 5):
		var id: String = _ears.names[int(heard[i])]
		if _heeds.has(id):
			_knocks.append([id, Vector2(heard[i + 1], heard[i + 2]) if is_finite(heard[i + 1]) else NEVER, heard[i + 3], heard[i + 4]])


func _ask(touch: bool) -> Array:
	return super(touch) + [_story()]


## История в эту минуту: запись, слова игры, удары, надпись у колокольчика, конверт и свет.
func _story() -> Array:
	var knock: RefCounted = _game.knock
	var near: Node2D = _world.yard_neighbour
	var said: String = near.say_text if near != null and near.say_t > 0.0 else ""
	_calm.calm = _rng.randi_range(0, 3) == 0
	var is_calm: bool = _calm.calm
	var light := _light()
	_calm.calm = false
	var out := [knock.save_state(), _lines.duplicate(), _knocks.duplicate(), knock.bell_hint(),
			knock.gift_waits() and _world.yard_stands(), knock.diary_cell(), knock.diary_goes_on(), said, is_calm, light]
	_lines.clear()
	_knocks.clear()
	return out


func _light() -> Array:
	_pen.list = []
	if _chimes.playing():
		for field in ["soft", "_lamps", "_pool_at", "_lamp", "_pool", "_rings"]:
			_picture.set(field, _chimes.live.get(field))
		if _calm.calm:   # с «Меньше глитча» кругов не заводят, а здесь её включили только сейчас
			var none: Array[float] = []
			_picture._rings = none
		_picture._draw()
	return _pen.list
