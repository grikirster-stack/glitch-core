extends ScenarioBase
## Вещи, мешок погибшего и могилки не висят в воздухе (#1516): землю под ними выкопали или
## взорвали — они падают на дно. Раньше вещь, раз легла, под ноги больше не смотрела: после
## динамита в воздухе висело до 25 вещей из 32, после атомной бомбы — 16 из 46, а мешок над
## своей же ямой было не достать. Герой всё это время далеко: сами в лапы вещи не летят.
##  * под вещами выкопали три клетки — кучка со сроком уборки, кучка, что ждёт хозяина, и мешок
##    лежат на дне, счёт и содержимое прежние; герой спустился к мешку — всё взял;
##  * вещь краем держится за соседнюю клетку — лежит; убрали и её — упала;
##  * засыпало породой — лежит, где лежала; выкопали — упала;
##  * упала к такой же кучке — слилась с ней;
##  * любые клетки вокруг и любое место в своей клетке (32 узора × 15 мест): вещь лежит на полу
##    и не дрожит — ни одна не висит;
##  * могилка: на глазах опустилась на дно, ник, цветы и жизни прежние; в лапах — не трогается, а
##    поставили — опустилась; вторая и третья на том же месте встают рядом, каждую видно и достать;
##  * файл мира: от сохранений и загрузок вещь не ползёт; старый файл, где вещь, мешок и могилка
##    уже повисли, — после загрузки они на полу;
##  * динамит и атомная бомба: в воздухе не висит ничего.

const FLOOR_W: int = 46     ## площадка в небе: ширина и толщина пола, клеток
const DEPTH: int = 7
const DIG: int = 3          ## столько клеток выкапываем под вещью
const SLOTS: int = 4        ## сколько узоров проверяем разом
const RELOADS: int = 3
## Пятнадцать разных вещей: одинаковые ближе двух клеток друг от друга сливаются.
const KINDS: Array[int] = [IDs.I.STONE, IDs.I.COAL, IDs.I.SAND, IDs.I.LOG, IDs.I.COPPER_ORE,
		IDs.I.IRON_ORE, IDs.I.CRYSTAL, IDs.I.SCRAP, IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT,
		IDs.I.GLASS, IDs.I.APPLE, IDs.I.CHERRY, IDs.I.FLOWER, IDs.I.COCONUT]
## Клетки вокруг вещи, от которых зависит, упадёт ли она: слева, слева снизу, снизу, справа
## снизу, справа.
const AROUND: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 0)]

var _o: Vector2i = Vector2i.ZERO     ## левая клетка пола площадки
var _home: Vector2 = Vector2.ZERO    ## где герой стоит, пока вещи падают


func run() -> void:
	clear_input()
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_home = player.global_position
	World.set_graves([])
	_arena()
	await _clean()
	await _dig_under()
	await _edge()
	await _buried()
	await _merge()
	await _any_place()
	await _graves()
	await _files()
	await _blasts()
	clear_input()
	finish()


# ------------------------------------------------------------------ ВЕЩИ

func _dig_under() -> void:
	var at: Array[Vector2i] = [_c(4), _c(12), _c(20)]
	var soon: ItemEntity = _lay(at[0], IDs.I.COAL, 7)
	var kept: ItemEntity = _lay(at[1], IDs.I.CRYSTAL, 5)
	kept.keep()
	var bag: ItemEntity = _bag(at[2])
	var list: Array = [soon, kept, bag]
	await wait(0.6)
	var y0: Array = list.map(func(e) -> float: return e.rest_pos().y)
	var lay: bool = list.all(func(e) -> bool: return e.grounded)
	for c in at:
		_dig(c)
	await wait(1.2)
	var down: Array = []
	for i in list.size():
		down.append(roundi(list[i].rest_pos().y - float(y0[i])))
	ok("под вещами выкопали три клетки: кучка, ждущая кучка и мешок — на дне", lay
			and list.all(func(e) -> bool: return e.grounded and _held(e)) and down == [48, 48, 48],
			"опустились на %s px" % str(down))
	ok("счёт и содержимое прежние, кучка числится в новой клетке", soon.count == 7 and kept.count == 5
			and not kept.despawn and bag.bag == _bag_of() and ItemEntity.lying(at[0], IDs.I.COAL).is_empty()
			and ItemEntity.lying(at[0] + Vector2i(0, DIG), IDs.I.COAL) == [soon])
	# Герой спустился в яму к своему мешку.
	var had: Array = _bag_of().map(func(e) -> int: return player.inv.count_of(int(e[0])))
	_stand(at[2] + Vector2i(0, DIG))
	var key: int = bag.get_instance_id()
	var took: bool = await wait_until(func() -> bool: return not is_instance_id_valid(key), 4.0)
	var got: Array = _bag_of().map(func(e) -> int: return player.inv.count_of(int(e[0])))
	ok("спустился в яму к мешку — всё снова в рюкзаке", took and got[0] == had[0] + 5 and got[1] == had[1] + 3,
			"было %s, стало %s" % [str(had), str(got)])
	await _clean()


func _edge() -> void:
	var c: Vector2i = _c(6)
	var e: ItemEntity = _lay(c, IDs.I.COAL, 2, 5.0)
	await wait(0.4)
	var y0: float = e.rest_pos().y
	_dig(c)
	await wait(0.6)
	ok("вещь краем держится за соседнюю клетку — лежит", e.grounded and is_equal_approx(e.rest_pos().y, y0),
			"сдвинулась на %.1f px" % (e.rest_pos().y - y0))
	_dig(c + Vector2i.RIGHT)
	await wait(0.9)
	ok("убрали и соседнюю клетку — упала на дно", e.grounded and roundi(e.rest_pos().y - y0) == 48,
			"опустилась на %.1f px" % (e.rest_pos().y - y0))
	await _clean()


func _buried() -> void:
	var c: Vector2i = _c(6)
	var e: ItemEntity = _lay(c, IDs.I.COAL, 2)
	await wait(0.4)
	var y0: float = e.rest_pos().y
	World.set_tile(c.x, c.y, IDs.T.STONE)
	await wait(0.6)
	ok("засыпало породой — лежит, где лежала", e.grounded and is_equal_approx(e.rest_pos().y, y0),
			"сдвинулась на %.1f px" % (e.rest_pos().y - y0))
	World.set_tile(c.x, c.y, IDs.T.AIR)
	_dig(c)
	await wait(0.9)
	ok("выкопали и породу, и пол — упала на дно", e.grounded and roundi(e.rest_pos().y - y0) == 48,
			"опустилась на %.1f px" % (e.rest_pos().y - y0))
	await _clean()


func _merge() -> void:
	var c: Vector2i = _c(6)
	_dig(c)
	World.set_tile(c.x, c.y + 1, IDs.T.STONE)   # крышка над ямой
	var low: ItemEntity = _lay(c + Vector2i(0, DIG), IDs.I.COAL, 3)
	var top: ItemEntity = _lay(c, IDs.I.COAL, 2)
	await wait(0.4)
	var apart: bool = is_instance_valid(low) and is_instance_valid(top) and low.count == 3 and top.count == 2
	World.set_tile(c.x, c.y + 1, IDs.T.AIR)
	await wait(0.9)
	var pile: Array = ItemEntity.lying(c + Vector2i(0, DIG), IDs.I.COAL)
	ok("упала в яму к такой же кучке — слилась с ней, счёт сошёлся", apart and pile.size() == 1
			and pile[0].count == 5 and Save._item_nodes().size() == 1,
			"порознь %s, кучек %d, вещей в кучке %d" % [str(apart), Save._item_nodes().size(),
			pile[0].count if not pile.is_empty() else 0])
	await _clean()


## Все узоры твёрдых клеток вокруг вещи и все места в своей клетке: куда бы ни копали и что бы
## рядом ни поставили, вещь лежит на полу и не дрожит.
func _any_place() -> void:
	var hang: Array = []
	var shake: Array = []
	var total: int = 0
	for first in range(0, 1 << AROUND.size(), SLOTS):
		var rows: Array = []   # [узор, сдвиг, вещь, y]
		for k in SLOTS:
			var c: Vector2i = _c(5 + k * 11)
			clear_cells(c + Vector2i(-1, 2), c + Vector2i(1, DIG))   # яма под полом в одну клетку
			for i in KINDS.size():
				rows.append([first + k, i - 7, _lay(c, KINDS[i], 1, float(i - 7)), 0.0])
		await wait(0.2)
		for k in SLOTS:
			for j in AROUND.size():
				var at: Vector2i = _c(5 + k * 11) + AROUND[j]
				World.set_tile(at.x, at.y, IDs.T.STONE if ((first + k) >> j) & 1 == 1 else IDs.T.AIR)
		await wait(0.7)
		for r in rows:
			r[3] = r[2].rest_pos().y
			total += 1
			if not r[2].grounded or not _held(r[2]):
				hang.append("%d/%+d" % [r[0], r[1]])
		for _f in 15:
			await await_frame()
			for r in rows:
				if not r[2].grounded or not is_equal_approx(r[2].rest_pos().y, r[3]):
					shake.append("%d/%+d" % [r[0], r[1]])
		await _clean()
	ok("любые клетки вокруг, любое место в клетке: ни одна вещь не висит", total == 32 * 15 and hang.is_empty(),
			"вещей %d, висят %d (узор/сдвиг): %s" % [total, hang.size(), " ".join(PackedStringArray(hang.slice(0, 12)))])
	ok("и ни одна не дрожит", shake.is_empty(), "дрожат: %s" % " ".join(PackedStringArray(shake.slice(0, 12))))


# ------------------------------------------------------------------ МОГИЛКИ

func _graves() -> void:
	var c: Vector2i = _c(6)
	World.add_grave(_grave(c))
	World.grave_flower(0)
	World.grave_flower(0)
	var was: Dictionary = World.graves[0].duplicate()
	await wait(0.2)
	var y0: float = World.grave_node(0).global_position.y
	_dig(c)
	await wait(0.12)
	var way: float = World.grave_node(0).global_position.y - y0
	await wait(1.0)
	var rec: Dictionary = World.graves[0]
	ok("землю под могилкой выкопали — она на глазах опустилась на дно", way > 0.0 and way < 48.0
			and int(rec["x"]) == c.x and int(rec["y"]) == c.y + DIG
			and is_equal_approx(World.grave_node(0).global_position.y, y0 + 48.0),
			"через 0,12 с — %.1f px, потом %.1f px, запись %d → %d" % [way,
			World.grave_node(0).global_position.y - y0, int(was["y"]), int(rec["y"])])
	ok("ник, цветы и жизни на могилке прежние", String(rec["nick"]) == String(was["nick"]) and int(rec["flowers"]) == 2
			and int(rec["life"]) == int(was["life"]) and int(rec["seed"]) == int(was["seed"]), str(rec))
	# В лапах могилку держит герой, а не земля.
	World.grave_lift(0, player.grave_nick())
	_dig(c + Vector2i(0, DIG), 2)
	await wait(0.4)
	var carried: bool = World.graves[0].has("lift") and int(World.graves[0]["y"]) == c.y + DIG
	World.grave_orphan(World.graves[0])
	await wait(1.0)
	ok("могилка в лапах не падает, а снова стоит — опустилась", carried and not World.graves[0].has("lift")
			and int(World.graves[0]["y"]) == c.y + DIG + 2, str(World.graves[0]))
	# Три могилки на одном месте.
	World.set_graves([])
	var near: Vector2i = _c(26)
	for _i in 3:
		World.add_grave(_grave(near))
	await wait(0.1)
	var places: Array = World.graves.map(func(g) -> int: return int(g["x"]) - near.x)
	var reach: Array = []
	for i in World.graves.size():
		reach.append(World.grave_near(World.cell_to_world(Vector2i(int(World.graves[i]["x"]), near.y)), Graves.REACH))
	ok("упал там же второй и третий раз — могилки встают рядом, до каждой можно достать", places == [0, 1, -1]
			and reach == [0, 1, 2], "сдвиг, клеток: %s, у места — могилка: %s" % [str(places), str(reach)])
	World.set_graves([])
	await _clean()


# ------------------------------------------------------------------ ФАЙЛ МИРА

func _files() -> void:
	var c: Vector2i = _c(6)
	_lay(c, IDs.I.COAL, 4)
	_bag(_c(16))
	World.add_grave(_grave(_c(26)))
	await wait(0.5)
	var y0: float = _coal().rest_pos().y
	var applied: bool = true
	for _i in RELOADS:
		_coal().age = 0.45   # качнулась на пиксель вниз: раньше так и писалась
		await wait(0.05)
		applied = applied and Save.apply(Save.decode(Save.encode(Save.gather())))
		await wait(0.2)
	ok("от сохранений и загрузок лежащая вещь не ползёт", applied and _coal() != null and _coal().grounded
			and absf(_coal().rest_pos().y - y0) < 0.1, "сползла на %.1f px" % (_coal().rest_pos().y - y0))
	# Старый файл: вещь, мешок и могилка повисли в трёх клетках над полом.
	var d: Dictionary = Save.decode(Save.encode(Save.gather()))
	for rec in d["items"]:
		rec["pos"] = (rec["pos"] as Vector2) - Vector2(0.0, 48.0)
	for g in d["world"]["graves"]:
		g["y"] = int(g["y"]) - DIG
	applied = Save.apply(d)
	await wait(1.4)
	var list: Array = Save._item_nodes()
	ok("старый файл, где вещь, мешок и могилка повисли: после загрузки они на полу", applied and list.size() == 2
			and list.all(func(e) -> bool: return e.grounded and _held(e) and absf(e.rest_pos().y - y0) < 1.5)
			and World.graves.size() == 1 and int(World.graves[0]["y"]) == c.y,
			"вещей %d, могилка в ряду %d, пол — %d" % [list.size(), int(World.graves[0]["y"]), c.y + 1])
	World.set_graves([])
	await _clean()


# ------------------------------------------------------------------ ВЗРЫВЫ

func _blasts() -> void:
	_home = player.global_position
	var home: int = World.world_to_cell(_home).x
	for k in 2:
		var cx: int = home - 40 - k * 40
		var list: Array = _row(cx, 9, 1)
		await wait(1.0)
		var before: int = _hanging(list)
		Blast.detonate(Vector2i(cx, _top(cx)), Balance.DYNAMITE_RADIUS, false)
		await wait(2.5)
		ok("динамит №%d: в воздухе не висит ничего" % (k + 1), before == 0 and _hanging(list) == 0,
				"до взрыва висело %d, после — %d из %d" % [before, _hanging(list), list.size()])
	var mid: int = home + 150 if home + 150 < World.W - 90 else home - 150
	var many: Array = _row(mid, 41, 4)
	await wait(1.0)
	var was: int = _hanging(many)
	Blast.detonate(Vector2i(mid, _top(mid)), Balance.BOMB_WIDE_RADIUS, true)
	await wait(6.0)
	ok("атомная бомба: в воздухе не висит ничего", was == 0 and _hanging(many) == 0,
			"до взрыва висело %d, после — %d из %d" % [was, _hanging(many), many.size()])
	await _clean()


## Ряд вещей (в середине — мешок) на настоящей земле вокруг столбца cx, через step клеток.
func _row(cx: int, n: int, step: int) -> Array:
	var out: Array = []
	for i in n:
		var x: int = clampi(cx + (i - n / 2) * step, 4, World.W - 5)
		var c: Vector2i = Vector2i(x, _top(x))
		out.append(_bag(c) if i == n / 2 else _lay(c, KINDS[i % KINDS.size()]))
	return out


## Клетка над землёй в столбце x.
func _top(x: int) -> int:
	var y: int = World.surface[x] - 1
	while y > 5 and World.is_solid_cell(Vector2i(x, y)):
		y -= 1
	return y


## Сколько вещей списка висит: летит, хотя давно пора лежать, или лежит без пола.
func _hanging(list: Array) -> int:
	var n: int = 0
	for e in list:
		if is_instance_valid(e) and not e.is_queued_for_deletion() and (not e.grounded or not _held(e)):
			n += 1
	return n


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Держит ли вещь пол — или порода, в которой она лежит. Смотрим по клеткам под нижними углами.
func _held(e: ItemEntity) -> bool:
	var at: Vector2 = e.rest_pos()
	if World.is_solid_cell(World.world_to_cell(at)):
		return true
	var side: float = ItemEntity.BODY.x * 0.5 - 0.1
	var under: float = ItemEntity.BODY.y * 0.5 + 1.0
	return World.is_solid_cell(World.world_to_cell(at + Vector2(-side, under))) \
			or World.is_solid_cell(World.world_to_cell(at + Vector2(side, under)))


## Клетка над полом площадки в столбце k.
func _c(k: int) -> Vector2i:
	return Vector2i(_o.x + k, _o.y - 1)


## Стопка на полу в клетке c, сдвинутая от середины клетки на shift px.
func _lay(c: Vector2i, id: int, n: int = 1, shift: float = 0.0) -> ItemEntity:
	var e: ItemEntity = ItemEntity.drop(id, n, World.cell_to_world(c) + Vector2(shift, 2.9))
	e.vel = Vector2.ZERO
	return e


func _bag_of() -> Array:
	return [[IDs.I.STONE, 5], [IDs.I.APPLE, 3]]


## Мешок погибшего в клетке c.
func _bag(c: Vector2i) -> ItemEntity:
	var e: ItemEntity = ItemEntity.new()
	e.bag = _bag_of()
	e.item_id = IDs.I.STONE
	e.despawn = false
	e.global_position = World.cell_to_world(c) + Vector2(0.0, 2.9)
	World.add_world_node(e)
	e.vel = Vector2.ZERO
	return e


func _grave(c: Vector2i) -> Dictionary:
	return Graves.make(World.cell_to_world(c), player.grave_nick(), 0, Game.day_number, "fall")


func _coal() -> ItemEntity:
	for e in Save._item_nodes():
		if e.item_id == IDs.I.COAL and e.bag.is_empty():
			return e
	return null


## Выкопать n клеток под клеткой c.
func _dig(c: Vector2i, n: int = DIG) -> void:
	clear_cells(c + Vector2i.DOWN, c + Vector2i(0, n))


func _stand(c: Vector2i) -> void:
	player.global_position = World.cell_to_world(c) + Vector2(0.0, -3.0)
	player.vel = Vector2.ZERO


## Убрать вещи, вернуть пол площадки и героя на место.
func _clean() -> void:
	player.global_position = _home
	player.vel = Vector2.ZERO
	for e in Save._item_nodes():
		e.queue_free()
	for x in range(_o.x, _o.x + FLOOR_W):
		for y in range(_o.y - 8, _o.y + DEPTH):
			var id: int = IDs.T.STONE if y >= _o.y else IDs.T.AIR
			if World.get_tile(x, y) != id:
				World.set_tile(x, y, id)
	await wait(0.1)


## Каменная площадка в небе: внизу у каждого мира своя земля, а здесь пол всегда ровный.
func _arena() -> void:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 4, World.W - FLOOR_W - 4)
	var top: int = World.H
	for x in range(x0, x0 + FLOOR_W):
		top = mini(top, World.surface[x])
	_o = Vector2i(x0, maxi(top - 14 - DEPTH, 10))
