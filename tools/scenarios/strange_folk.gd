extends ScenarioBase
## Странные существа Мурры (StrangeFolk, docs/strange_folk.md). Владелец, декабрь 2026: «пусть
## просто наблюдают за игрой иногда, чтоб они были с такими же повадками».
##  * наблюдатели — пыхтуны: вылезают из земли неподалёку от героя, смотрят на него и ныряют
##    обратно, когда выйдет их время или герой подойдёт ближе WATCH_SHY; сдутую надувашку
##    рядом надувают, уходя с ними, она сдувается;
##  * в сценариях и тестах сами не приходят; место выбирают на земле под открытым небом, не
##    на дне воды; клеток мира не меняют;
##  * приказы съёмки (setup "folk" харнесса): вылезти и нырнуть, идти, дуть, надуть за
##    заданное время; надутое не тонет и плывёт, сдутое тонет; глаза Смотрителя гаснут и
##    загораются; у колеса по котику на лопасть, и оно крутится; струя — только брызги.

## Площадка в небе: ряд клеток P от bx шириной WIDTH; на правом краю чаша с водой.
const P: int = 14
const WIDTH: int = 26
const POOL: int = 18
const POOL_W: int = 5
const TILE: float = 16.0

var bx: int = 0
var folk: StrangeFolk = null


func run() -> void:
	player.invuln = 1.0e9
	bx = World.beacon_cell.x + 44
	_build()
	folk = StrangeFolk.live
	ok("узел существ живёт в мире", folk != null and is_instance_valid(folk) and folk.is_in_group("strange_folk"))
	if folk == null or not is_instance_valid(folk):
		_clean()
		finish()
		return
	var tiles: String = _tiles()
	await _stay_away()
	_spots()
	await _watchers()
	await _orders()
	await _water()
	await _watcher_and_wheel()
	ok("клетки мира существа не тронули", _tiles() == tiles)
	folk.clear()
	ok("clear убирает всех", folk.beings.is_empty() and folk.spouts.is_empty() and folk.puffs.is_empty())
	folk.staged = false
	_clean()
	finish()


func _build() -> void:
	_clean()
	for x in range(bx, bx + WIDTH):
		World.set_tile(x, P, IDs.T.STONE)
	for y in [P - 2, P - 1]:
		World.set_tile(bx + POOL - 1, y, IDs.T.STONE)
		World.set_tile(bx + POOL + POOL_W, y, IDs.T.STONE)
		for x in range(bx + POOL, bx + POOL + POOL_W):
			World.set_tile(x, y, IDs.T.WATER)


## До P + 5: на столько клеток ниже площадки наблюдатель ищет землю (_ground_spot). Гора под
## краем площадки — уже не пропасть (сид 5150).
func _clean() -> void:
	clear_box(Vector2i(bx - 4, P - 12), WIDTH + 8, 18)


## Ступни на площадке над серединой клетки cx.
func _feet(cx: int) -> Vector2:
	return Vector2(float(cx) * TILE + 8.0, float(P) * TILE)


func _tiles() -> String:
	var ids: PackedInt32Array = PackedInt32Array()
	for y in range(P - 12, P + 4):
		for x in range(bx - 4, bx + WIDTH + 4):
			ids.append(World.get_tile(x, y))
	return str(ids)


func _ambient() -> Array:
	return folk.beings.filter(func(b): return b.ambient and not b.gone)


func _stay_away() -> void:
	stand_at_cell(Vector2i(bx + 2, P - 1))
	folk._watch_in = 0.0
	await wait(0.4)
	ok("в сценарии наблюдатели сами не приходят", _ambient().is_empty(), str(folk.beings.size()))


func _spots() -> void:
	var spot: Vector2 = folk._ground_spot(bx + 9, P - 1)
	ok("место наблюдателя — на земле под открытым небом", spot.is_equal_approx(_feet(bx + 9)), str(spot))
	ok("над пропастью места нет", not folk._ground_spot(bx - 3, P - 1).is_finite())
	ok("на дне воды места нет", not folk._ground_spot(bx + POOL + 2, P - 1).is_finite())


func _watchers() -> void:
	var feet: Vector2 = _feet(bx + 9)
	folk._send_watchers(feet, 1)
	var came: Array = _ambient()
	var puffers: Array = came.filter(func(b): return b.kind in StrangeFolk.PUFFERS)
	var bloats: Array = came.filter(func(b): return b.kind in StrangeFolk.BLOATS)
	ok("пришли один или два пыхтуна — из-под земли", puffers.size() >= 1 and puffers.size() <= 2
			and puffers.all(func(b): return b.out < 1.0), str(came.size()))
	# Надувашка приходит не каждый раз: для проверки кладём свою, такую же сдутую.
	if bloats.is_empty():
		var sack: StrangeFolk.Being = folk.spawn("mak", "", feet + Vector2(-20.0, 0.0))
		sack.ambient = true
		sack.air = 0.0
		sack.air_to = 0.0
		bloats = [sack]
	for b in _ambient():
		b.life = 60.0
	ok("вылезли целиком", await wait_until(func(): return puffers.all(func(b): return b.out >= 1.0), 2.5))
	await wait(0.2)
	ok("смотрят на героя", puffers.all(func(b): return b.facing == (1 if player.global_position.x > b.pos.x else -1)))
	ok("сдутую надувашку рядом надули", await wait_until(func(): return bloats[0].air >= 0.95, 5.0), str(bloats[0].air))
	ok("пока герой далеко — стоят и смотрят", puffers.all(func(b): return not b.leaving and b.out >= 1.0))
	# Герой подошёл ближе WATCH_SHY.
	stand_at_cell(Vector2i(bx + 8, P - 1))
	ok("герой подошёл — пыхтуны ныряют", await wait_until(func(): return puffers.all(func(b): return b.leaving), 1.0))
	ok("надувашка сдувается и уходит с ними", await wait_until(func(): return _ambient().is_empty(), 5.0),
			str(_ambient().size()))
	# Никто не подходит — уходят, когда выйдет время.
	stand_at_cell(Vector2i(bx + 2, P - 1))
	folk._send_watchers(feet, 1)
	for b in _ambient():
		b.life = 1.0
	ok("пришли снова", not _ambient().is_empty())
	ok("время вышло — уходят сами", await wait_until(func(): return _ambient().is_empty(), 6.0), str(_ambient().size()))
	# Надувашка уже уходит, а пыхтун рядом только набрал воздуха.
	folk._send_watchers(feet, 1)
	var late: StrangeFolk.Being = folk.spawn("roza", "", feet + Vector2(-20.0, 0.0))
	late.ambient = true
	late.air = 0.0
	late.air_to = 0.0
	late.life = 1.0
	ok("уходящую надувашку не надувают под землёй", await wait_until(func(): return late.gone, 3.0), str(late.air))
	folk._drop_ambient()


func _orders() -> void:
	var stage: StrangeFolk = StrangeFolk.stage()
	ok("съёмка берёт существ себе: наблюдателей нет", stage == folk and folk.staged and _ambient().is_empty())
	var feet: Vector2 = _feet(bx + 6)
	folk.order({"name": "Пых", "kind": "pyh", "at": [feet.x, feet.y], "out": 0.0, "now": true, "face": 1})
	var pyh: StrangeFolk.Being = folk.find("Пых")
	ok("приказ ставит существо под землю", pyh != null and pyh.out == 0.0 and pyh.pos.is_equal_approx(feet))
	if pyh == null:
		return
	folk.order({"name": "Пых", "out": 1.0})
	await wait(StrangeFolk.RISE_TIME * 0.5)
	ok("вылезает постепенно", pyh.out > 0.2 and pyh.out < 0.9, str(pyh.out))
	ok("вылез", await wait_until(func(): return pyh.out >= 1.0, 1.5))
	folk.order({"name": "Пых", "walk": feet.x + 40.0})
	ok("идёт к столбцу", await wait_until(func(): return absf(pyh.pos.x - (feet.x + 40.0)) < 2.0, 4.0), str(pyh.pos))
	ok("точка облачка — над головой", folk.head_of("Пых").y < pyh.pos.y - 20.0 and not folk.head_of("нет такого").is_finite())
	var rows: Array = folk.report()
	ok("отчёт для режиссёра", rows.size() == 1 and String(rows[0]["name"]) == "Пых" and float(rows[0]["out"]) == 1.0, str(rows))
	folk.order({"name": "Пых", "puff": {"at": [feet.x + 120.0, feet.y - 8.0], "sec": 0.6}})
	await wait(0.4)
	ok("дует облачками", folk.puffs.size() > 0)
	folk.order({"name": "Пых", "out": 0.0})
	ok("ныряет обратно", await wait_until(func(): return pyh.out <= 0.0, 1.5))
	# Надуть за заданное время.
	var spot: Vector2 = _feet(bx + 12)
	folk.order({"name": "Мак", "kind": "mak", "at": [spot.x, spot.y], "air": 0.0, "now": true})
	var mak: StrangeFolk.Being = folk.find("Мак")
	var low: float = folk._tall(mak)
	folk.order({"name": "Мак", "air": 1.0, "sec": 1.0})
	await wait(0.5)
	ok("надувается за заданное время", mak.air > 0.3 and mak.air < 0.7, str(mak.air))
	var full: bool = await wait_until(func(): return mak.air >= 1.0, 1.5)
	ok("надулся и вырос", full and folk._tall(mak) > low * 4.0, "%s → %s" % [low, folk._tall(mak)])


func _water() -> void:
	var mak: StrangeFolk.Being = folk.find("Мак")
	if mak == null:
		return
	var surface: float = float(P - 2) * TILE
	folk.order({"name": "Мак", "at": [float(bx + POOL + 1) * TILE + 8.0, surface - 20.0]})
	ok("на воде ложится", await wait_until(func(): return mak.wet and mak.lie >= 0.95, 4.0), "%s %s" % [mak.wet, mak.lie])
	await wait(1.0)
	ok("надутое не тонет: держится у поверхности", mak.pos.y > surface - 2.0 and mak.pos.y < surface + 14.0,
			str(mak.pos.y - surface))
	var x0: float = mak.pos.x
	folk.order({"name": "Мак", "drift": 30.0})
	await wait(0.8)
	ok("плывёт по воде", mak.pos.x > x0 + 10.0, str(mak.pos.x - x0))
	folk.order({"name": "Мак", "drift": 0.0, "air": 0.0, "now": true})
	ok("сдутое тонет", await wait_until(func(): return mak.pos.y > surface + 20.0, 4.0), str(mak.pos.y - surface))


func _watcher_and_wheel() -> void:
	var at: Vector2 = _feet(bx + 3)
	folk.order({"name": "Смотритель", "kind": "watcher", "at": [at.x, at.y], "eyes": 0.0, "now": true})
	var watcher: StrangeFolk.Being = folk.find("Смотритель")
	ok("глаза Смотрителя погашены", watcher != null and watcher.eyes == 0.0)
	if watcher != null:
		folk.order({"name": "Смотритель", "eyes": 1.0})
		ok("и загораются", await wait_until(func(): return watcher.eyes >= 1.0, 1.5))
	folk.order({"name": "Колесо", "kind": "wheel", "at": [float(bx + 10) * TILE, float(P - 7) * TILE], "spin": 0.5})
	var wheel: StrangeFolk.Being = folk.find("Колесо")
	ok("у колеса по котику на каждую лопасть", wheel != null and wheel.node != null
			and wheel.node.get_child_count() == StrangeFolk.WHEEL_BLADES)
	if wheel == null or wheel.node == null:
		return
	var node: Node2D = wheel.node
	var a0: float = node.rotation
	await wait(1.0)
	ok("колесо крутится", node.rotation > a0 + 0.5, str(node.rotation - a0))
	folk.order({"spout": {"id": "s", "at": [float(bx + 10) * TILE, float(P - 3) * TILE], "sec": 5.0, "power": 200.0}})
	await wait(0.3)
	ok("струя — брызги", folk.spouts.size() == 1 and folk.puffs.size() > 10, str(folk.puffs.size()))
	folk.order({"spout": {"id": "s", "sec": 0}})
	ok("струю можно убрать", folk.spouts.is_empty())
	folk.order({"name": "Колесо", "remove": true})
	await wait(0.2)
	ok("убрали колесо — узла нет", folk.find("Колесо") == null and not is_instance_valid(node))
