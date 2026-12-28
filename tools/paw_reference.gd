extends "res://tools/knock_reference.gd"
## Эталон ADR-037: «Кто позвал первым?». У озера в разных краях котик проживает историю лапы: вечером падает
## звёздочка, раскрывается первый цветок, лапа просит лепесток, и роща за озером получает имя. Дальше — голоса двора:
## котик показывает новые лепестки, тычет в головы и в рисунок места, отходит и подходит, играет песенки на пианино,
## светит горелкой на воду, а ночью встречает Гостя. Между этим он делает всё то же, что в knock_reference.gd.
## В engine/target/paw.bin — то же, что в knock.bin, а у каждого вопроса ещё озеро: что упало, проснулось и названо,
## где лапа, что на её плашке и как она нарисована. Повторяет это engine/examples/verify_paw.rs.
##
##     python3 -B tools/ci_tool.py res://tools/paw_reference.gd --quit-after 2

const PAW_OUTPUT := "res://engine/target/paw.bin"
const LANDS: Array[String] = ["meadow", "snow", "meadow", "forest", "meadow", "mushroom", "city", "bones"]
const HERE := "res://scripts/world/star_echo_"
const NOWHERE := Vector2i(-1, -1)
const FUELS: Array[int] = [IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL]

## Рисунок озера: у каждого мира своя запись.
var _canvas: RefCounted
var _herbarium: GDScript
var _pianos: Array[Vector2i] = []
## Горелки над водой: их номера в _burners.
var _lamps: Array[int] = []
## Ростки с горелкой в одном ряду: клетка ростка, номер горелки и куда ей светить.
var _sprouts: Array = []
## В каждом втором мире тихо: идёт первая ночь — ни ниндзя, ни налёта, — и котик не отходит от озера. Сюда и прилетает
## Гость.
var _quiet := false
## Сколько раз что случилось.
var _told := {"тянется лапа": 0, "выросла роща": 0, "Голосов теперь": 0, "Гость во сне": 0, "солнечного зайчика": 0}


func _run() -> void:
	_herbarium = load("res://scripts/core/herbarium.gd")
	_prepare_story()
	_heeds = SPECTACLE + (["cat_meow", "bird_splash"] as Array[String])
	_ask_worlds(PAW_OUTPUT, "История «Кто позвал первым?»", 200, 12)
	print("Сколько было: ", _told)


## Лапа рисует в запись, а показывают на неё там, где скажет инструмент.
func _wake_lake(scene: Node2D) -> void:
	for name: String in ["art", "guest"]:
		_rewrite(HERE + name + ".gd", [["c: Node2D", "c"], ["not PixelCanvas.can_draw()", "false"]])
	for name: String in ["glint", "choir"]:
		_rewrite(HERE + name + ".gd", [["c: Node2D", "c"]])
	_rewrite("res://scripts/world/star_echo.gd", [
		["const HIT := ", "var pen = self\nvar pointer := Vector2.ZERO\nconst HIT := "],
		["not PixelCanvas.can_draw()", "false"],
		["(self, ", "(pen, "],
		["glint.draw(self)", "glint.draw(pen)"],
		["\t\tdraw_line(", "\t\tpen.draw_line("],
		["_keys > 0 and PixelCanvas.can_draw()", "_keys > 0"],
		["StarEchoArt.draw_keys(piano, ", "StarEchoArt.draw_keys(pen, "],
		["p._mouse_pos()", "pointer"],
	])
	super(scene)


func _land(number: int) -> String:
	return LANDS[number % LANDS.size()]


func _settle(number: int) -> PackedByteArray:
	_canvas = load("res://engine/tools/draw_recorder.gd").new()
	_echo.pen = _canvas
	_game.light_blooms = 0
	_quiet = number % 2 == 1
	_compose()
	return super(number)


func _note_world(case: Dictionary) -> Dictionary:
	return case.merged({"lake": _canvas.pack()})


## Докуда история уже дошла: где ночью ходят ниндзя, она только начинается, а в тихих мирах роща поёт и ждёт новых
## имён.
func _compose() -> void:
	var song: RefCounted = _game.star_song
	song.load_state({}, false)
	_echo.reset()
	if not _quiet:
		return
	song.fallen = true
	song.awake = true
	song.color = _rng.randi_range(1, 7)
	song.beats = _rng.randi_range(2, 3)
	song.worked = [song.ALL_WORK, song.ALL_WORK, _rng.randi_range(0, 255) * 2][_rng.randi_range(0, 2)]
	for i in _rng.randi_range(0, 5):
		var fresh: Array = _fresh_colors()
		var color: int = fresh[_rng.randi_range(0, fresh.size() - 1)]
		var shape: int = song.next_shape(_rng.randi_range(0, 8))
		if shape > 0:
			song.learn(shape, color, song.compose(color, song.color, _rng.randi_range(2, 3)))


func _fresh_colors() -> Array:
	return range(1, 8).filter(func(color: int) -> bool: return _game.star_song.shape_for(color) < 0)


# ------------------------------------------------------------------ БЕРЕГ

func _yard() -> void:
	super()
	if _quiet:
		_game.day_number = 1
	_pianos.clear()
	_lamps.clear()
	_sprouts.clear()
	_fishery.ensure()
	_echo._find_bank()
	if _echo.bank == NOWHERE:
		return
	var bank: Vector2i = _echo.bank
	var palm: Vector2i = _echo.palm
	for i in 3:
		var c := _ground(bank.x + signi(bank.x - palm.x) * _rng.randi_range(0, 6)) - Vector2i(0, [0, 0, 3][i])
		if _place("Piano", c):
			_pianos.append(c)
			_world.machines[c].dir = _rng.randi_range(0, 7)
	for i in 3:
		var c := palm + Vector2i(_rng.randi_range(-7, 7), -_rng.randi_range(3, 8))
		if _place("Burner", c):
			_lamps.append(_burners.size())
			_burners.append(c)
	var soil: GDScript = load("res://scripts/machines/light_bud.gd")
	for i in 40:
		var c := _ground(bank.x + _rng.randi_range(-30, 30))
		var way := Vector2i([-1, 1][_rng.randi_range(0, 1)], 0)
		var is_open: bool = [1, 2].all(func(far: int) -> bool:
			return _world.get_tile_v(c + way * far) == IDs.T.AIR and not _world.machines.has(c + way * far))
		if _sprouts.size() < 4 and is_open and soil.soil_denial(c) == "" and _place("LightBud", c) and _place("Burner", c + way * 2):
			_sprouts.append([c, _burners.size(), _world.beams.DIR.find(-way)])
			_burners.append(c + way * 2)


# ------------------------------------------------------------------ ДЕЛА

func _deed() -> Array:
	if (_echo._guest_time > 0.0 or _echo._left > 0) and _rng.randi_range(0, 2) == 0:
		return ["listen"]
	match _rng.randi_range(0, 19 if _quiet else 23):
		0, 1, 2, 3, 4, 5:
			return _sing()
		6, 7, 8:
			return _carry()
		9:
			var shape := _rng.randi_range(1, 8)
			_game.star_song.remember(shape)
			return ["worked", shape]
		10, 11:
			return _play()
		12, 13:
			return _shine()
		14, 15:
			return _sprout()
		16:
			return _put("Rod", IDs.I.WORK_ROD, _echo.bank, 0) if _echo.bank != NOWHERE else ["rest"]
		17, 18:
			return _hour([0.66, 0.72, 0.8, 0.9][_rng.randi_range(0, 3)])
		19:
			if _quiet:
				return _go(_echo.global_position + Vector2(_rng.randf_range(-700.0, 700.0), -20.0))
	return super()


func _wait_after(deed: Array) -> int:
	match deed[0]:
		"listen":
			return _rng.randi_range(40, 150)
		"sing", "play":
			return [2, 16, 40, 90][_rng.randi_range(0, 3)]
		"shine":
			return [20, 100, 200][_rng.randi_range(0, 2)]
		"sprout":
			return [2, 16, 60][_rng.randi_range(0, 2)]
	return super(deed)


## Котик у лапы несколько раз нажимает E: то с лепестком, то без, показывает на неё, на голову, на рисунок места.
func _sing() -> Array:
	if _echo.bank == NOWHERE:
		return ["rest"]
	var paw: Vector2 = _echo.global_position
	var side := signi(_echo.bank.x - _echo.palm.x)
	var away: float = [_rng.randf_range(8.0, 45.0), _rng.randf_range(8.0, 45.0), _rng.randf_range(47.0, 84.0),
			_rng.randf_range(80.0, 140.0)][_rng.randi_range(0, 3)]
	_hero.global_position = paw + Vector2(side * away, -_rng.randf_range(4.0, 14.0))
	var presses: Array = []
	for i in _rng.randi_range(1, 4):
		var slot := _petal_slot()
		_hero.inv.selected = slot
		var aim := _aim()
		_hero.building_cell = aim
		_echo.pointer = _world.cell_to_world(aim)
		var is_paw: bool = _hero.interact_target().get("kind") == "star_echo"
		if is_paw:
			_echo.interact(_hero)
			_listen()
		var frames: int = [0, 1, 12, 40][_rng.randi_range(0, 3)]
		for frame in frames:
			_frame()
		_hud._bag_t -= frames * FRAME
		presses.append([slot, aim, is_paw, frames])
	return ["sing", _hero.global_position, presses]


## Чаще всего в лапке лепесток, которого лапа ещё не видела.
func _petal_slot() -> int:
	var fresh: Array = _fresh_colors()
	var slots: Array = range(_hero.inv.hotbar_size).filter(func(i: int) -> bool:
		return fresh.has(_herbarium.mask_of(_hero.inv.slots[i].id)))
	if slots.is_empty() or _rng.randi_range(0, 4) == 0:
		return _rng.randi_range(0, _hero.inv.hotbar_size - 1)
	return slots[_rng.randi_range(0, slots.size() - 1)]


## Куда показывает котик: на ладонь, на одну из голов, на рисунок места или мимо.
func _aim() -> Vector2i:
	var choir: RefCounted = _echo.choir
	var at: Vector2 = _echo.global_position
	choir._sync(_echo.preview)
	match _rng.randi_range(0, 7):
		0, 1, 2, 3:
			at += Vector2(0, -30)
		4, 5:
			at += choir._place(_rng.randi_range(0, maxi(0, choir._colors.size() - 1)))
		6:
			at += choir.ICON
		_:
			at += Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-110.0, 10.0))
	return _world.world_to_cell(at)


## Лепесток в рюкзак, в сундук или на землю.
func _carry() -> Array:
	var fresh: Array = _fresh_colors()
	var color: int = _rng.randi_range(1, 8)
	if _rng.randi_range(0, 3) > 0 and not fresh.is_empty():
		color = fresh[_rng.randi_range(0, fresh.size() - 1)]
	var item: int = _herbarium.petal(color)
	match _rng.randi_range(0, 7):
		0:
			var at: Vector2 = _hero.global_position + Vector2(_rng.randf_range(-450.0, 450.0), _rng.randf_range(-20.0, 20.0))
			var e: Node2D = _items.drop(item, 1, at)
			e.grounded = true
			e.vel = Vector2.ZERO
			return ["drop", [item, 1], e.global_position]
		1:
			if not _boxes.is_empty():
				var number: int = _rng.randi_range(0, _boxes.size() - 1)
				var box: Node = _world.machines[_boxes[number]]
				box.slots[_rng.randi_range(0, box.slots.size() - 1)] = ItemStack.new(item, _rng.randi_range(1, 3))
				return ["chest", number, box.slots.map(_numbers)]
	var i: int = _rng.randi_range(0, _hero.inv.hotbar_size - 1)
	_hero.inv.slots[i] = ItemStack.new(item, _rng.randi_range(1, 3))
	return ["slot", i, _numbers(_hero.inv.slots[i])]


## Песенка на пианино: чаще та, что уже поют за озером.
func _play() -> Array:
	var empty: Array = range(_hero.inv.hotbar_size).filter(func(i: int) -> bool: return _hero.inv.slots[i].is_empty())
	if _pianos.is_empty() or empty.is_empty():
		return ["rest"]
	var c: Vector2i = _pianos[_rng.randi_range(0, _pianos.size() - 1)]
	var piano: Node = _world.machines.get(c)
	_hero.global_position = _world.cell_to_world(c) + Vector2(_rng.randf_range(-12.0, 12.0), -2.0)
	_hero.inv.selected = empty[0]
	_hero.building_cell = c
	_echo.pointer = _world.cell_to_world(c)
	if piano == null or piano.kind != "Piano" or _hero.interact_target().get("node") != piano:
		return ["move", _hero.global_position]
	var song: RefCounted = _game.star_song
	var tune: Array = range(_rng.randi_range(1, 4)).map(func(_i: int) -> int: return _rng.randi_range(1, 8))
	if song.color != 0 and _rng.randi_range(0, 3) > 0:
		var known: Array = [song.color] + song.words.map(func(word: Dictionary) -> int: return word.color)
		tune = song.tune(known[_rng.randi_range(0, known.size() - 1)])
	var keys: Array = []
	for color: int in tune:
		piano.dir = _herbarium.ORDER.find(color)
		piano.interact(_hero)
		_listen()
		var frames: int = [4, 12, 30][_rng.randi_range(0, 2)]
		for frame in frames:
			_frame()
		_hud._bag_t -= frames * FRAME
		keys.append([piano.dir, frames])
	return ["play", c, _hero.global_position, _hero.inv.selected, keys]


## Горелка над водой: светит вниз, рядом с лапой или на неё саму.
func _shine() -> Array:
	if _lamps.is_empty():
		return ["rest"]
	var number: int = _lamps[_rng.randi_range(0, _lamps.size() - 1)]
	return _fire(number, _world.beams.DIR.find(Vector2i.DOWN), _rng.randi_range(0, 4) > 0)


## Росток под своим лучом вот-вот раскроется.
func _sprout() -> Array:
	var ready := _sprouts.filter(func(bed: Array) -> bool:
		var bud: Node = _world.machines.get(bed[0])
		return bud != null and bud.kind == "LightBud" and bud.bloom == 0)
	if ready.is_empty():
		return ["rest"]
	var bed: Array = ready[_rng.randi_range(0, ready.size() - 1)]
	var fire := _fire(bed[1], bed[2], true)
	if fire[0] != "burner":
		return fire
	var bud: Node = _world.machines[bed[0]]
	bud.grow = 0.9999
	bud.progress = 0.9999
	return ["sprout", fire, bed[0]]


func _fire(number: int, dir: int, on: bool) -> Array:
	var m: Node = _world.machines.get(_burners[number])
	if m == null or m.kind != "Burner":
		return ["rest"]
	var item: int = FUELS[_rng.randi_range(0, FUELS.size() - 1)]
	return _stoke_as(number, [[item, 12]], 20.0, m.color_of(item), on, dir)


# ------------------------------------------------------------------ ЧТО ВИДНО

func _ask(touch: bool) -> Array:
	return super(touch) + [_lake()]


func _story() -> Array:
	for words: String in _told:
		_told[words] += _lines.filter(func(line: String) -> bool: return line.contains(words)).size()
	return super()


## Озеро в эту минуту: песенка, берег, достаёт ли лапа до котика, куда он показывает и что на плашке, какое пианино
## играет и какой островок сейчас отзывается. Сам рисунок — в `lake` мира: лапа и песенка над пианино.
func _lake() -> Array:
	var song: RefCounted = _game.star_song
	var paw: Vector2 = _echo.global_position
	var at := paw + Vector2(_rng.randf_range(-110.0, 110.0), _rng.randf_range(-110.0, 20.0))
	_echo.pointer = at
	var near: bool = _echo.in_reach(_hero.global_position)
	if _echo.visible:
		_echo._draw()
	_canvas.end_list()
	var plays: bool = _echo._keys > 0 and is_instance_valid(_echo._piano)
	if plays:
		_echo.draw_piano(_echo._piano)
	_canvas.end_list()
	return [song.save_state(), _echo.bank, _echo.palm, near, at, _echo.hint(_hero) if near else "", paw,
			_echo._piano.cell if plays else NOWHERE, _echo.voice_shape, _echo.echo_pulse]
