extends ScenarioBase
## Закрытый дом держит налёт (ADR-006 § 4): тень выходит снаружи и по дороге, которой до постройки
## дойдёт; закрыто всё — подходит к стене и уходит ни с чем. Раньше она появлялась прямо у сундука
## в доме из досок, в каменном доме и в норе: стены и дверь не спасали (замер, декабрь 2026, #1516).
##
## Карты: # стена, D дверь закрыта, d открыта, C сундук, B тёмная грядка, = земля, точка — воздух,
## пробел — воздух, откуда тени взяться нельзя: внутри дома и в подземном ходе у самого сундука.

const STEP: float = 0.05
## Дольше этого налёт не идёт: контакт Balance.RAID_CONTACT_MAX и гудок.
const RAID_LIMIT: float = 60.0
## На столько клеток вокруг карты двор ровный.
const PAD: int = 5
## Ход, конец которого обход не видит, клеток.
const LONG: int = RaidGround.SPAN_X + 4

const HOUSE: Array[String] = [
	".............",
	"..#########..",
	"..#       #..",
	"..#       D..",
	"..# C     D..",
	"============="]
const HIGH_HOLE: Array[String] = [
	".............",
	"..#########..",
	"..#       ...",
	"..#       #..",
	"..#       #..",
	"..# C     #..",
	"============="]
const BURROW: Array[String] = [
	".............",
	"=============",
	"=============",
	"=============",
	"==       ====",
	"==       ====",
	"== C     ====",
	"============="]
const LOW_HOLE: Array[String] = [
	".............",
	"..#########..",
	"..#       #..",
	"..#        ..",
	"..# C     #..",
	"============="]
const ROOF_HOLE: Array[String] = [
	".............",
	"..####.####..",
	"..#   .   #..",
	"..#   .   #..",
	"..# C .   #..",
	"============="]
const FENCE: Array[String] = [
	".............",
	"..#.......#..",
	"..#.......#..",
	"..#.C.....#..",
	"============="]
## Домик на сваях, перед крыльцом ступенька. Под краем пола пусто: с разбега тень уходила под дом.
const PORCH: Array[String] = [
	"..................",
	"..#############...",
	"..#            ...",
	"..# C          ...",
	"..#########    ...",
	"..#            ...",
	"..#        #   ...",
	"=================="]
## Под сундуком выкопали: он висит, а тень дотягивается с края.
const HOLLOW: Array[String] = [
	".............",
	".............",
	"......C......",
	"======.======",
	"======.======",
	"======.======",
	"============="]
## Выкопали и вокруг: тень прыгает к сундуку со дна и висит на нём.
const PIT: Array[String] = [
	".............",
	".............",
	"......C......",
	"===.......===",
	"============="]
## Прихожая с открытой дверью — всё ещё дом: тень и в ней не появляется.
const PANTRY: Array[String] = [
	"................",
	"=============...",
	"====   #    #...",
	"====   D    d...",
	"==== C D    d...",
	"================"]
const HOUSE_AND_YARD: Array[String] = [
	".................",
	"..#########......",
	"..#       #......",
	"..#       D......",
	"..# B     D...C..",
	"================="]
const YARD: Array[String] = [
	".................",
	".................",
	"..C..........C...",
	"================="]
const YARD_BED: Array[String] = [
	".................",
	".................",
	"..B..........C...",
	"================="]

var _day: int = 2
var _saved: Dictionary = {}
var _rooms: Dictionary = {}
var _doors: Array[Vector2i] = []
var _goods: Array[Vector2i] = []     # постройки карты
var _was_inside: bool = false


func run() -> void:
	player.invuln = 1.0e9
	Game.fish_in_scenario = true
	RaidCommon.arm(_day)
	_shut_places()
	_open_places()
	_treasure_next_door()
	_yard_first()
	_changed_in_warning()
	await _shut_house()
	await _door_in_time()
	await _hard_ways()
	await _carried_away()
	Game.fish_in_scenario = false
	finish()


## Закрыто: дороги нет, и тень встаёт снаружи — что бы ни пошло на стены.
func _shut_places() -> void:
	_pick("дом из досок, дверь закрыта", HOUSE, false)
	_pick("каменный дом, дверь закрыта", HOUSE, false, IDs.T.STONE)
	_pick("дом из панелей, дверь закрыта", HOUSE, false, IDs.T.ROOM_PANEL)
	_pick("дом без двери", _swap(HOUSE, "D", "#"), false)
	_pick("дырка в трёх клетках от земли", HIGH_HOLE, false)
	var spot: Vector2i = _pick("нора с заложенным входом", BURROW, false)
	ok("нора: тень встаёт на землю прямо над ней", spot == Vector2i(0, -6), str(spot))
	_pick("шахта, накрытая досками", _shaft("##", "      "), false)
	_pick("шахта с дверью внизу", _shaft("..", "...D  "), false)
	_pick("длинный ход, шахта накрыта", _shaft("##", " ".repeat(LONG)), false)
	spot = _pick("ствол в одну клетку накрыт", _well("#"), false)
	ok("глубокая нора: тень и тут встаёт прямо над ней", spot == Vector2i(0, -47), str(spot))
	_pick("кладовая заперта, прихожая открыта", PANTRY, false)
	_pick("пещерка в обрыве", _cliff(), false)


## Открыто: вход снаружи, и дорога от него доводит до сундука.
func _open_places() -> void:
	_pick("открытая дверь", _swap(HOUSE, "D", "d"), true)
	_pick("окно в клетке от земли", LOW_HOLE, true)
	_pick("дырка в крыше", ROOF_HOLE, true)
	var spot: Vector2i = _pick("забор без крыши", FENCE, true)
	ok("забор: тень выходит прямо во дворе", spot.y == 0 and absi(spot.x) <= 5, str(spot))
	_pick("домик на сваях", PORCH, true)
	_pick("яма под сундуком", HOLLOW, true)
	_pick("яма вокруг сундука", PIT, true)
	_pick("открытая шахта", _shaft("..", "      "), true)
	_pick("длинный ход", _shaft("..", ".".repeat(LONG) + "      "), true)
	_pick("шахта уступами на 72 клетки", _ledges(4), true)
	_pick("ход змейкой", _maze(), true)
	spot = _pick("ствол в одну клетку на 47 вниз", _over_cave(_well(".")), true)
	ok("ствол: тень выходит у края наверху — не на сундуке и не в пещере под ним", spot.y == -47, str(spot))


## Тайник мастерской и небесный тайник рядом с меткой базы — не добыча: своё заперто — тень уйдёт ни с чем, а
## не пойдёт грызть чужой сундук (сид 20261228: игра звала чинить тайник мастерской).
func _treasure_next_door() -> void:
	var caches: Array = World.ruin_caches.map(func(cache: Dictionary) -> Vector2i: return cache["cell"])
	if not World.sky_cache.is_empty() and is_instance_valid(World.sky_cache.get("chest")):
		caches.append((World.sky_cache["chest"] as Chest).cell)
	var hunted: Array = []
	for cell: Vector2i in caches:
		Game.base_mark = cell + Vector2i(3, 0)
		Game.base_mark_set = true
		if Threat._raid_goals().has(cell):
			hunted.append(cell)
	Game.base_mark_set = false
	ok("тайник рядом с меткой базы — не добыча налёта", caches.size() >= 7 and hunted.is_empty(),
			"тайников %d, в добыче %s" % [caches.size(), str(hunted)])


## Отдаёт, где выйдет тень, — от постройки.
func _pick(what: String, rows: Array[String], open: bool, wall: int = IDs.T.PLANKS) -> Vector2i:
	_build(rows, wall)
	var pick: Dictionary = Threat._raid_pick()
	var entrance: Vector2i = pick.get("entrance", RaidGround.NOWHERE)
	var way: int = RaidGround.new().route(entrance, _goods[0]).size()
	var spot: Vector2i = entrance - _goods[0]
	ok("%s: %s" % [what, "тень дойдёт" if open else "тень останется снаружи"],
			pick.get("target", RaidGround.NOWHERE) == _goods[0] and entrance != RaidGround.NOWHERE
			and not _rooms.has(entrance) and absi(spot.x) + absi(spot.y) >= 2 and (way > 0) == open,
			"вход %s от сундука, дорога %d" % [str(spot), way])
	_clear()
	return spot


## Запертая грядка не сторожит двор: под ударом то, что стоит снаружи.
func _yard_first() -> void:
	_build(HOUSE_AND_YARD)
	ok("грядка заперта: цель — сундук во дворе", Threat._raid_pick()["target"] == _goods[1], str(Threat._raid_pick()))
	_set_door(IDs.T.DOOR_OPEN)
	ok("дверь открыта: цель — тёмная грядка", Threat._raid_pick()["target"] == _goods[0], str(Threat._raid_pick()))
	_clear()


## За предупреждение хозяин накрыл двор крышей или унёс грядку: место выхода и цель — уже новые.
func _changed_in_warning() -> void:
	_build(FENCE)
	_warn()
	var yard: Rect2i = Rect2i(_goods[0] - Vector2i(2, 2), Vector2i(9, 3))
	ok("двор без крыши: тень собиралась выйти в нём", yard.has_point(Threat.raid_entrance), str(Threat.raid_entrance - _goods[0]))
	for x in yard.size.x:
		World.set_tile(yard.position.x + x, yard.position.y, IDs.T.PLANKS)
	RaidCommon.tick(0.2)
	ok("накрыл двор крышей — тень вышла за забором", Game.raid_phase == 2 and not yard.has_point(Threat.raid_entrance)
			and RaidGround.new().route(Threat.raid_entrance, _goods[0]).is_empty(), str(Threat.raid_entrance - _goods[0]))
	Threat._raid_finish(false)
	_clear()
	_build(YARD_BED)
	_warn()
	_take(_goods[0])
	RaidCommon.tick(0.2)
	ok("унёс грядку в предупреждение — цель сундук", Game.raid_phase == 2 and Game.raid_target == _goods[1], str(Game.raid_target))
	_take(_goods[1])
	Threat.tick(STEP)
	ok("унёс и сундук, пока тень гудит у входа, — налёт кончился", Game.raid_phase == 3, "фаза %d" % Game.raid_phase)
	RaidCommon.tick(Balance.VENT_TELEGRAPH + 0.2)
	ok("тень так и не вышла", RaidCommon.raid_phantoms().is_empty(), str(RaidCommon.raid_phantoms().size()))
	_clear()


func _shut_house() -> void:
	_build(HOUSE)
	_warn()
	var how: String = await _raid()
	ok("закрытый дом: налёт не дошёл, сундук цел", how == "" and not _broken(0), "«%s»" % how)
	ok("закрытый дом: внутри тени не было", not _was_inside)
	ok("плашка: не дошёл", RaidCommon.plate().contains("не дошёл"), "«%s»" % RaidCommon.plate())
	_clear()


## Предупреждение дают затем, чтобы успеть закрыться. И наоборот: открыл — впустил.
func _door_in_time() -> void:
	_build(_swap(HOUSE, "D", "d"))
	_warn()
	_set_door(IDs.T.DOOR)
	var how: String = await _raid()
	ok("закрыл дверь во время предупреждения: не дошёл, сундук цел",
			how == "" and not _broken(0) and not _was_inside, "«%s», внутри: %s" % [how, _was_inside])
	_clear()
	_build(HOUSE)
	_warn()
	_set_door(IDs.T.DOOR_OPEN)
	how = await _raid()
	ok("открыл дверь во время предупреждения: вошла и сломала", how == "device" and _broken(0) and _was_inside,
			"«%s», внутри: %s" % [how, _was_inside])
	_clear()


func _hard_ways() -> void:
	for place: Array in [["домик на сваях", PORCH], ["яма вокруг сундука", PIT], ["шахта уступами", _ledges(4)],
			["ствол в одну клетку", _well(".")], ["ход змейкой", _maze()]]:
		_build(place[1])
		_warn()
		var how: String = await _raid()
		ok("%s: тень добралась" % place[0], how == "device" and _broken(0), "«%s»" % how)
		_clear()


## Постройку унесли из-под зубов: тень идёт к следующей, а не догрызает пустое место.
func _carried_away() -> void:
	_build(YARD)
	_warn()
	await _raid(true)
	ok("тень грызёт ближний сундук", Game.raid_target == _goods[0] and Threat.raid_gnaw_told, str(Game.raid_target))
	_take(_goods[0])
	Threat.tick(STEP)
	ok("сундук унесли — цель второй", Game.raid_phase == 2 and Game.raid_target == _goods[1], str(Game.raid_target))
	var how: String = await _raid()
	ok("дошла до второго и сломала", how == "device" and _broken(1), "«%s»" % how)
	(World.machines[_goods[1]] as MachineBase).raid_restart()
	Game.base_mark = _goods[1]
	_warn()
	await _raid(true)
	ok("следующей ночью грызёт единственный", Threat.raid_gnaw_told, str(Game.raid_target))
	var before: Array = [player.inv.count_of(IDs.I.SCRAP), Game.shift_fish]
	player.global_position = World.cell_to_world(_goods[1])
	_take(_goods[1])
	Threat.tick(STEP)
	var after: Array = [player.inv.count_of(IDs.I.SCRAP), Game.shift_fish]
	ok("унесли последний — налёт кончился, без награды", Game.raid_phase == 3 and Game.raid_damage == ""
			and RaidCommon.raid_phantoms().is_empty() and after == before,
			"фаза %d, %s → %s" % [Game.raid_phase, str(before), str(after)])
	_clear()


## Ночь до последнего мига предупреждения.
func _warn() -> void:
	RaidCommon.tick(Game.raid_remain + 0.3)   # итог прошлого налёта сошёл с плашки
	Game.raid_checked = RaidGround.NOWHERE
	_day += 1
	RaidCommon.arm(_day)
	Threat.tick(STEP)
	RaidCommon.tick(Game.raid_remain - 0.1)


## Налёт до конца — или до первого укуса. Отдаёт, что сломано.
func _raid(to_bite: bool = false) -> String:
	RaidCommon.tick(0.2)
	_was_inside = false
	var t: float = 0.0
	while Game.raid_phase == 2 and t < RAID_LIMIT:
		Game.time_of_day = 0.70
		var t0: float = now()
		await wait(STEP)
		var dt: float = now() - t0
		t += dt
		Threat.tick(dt)
		for ph in RaidCommon.raid_phantoms():
			_was_inside = _was_inside or _rooms.has(World.world_to_cell(ph.global_position))
			if ph.raid_gnawing and to_bite:
				return ""
			if ph.raid_gnawing:
				ph.raid_gnaw = maxf(ph.raid_gnaw, Balance.RAID_GNAW - 0.3)   # сколько грызёт — в raid_defend
	return Game.raid_damage


func _broken(n: int) -> bool:
	return (World.machines[_goods[n]] as MachineBase).raid_stopped


func _set_door(tile: int) -> void:
	for cell: Vector2i in _doors:
		World.set_tile(cell.x, cell.y, tile)


func _take(cell: Vector2i) -> void:
	var m = World.machines.get(cell)
	World.machines.erase(cell)
	if is_instance_valid(m):
		m.queue_free()


func _swap(rows: Array[String], what: String, by: String) -> Array[String]:
	var out: Array[String] = []
	for row: String in rows:
		out.append(row.replace(what, by))
	return out


## Ствол в две клетки на 28 вниз, внизу ход вбок. mouth — что в устье, way — начало хода.
func _shaft(mouth: String, way: String) -> Array[String]:
	var hole: String = ".." if mouth == ".." else "  "
	var rock: String = "=".repeat(way.length() + 5)
	var rows: Array[String] = [".".repeat(rock.length() + 4), "==%s%s" % [mouth, rock]]
	for _i in 24:
		rows.append("==%s%s" % [hole, rock])
	rows.append("==%s%s    =" % [hole, way.replace("D", "#")])
	rows.append("==%s%s    =" % [hole, way])
	rows.append("==%s%s C  =" % [hole, way])
	rows.append("====%s" % rock)
	return rows


## Шахта уступами: ствол на 18 клеток, ход вбок, снова ствол — hops раз.
func _ledges(hops: int) -> Array[String]:
	var wide: int = 6 * hops + 12
	var rows: Array[String] = [".".repeat(wide)]
	for hop in hops:
		var x: int = 2 + 6 * hop
		for y in 18:
			var hole: String = ".."
			if y >= 15:
				hole = "........" if hop < hops - 1 else "....       %s  " % ("C" if y == 17 else " ")
			rows.append("=".repeat(x) + hole + "=".repeat(wide - x - hole.length()))
	rows.append("=".repeat(wide))
	return rows


## Ствол в одну клетку глубже, чем видит обход, внизу — ниша с сундуком. mouth — что в устье.
func _well(mouth: String) -> Array[String]:
	var hole: String = "." if mouth == "." else " "
	var rows: Array[String] = ["..........", "===%s======" % mouth]
	for _i in RaidGround.SPAN_UP + 4:
		rows.append("===%s======" % hole)
	rows.append("===%s  ====" % hole)
	rows.append("===%sC ====" % hole)
	rows.append("==========")
	return rows


## Под картой — чужая пещера с выходом на волю: снаружи, рядом, а дороги к сундуку нет.
func _over_cave(rows: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for row: String in rows:
		out.append(row + ("==..=" if row.begins_with("=") else "....."))
	var cave: String = "=%s=" % ".".repeat(rows[0].length() + 3)
	out.append_array([cave, cave, "=".repeat(cave.length())])
	return out


## Пещерка в стене котлована: до дна далеко, и рядом с сундуком стоять негде — только на горе над ним.
func _cliff() -> Array[String]:
	var rows: Array[String] = ["....................", "=======............="]
	rows.append_array(["====   ............=", "==== C ............="])
	for _i in 12:
		rows.append("=======............=")
	rows.append("====================")
	return rows


## Подземный ход в три этажа змейкой: дорога сначала уводит от сундука, и это не «застряла».
func _maze() -> Array[String]:
	var hall: String = "===%s===" % " ".repeat(28)
	var west: String = "===  %s===" % "=".repeat(26)
	var east: String = "===%s  ===" % "=".repeat(26)
	var mouth: String = west.replace(" ", ".")
	var first: String = "===..%s===" % " ".repeat(26)
	return [".".repeat(34), mouth, mouth, first, first, east, east, hall, hall, west, west, hall,
			"===%s C===" % " ".repeat(26), "=".repeat(34)]


## Карта — на ровный двор далеко от лагеря. Метка базы — у первого сундука.
func _build(rows: Array[String], wall: int = IDs.T.PLANKS) -> void:
	var left: int = World.beacon_cell.x - 170
	var floor_y: int = World.surface[left]
	var land: int = 0
	while not rows[land].begins_with("="):
		land += 1
	for x in range(left - PAD, left + rows[0].length() + PAD):
		# Вниз — на весь обход: чужая пещера под картой меняла бы ответ от мира к миру.
		for y in range(floor_y - land - 2, floor_y + rows.size() - land + RaidGround.SPAN_DOWN):
			_put(Vector2i(x, y), IDs.T.AIR if y < floor_y else IDs.T.DIRT)
	var tiles: Dictionary = {"#": wall, "D": IDs.T.DOOR, "d": IDs.T.DOOR_OPEN, "=": IDs.T.DIRT}
	for j in rows.size():
		for i in rows[j].length():
			var cell: Vector2i = Vector2i(left + i, floor_y - land + j)
			var mark: String = rows[j][i]
			_put(cell, tiles.get(mark, IDs.T.AIR))
			match mark:
				" ":
					_rooms[cell] = true
				"D", "d":
					_doors.append(cell)
				"C":
					MachineBase.place_machine("Chest", cell)
					_goods.append(cell)
					if not Game.base_mark_set:
						Game.base_mark = cell
						Game.base_mark_set = true
				"B":
					RaidCommon.place_bed(cell, false)
					_goods.append(cell)


func _put(cell: Vector2i, tile: int) -> void:
	if tile == IDs.T.DIRT and World.is_solid_cell(cell):
		return   # земля уже есть, а какая — неважно
	if not _saved.has(cell):
		_saved[cell] = World.get_tile_v(cell)
	World.set_tile(cell.x, cell.y, tile)


func _clear() -> void:
	for cell: Vector2i in _goods:
		_take(cell)
	for cell: Vector2i in _saved:
		World.set_tile(cell.x, cell.y, _saved[cell])
	_saved.clear()
	_rooms.clear()
	_doors.clear()
	_goods.clear()
	Game.base_mark_set = false
