extends ScenarioBase
## Табличка запаса над водой без удочки (docs/workers.md § 4: «над прудом та же надпись, что над
## озером»; поручение владельца в чате, пункт 2 списка «На согласование»).
##  * у дикого озера табличка «рыб / предел» — когда герой рядом; далеко — её не видно;
##  * лапками поймал — на табличке рыбкой меньше;
##  * у озера удочка — табличку рисует она, своей у озера нет; удочку убрали — табличка вернулась;
##  * у берега откололась лужица — запас озера цел; озеро без рыбы (и из старого сохранения) оживает само;
##  * свой пруд с рыбой — та же табличка над серединой верхнего ряда воды; пустой пруд — без неё.

const POND_DX: int = 3
const POND_W: int = 6

var _base: int = 0
var _bx: int = 0
var _wl: WaterLife = null
var _lake: int = -1


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(POND_DX + POND_W + 1)
	_bx = World.beacon_cell.x
	Game.waters_key = ""
	await wait(0.3)
	_wl = World.water_life
	for i in World.lakes.size():
		if not Fishery.is_puddle(i):
			_lake = i
			break
	ok("в мире есть живность и дикое озеро", _wl != null and is_instance_valid(_wl) and _lake >= 0, "озёр %d" % World.lakes.size())
	if _wl == null or _lake < 0:
		finish()
		return
	await _lake_label()
	await _rod_hides()
	_split()
	await _pond_label()
	_cleanup()
	finish()


func _sync() -> void:
	await wait(WaterLife.POND_SYNC + 0.3)


## Табличка над озером _lake, которую видно герою ({} — не видно).
func _lake_plate() -> Dictionary:
	var l: Array = World.lakes[_lake]
	for lb in _wl.shown_labels(player.global_position):
		var at: Vector2 = lb[0]
		var c: Vector2i = World.world_to_cell(at)
		if c.x >= int(l[0]) and c.x < int(l[0]) + int(l[1]) and c.y < int(l[2]):
			return {"at": at, "fish": int(lb[1]), "cap": int(lb[2])}
	return {}


func _stand_at_lake() -> void:
	var l: Array = World.lakes[_lake]
	var x: int = int(l[0]) - 2
	player.global_position = Vector2(float(x * World.TILE) + 8.0, float(World.surface[clampi(x, 0, World.W - 1)] * World.TILE) - 11.0)
	player.vel = Vector2.ZERO


func _lake_label() -> void:
	var lake: Dictionary = Fishery.wild(_lake)
	lake["fish"] = 8.0
	_stand_at_lake()
	await _sync()
	var plate: Dictionary = _lake_plate()
	ok("герой у дикого озера — над водой табличка «рыб / предел»", int(plate.get("fish", -1)) == 8
			and int(plate.get("cap", -1)) == Balance.FISH_LAKE_CAP, str(plate))
	lake["fish"] = 7.0   # поймали лапками
	await _sync()
	ok("рыбкой меньше — и на табличке меньше", int(_lake_plate().get("fish", -1)) == 7, str(_lake_plate()))
	var far: Vector2 = player.global_position
	player.global_position = far + Vector2(float((WaterLife.LABEL_CELLS + 30) * World.TILE), 0.0)
	var hidden: bool = _lake_plate().is_empty()
	player.global_position = far
	player.vel = Vector2.ZERO
	ok("герой далеко — табличку не видно", hidden and not _lake_plate().is_empty())


func _rod_hides() -> void:
	var l: Array = World.lakes[_lake]
	var spot: Vector2i = Vector2i(int(l[0]) - 1, int(l[2]) - 1)
	var rod: WorkRod = put_machine("Rod", spot, 0) as WorkRod
	if rod == null:
		ok("удочка на берегу озера", false)
		return
	await _sync()
	ok("у озера удочка — своей таблички у озера нет: её рисует удочка", rod.water != Vector2i.ZERO
			and Fishery.lake_index(rod.cell + rod.water) == _lake and _lake_plate().is_empty(), "вода удочки %s" % str(rod.water))
	remove_machine(spot)
	await _sync()
	ok("удочку убрали — табличка над озером вернулась", not _lake_plate().is_empty())


## Лужица под дном озера: в его чаше, а водой с ним не соединена (сохранение ребёнка, 23.12.2026).
func _split() -> void:
	var l: Array = World.lakes[_lake]
	var hole: Vector2i = Vector2i(int(l[0]) + int(l[1]) / 2, int(l[2]) + int(l[3]) + 1)
	var was: Dictionary = {}
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c: Vector2i = hole + Vector2i(dx, dy)
			was[c] = World.get_tile_v(c)
			if was[c] != IDs.T.WATER:
				World.set_tile(c.x, c.y, IDs.T.STONE)
	World.set_tile(hole.x, hole.y, IDs.T.AIR)
	World.set_fluid(hole, World.FLUID_MAX)
	var lake: Dictionary = Fishery.wild(_lake)
	lake["fish"] = 8.0
	var bit: Dictionary = Fishery.body_at(hole)
	ok("лужица в чаше озера — не озеро: рыба в озере цела", World.get_tile_v(hole) == IDs.T.WATER and int(bit["wild"]) < 0
			and int(bit["cap"]) == 0 and is_equal_approx(float(lake["fish"]), 8.0) and int(lake["cap"]) == Balance.FISH_LAKE_CAP,
			"%s · озеро %s" % [str(bit), str(lake)])
	World.set_fluid(hole, 0)
	for c: Vector2i in was:
		if was[c] != IDs.T.WATER:
			World.set_tile(c.x, c.y, was[c])
	# Так лежало в сохранении: рыбы ноль, предел ноль.
	lake["fish"] = 0.0
	lake["cap"] = 0
	for i in int(Balance.DAY_LENGTH):
		Fishery.tick(1.0)
	ok("озеро без рыбы за смену ожило само и снова клюёт", Fishery.bites(lake) and int(lake["cap"]) == Balance.FISH_LAKE_CAP,
			str(lake))
	lake["fish"] = 7.0


## Яма в полу коридора, полная воды, по бокам — камень.
func _pit() -> void:
	for x in range(_bx + POND_DX, _bx + POND_DX + POND_W):
		for y in [_base, _base + 1]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
		World.set_tile(x, _base + 2, IDs.T.STONE)
	for y in [_base, _base + 1]:
		World.set_tile(_bx + POND_DX - 1, y, IDs.T.STONE)
		World.set_tile(_bx + POND_DX + POND_W, y, IDs.T.STONE)


## Табличка над своим прудом, которую видно герою ({} — не видно).
func _pond_plate() -> Dictionary:
	for lb in _wl.shown_labels(player.global_position):
		var c: Vector2i = World.world_to_cell(lb[0])
		if c.x >= _bx + POND_DX and c.x < _bx + POND_DX + POND_W and c.y < _base:
			return {"at": lb[0], "fish": int(lb[1]), "cap": int(lb[2])}
	return {}


func _pond_label() -> void:
	_pit()
	player.global_position = World.cell_to_world(Vector2i(_bx + POND_DX + POND_W + 1, _base - 1))
	player.vel = Vector2.ZERO
	var cell: Vector2i = Vector2i(_bx + POND_DX + 1, _base + 1)
	Fishery.body_at(cell)
	await _sync()
	ok("пустой пруд — без таблички", _pond_plate().is_empty(), str(_wl.labels))
	var body: Dictionary = Fishery.body_at(cell)
	body["fish"] = 3.0
	await _sync()
	var plate: Dictionary = _pond_plate()
	var mid: float = (World.cell_to_world(Vector2i(_bx + POND_DX, _base)).x + World.cell_to_world(Vector2i(_bx + POND_DX + POND_W - 1, _base)).x) * 0.5
	ok("свой пруд с рыбой — та же табличка над серединой воды", int(plate.get("fish", -1)) == 3
			and int(plate.get("cap", -1)) == 6 and is_equal_approx(float((plate.get("at", Vector2.ZERO) as Vector2).x), mid), str(plate))


func _cleanup() -> void:
	for x in range(_bx + POND_DX, _bx + POND_DX + POND_W):
		for y in [_base, _base + 1]:
			World.set_fluid(Vector2i(x, y), 0)
			World.set_tile(x, y, IDs.T.STONE)
	Game.waters_key = ""
	Game.waters = []
	player.invuln = 0.0
	clear_input()
