extends ScenarioBase
## «Морская корова» (#1539, docs/cats.md «Молоко у коровки-котика»): коровка-котик — растение, но
## без земли под лапами она не висит в воздухе, а в воде не стоит на дне.
##  * на земле стоит на месте и не плавает;
##  * землю из-под неё убрали — падает вниз до земли (как мешок, без урона); домашняя клетка та же,
##    и запись мира (World.plant_specs) — по ней, а мир из записи узнаёт коровку на новом месте;
##  * яму залили водой — всплывает: лапы на Plant.COW_FLOAT_DEPTH под поверхностью, «плавает»;
##  * на воде E по-прежнему доит: подсказка та же, молоко в рюкзаке;
##  * воду спустили — опускается на дно; новая коровка (загрузка, вход гостя) встаёт на место
##    сразу, без падения через полмира; мелкая лужа на дне её не поднимает.

const TILE: float = 16.0
const DEPTH: int = 4            ## глубина ямы под коровкой, клеток

var cow: Plant = null
var cx: int = 0                 ## столбец коровки
var g: int = 0                  ## строка земли, на которой её поставили
var saved: Dictionary = {}      ## клетка → тайл до сценария


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	cow = _first_cow()
	if cow == null:
		ok("для проверки нужна коровка", false)
		finish()
		return
	var home: Vector2i = World.world_to_cell(cow.home_pos)
	cx = home.x
	g = home.y
	await _stands()
	await _falls()
	_record()
	await _floats()
	await _milk()
	await _drains()
	await _fresh()
	await _puddle()
	await _restore()
	clear_input()
	finish()


func _first_cow() -> Plant:
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == "cow" and float(p.born) < 0.0 and bool(p.alive):
			return p
	return null


func _floor_y() -> float:
	return float(g + DEPTH) * TILE


func _surface_y() -> float:
	return float(g) * TILE + Plant.COW_FLOAT_DEPTH


func _where() -> String:
	return "лапы y=%.1f (дно %.1f, вода %.1f), плавает %s" % [cow.global_position.y, _floor_y(), _surface_y(),
			str(cow.floating)]


func _stands() -> void:
	await wait(0.5)
	ok("на земле коровка стоит на месте и не плавает", cow.global_position == cow.home_pos and not cow.floating,
			"%s, дом %s" % [str(cow.global_position), str(cow.home_pos)])


## Яма под коровкой: каменные стенки и дно, внутри пусто; над ямой и бортиками — воздух (на сиде 12345
## над бортиком лежал блок: герой вставал клеткой выше и до коровки не дотягивался).
func _falls() -> void:
	for dy in range(-3, DEPTH + 1):
		for dx in range(-3, 4):
			var c: Vector2i = Vector2i(cx + dx, g + dy)
			saved[c] = World.get_tile(c.x, c.y)
	for dy in range(-3, 0):
		for dx in range(-3, 4):
			World.set_tile(cx + dx, g + dy, IDs.T.AIR)
	for dy in range(0, DEPTH + 1):
		for dx in range(-2, 3):
			var wall: bool = absi(dx) == 2 or dy == DEPTH
			World.set_tile(cx + dx, g + dy, IDs.T.STONE if wall else IDs.T.AIR)
	var landed: bool = await wait_until(func() -> bool: return is_equal_approx(cow.global_position.y, _floor_y()), 3.0)
	ok("землю убрали — коровка упала на дно ямы и не плавает", landed and not cow.floating, _where())
	ok("коровка не съехала вбок, её дом — прежняя клетка", is_equal_approx(cow.global_position.x, cow.home_pos.x)
			and World.world_to_cell(cow.home_pos) == Vector2i(cx, g), str(cow.home_pos))


## Запись мира — по клетке, где коровку поставили: на дне ямы её узнаёт и сохранение, и сеть.
func _record() -> void:
	var specs: Array = World.plant_specs()
	var row: Array = specs[cow.index] if cow.index < specs.size() else []
	ok("запись мира — по клетке, где коровку поставили, а не по дну ямы", row.size() >= 3
			and String(row[0]) == "cow" and int(row[1]) == cx and int(row[2]) == g, str(row.slice(0, 3)))
	World.apply_plant_specs(specs)
	ok("мир из записи узнаёт коровку на дне ямы: она та же и пасётся", cow.alive
			and World.plants[cow.index] == cow and is_equal_approx(cow.global_position.y, _floor_y()), _where())


func _floats() -> void:
	for dy in range(0, DEPTH):
		for dx in range(-1, 2):
			World.set_fluid(Vector2i(cx + dx, g + dy), World.FLUID_MAX)
	var up: bool = await wait_until(func() -> bool:
		return cow.floating and absf(cow.global_position.y - _surface_y()) < 0.5, 4.0)
	ok("яму залили водой — коровка всплыла и плавает: лапы на %d px под поверхностью" % int(Plant.COW_FLOAT_DEPTH),
			up, _where())
	await wait(0.6)
	ok("на поверхности коровка держится: не тонет и не выпрыгивает", cow.floating
			and absf(cow.global_position.y - _surface_y()) < 0.5, _where())


## Герой на каменном бортике ямы, коровка на воде рядом: E доит. Бортик — тот, у которого ближе
## всех коровка (сид 7777: у левого — гнездо пыхтунов); оба заняты — соседей на время прячем.
func _milk() -> void:
	Game._tick_flora(float(Plant.info("cow")["regrow"]) + 1.0)
	release_all()
	var spot: Vector2 = Vector2.INF
	for side in [-1, 1]:
		var at: Vector2 = Vector2(float(cx + 2 * side) * TILE + 8.0 - 2.0 * float(side), float(g) * TILE - 11.5)
		if World.plant_near(at, Plant.REACH) == cow:
			spot = at
			break
	var hidden: Array = []
	if spot == Vector2.INF:
		spot = Vector2(float(cx - 2) * TILE + 10.0, float(g) * TILE - 11.5)
		for p in World.plants:
			if is_instance_valid(p) and p != cow and bool(p.alive) and p.reach_point().distance_to(spot) < 2.0 * Plant.REACH:
				p.alive = false
				hidden.append(p)
	player.global_position = spot
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(cow.reach_point())
	await wait(0.4)
	ok("у коровки на воде подсказка та же: [E] — подоить", UI.hud.hint_text == "[E] — подоить коровку",
			"«%s», герой %s, цель %s" % [UI.hud.hint_text, str(player.global_position),
			str(player.interact_target().get("kind", ""))])
	var before: int = player.inv.count_of(IDs.I.MILK)
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)
	ok("E доит коровку и на воде: молоко в рюкзаке", player.inv.count_of(IDs.I.MILK) == before + 1
			and Game.flora_at(cow.index) == 0, "молока %d" % player.inv.count_of(IDs.I.MILK))
	for p in hidden:
		p.alive = true


func _drains() -> void:
	for dy in range(0, DEPTH):
		for dx in range(-1, 2):
			World.set_fluid(Vector2i(cx + dx, g + dy), 0)
	var down: bool = await wait_until(func() -> bool:
		return is_equal_approx(cow.global_position.y, _floor_y()) and not cow.floating, 3.0)
	ok("воду спустили — коровка опустилась на дно и больше не плавает", down, _where())


## Новая коровка там, где её поставили (так её строит загрузка и мир гостя), — в первом же кадре
## на своём месте: место коровки не пишется в сохранение, его выводят из мира.
func _fresh() -> void:
	var twin: Plant = Plant.create("cow", cow.index, cow.home_pos)
	World.add_world_node(twin)
	await await_frame()
	await await_frame()
	await await_frame()
	ok("новая коровка (загрузка, вход гостя) сразу на дне ямы, без падения", is_equal_approx(twin.global_position.y,
			_floor_y()) and twin.home_pos == cow.home_pos, "y=%.1f" % twin.global_position.y)
	twin.queue_free()


func _puddle() -> void:
	for dx in range(-1, 2):
		World.set_fluid(Vector2i(cx + dx, g + DEPTH - 1), 2)
	await wait(0.6)
	ok("мелкая лужа на дне (четверть клетки) коровку не поднимает: стоит на дне", is_equal_approx(
			cow.global_position.y, _floor_y()) and not cow.floating, _where())


func _restore() -> void:
	for c in saved:
		World.set_fluid(c, 0)
	for c in saved:
		World.set_tile(c.x, c.y, int(saved[c]))
	cow.global_position = cow.home_pos
	await wait(0.4)
	ok("клетки вернули, коровку — домой: стоит на прежнем месте", cow.global_position == cow.home_pos
			and not cow.floating, _where())
