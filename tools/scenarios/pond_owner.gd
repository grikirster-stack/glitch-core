extends ScenarioBase
## Свой пруд — постройка хозяина (docs/workers.md § 4, «Свой пруд»; поручение владельца в чате).
## Замок, как у сундуков заброшенной фермы (NetLapse), считает выделенный сервер; здесь — без
## второго процесса (NetLapse.forced), как в farm_lapse_lock.
##  * хозяин пруда — тот, кто выпустил мальков в пустой пруд; мальки в живой пруд хозяина не
##    меняют; хозяин пишется в сохранение, файл до хозяев прудов — пруд ничей;
##  * хозяйки нет в мире — чужой герой у её пруда удочку не закидывает и слышит почему, работник
##    чужой удочки ждёт («пруд чужой»), удочка самой хозяйки ловит и без неё;
##  * хозяйка в мире — ловить могут её друзья; в одиночной игре замка нет; дикое озеро — ничьё;
##  * хозяйство хозяйки стало общим (срок вышел) — пруд ничей.

const ANNA: int = 7201
const BORIS: int = 7202
const T0: int = 1900000000
## Яма 6 × 2 (12 клеток воды — рыбе место на шесть), удочка — на правом берегу.
const POND_DX: int = 3
const POND_W: int = 6
const ROD_DX: int = 10
const LOCKED: String = "Пруд котика Аня доступен только хозяину и его друзьям."


## Игрок «в мире»: проверяем защиту и при хозяйке.
class Guest:
	extends Node2D
	var net_uid: int = 0
	var nick: String = ""
	var server_ghost: bool = false


var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _uid0: int = 0
var _nick0: String = ""
var _parked0: Dictionary = {}
var _chron0: Array = []
var _time0: float = 0.0


func run() -> void:
	player.invuln = 1.0e9
	_time0 = Game.time_of_day
	Game.time_of_day = 0.3
	_base = stand_in_corridor(ROD_DX - 1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	_uid0 = int(player.net_uid)
	_nick0 = String(player.nick)
	_parked0 = Net.parked.duplicate(true)
	_chron0 = Chronicle.list.duplicate(true)
	Game.waters_key = ""
	NetLapse.reset()
	NetLapse.forced = true
	Away.now_override = T0
	# Аня вышла из мира в час T0; в мире — Борис.
	Net.parked[ANNA] = {"nick": "Аня", "state": {}}
	NetLapse.touch(ANNA)
	player.net_uid = BORIS
	player.nick = "Борис"
	_pit()
	await wait(0.3)
	_claim()
	await _locked()
	await _online()
	_own_game()
	_wild()
	_lapse()
	_cleanup()
	finish()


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


func _water_cell() -> Vector2i:
	return Vector2i(_bx + POND_DX + POND_W - 1, _base)


func _pond() -> Dictionary:
	return Fishery.body_at(_water_cell())


## Выпустить рыбку из ведра в пруд — как ПКМ ведром с рыбкой.
func _release() -> void:
	player.inv.remove_id(IDs.I.BUCKET_FISH, player.inv.count_of(IDs.I.BUCKET_FISH))
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.BUCKET_FISH, 1)
	player.inv.selected = slot
	player.call("_use_bucket", _water_cell(), IDs.I.BUCKET_FISH)


func _claim() -> void:
	ok("пруд из ямы с водой — ещё ничей", Fishery.owner_of(_pond()) == -1 and int(_pond()["cap"]) == 6, str(_pond()))
	_release()
	ok("Борис выпустил малька в пустой пруд — пруд его", Fishery.owner_of(_pond()) == BORIS and Fishery.count(_pond()) == 1,
			str(_pond()))
	player.net_uid = ANNA
	_release()
	player.net_uid = BORIS
	ok("мальки Ани в живой пруд хозяина не меняют: это подарок", Fishery.owner_of(_pond()) == BORIS
			and Fishery.count(_pond()) == 2, str(_pond()))
	var kept: Array = Fishery.clean([_pond()])
	var old: Dictionary = _pond().duplicate()
	old.erase("owner")
	ok("хозяин пруда пишется в сохранение; файл до хозяев прудов — пруд ничей", int(kept[0]["owner"]) == BORIS
			and int(Fishery.clean([old])[0]["owner"]) == -1, str(kept))
	ok("дикое озеро и лужа двора — ничьи", Fishery.owner_of({"wild": 0, "owner": ANNA}) == -1
			and not NetLapse.pond_locked({"wild": 0, "owner": ANNA}, BORIS))


func _rod() -> WorkRod:
	var rod: WorkRod = World.machines.get(Vector2i(_bx + ROD_DX, _row)) as WorkRod
	if rod == null:
		rod = put_machine("Rod", Vector2i(_bx + ROD_DX, _row), 0) as WorkRod
		if rod != null:
			rod.stamp(player)
	return rod


func _locked() -> void:
	var pond: Dictionary = _pond()
	pond["owner"] = ANNA
	pond["fish"] = 4.0
	var rod: WorkRod = _rod()
	if rod == null:
		ok("удочка на берегу", false)
		return
	await wait(0.2)
	UI.hud.clear_notes()
	player.global_position = World.cell_to_world(Vector2i(_bx + ROD_DX, _row))
	rod.interact(player)
	ok("Ани нет в мире: Борис у её пруда удочку не закидывает и слышит почему", rod.cast == WorkRod.Cast.IDLE
			and note_has(LOCKED), _notes())
	ok("работник удочки Бориса у пруда Ани ждёт — «пруд чужой»", rod.owner_uid == BORIS
			and rod.work_why() == Workplace.Why.LOCKED, "why %d" % rod.work_why())
	rod.why = Workplace.Why.LOCKED
	rod.state = Workplace.St.IDLE
	ok("подпись над работником и строка — что пруд чужой", rod.why_short() == "пруд чужой"
			and Tr.shown(rod._why_word()) == "ждёт: пруд чужой", rod.why_short())
	rod.why = Workplace.Why.NONE
	rod.owner_uid = ANNA
	ok("удочка самой Ани в её пруду ловит и без неё", rod.work_why() != Workplace.Why.LOCKED, "why %d" % rod.work_why())
	rod.owner_uid = BORIS


func _online() -> void:
	var anna := Guest.new()
	anna.net_uid = ANNA
	Game.players.append(anna)
	var rod: WorkRod = _rod()
	UI.hud.clear_notes()
	rod.interact(player)
	ok("Аня в мире — её пруд по-прежнему защищён", rod.cast == WorkRod.Cast.IDLE
			and note_has(LOCKED) and rod.work_why() == Workplace.Why.LOCKED, _notes())
	var cell: Vector2i = _water_cell()
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.BUCKET, 1)
	player.inv.selected = slot
	player._use_bucket(cell, IDs.I.BUCKET)
	ok("чужой пруд нельзя вычерпать", player.inv.selected_stack().id == IDs.I.BUCKET and World.get_tile_v(cell) == IDs.T.WATER)
	var wall: Vector2i = cell + Vector2i.RIGHT
	var tile: int = World.get_tile_v(wall)
	player._break_tile(wall)
	ok("берег нельзя разрушить", tile != IDs.T.AIR and World.get_tile_v(wall) == tile)
	select_empty_slot()
	NetLapse.friends[ANNA] = [BORIS]
	rod.interact(player)
	ok("друг хозяйки может ловить", rod.cast == WorkRod.Cast.CAST and rod.work_why() != Workplace.Why.LOCKED)
	NetLapse.friends.erase(ANNA)
	rod.cast = WorkRod.Cast.BITE
	var fish: int = Fishery.count(_pond())
	rod.interact(player)
	rod._midway()
	ok("доступ отозван до поклёвки — и герой, и работник оставили рыбу в пруду",
			rod.cast == WorkRod.Cast.IDLE and rod._carry == 0 and Fishery.count(_pond()) == fish)
	Game.players.erase(anna)
	anna.free()
	await wait(0.1)


func _own_game() -> void:
	NetLapse.forced = false
	var rod: WorkRod = _rod()
	UI.hud.clear_notes()
	rod.interact(player)
	ok("одиночная игра — замка у пруда нет", rod.cast == WorkRod.Cast.CAST and not note_has(LOCKED), _notes())
	rod.interact(player)
	NetLapse.forced = true


func _wild() -> void:
	ok("в своём пруду без хозяина ловит любой", not NetLapse.pond_locked({"wild": -1, "owner": -1}, BORIS)
			and NetLapse.pond_locked(_pond(), BORIS) and not NetLapse.pond_locked(_pond(), ANNA))


func _lapse() -> void:
	var freed: int = NetLapse.release(ANNA)
	ok("хозяйство Ани стало общим — её пруд ничей, рыбачить может любой", freed >= 1
			and Fishery.owner_of(_pond()) == -1 and not NetLapse.pond_locked(_pond(), BORIS), "освобождено %d" % freed)


func _cleanup() -> void:
	remove_machine(Vector2i(_bx + ROD_DX, _row))
	for x in range(_bx + POND_DX, _bx + POND_DX + POND_W):
		for y in [_base, _base + 1]:
			World.set_fluid(Vector2i(x, y), 0)
			World.set_tile(x, y, IDs.T.STONE)
	player.inv.remove_id(IDs.I.BUCKET_FISH, player.inv.count_of(IDs.I.BUCKET_FISH))
	player.inv.remove_id(IDs.I.BUCKET, player.inv.count_of(IDs.I.BUCKET))
	player.net_uid = _uid0
	player.nick = _nick0
	Net.parked = _parked0
	NetLapse.forced = false
	NetLapse.reset()
	Away.now_override = -1
	Chronicle.list = _chron0
	Game.waters_key = ""
	Game.waters = []
	Game.time_of_day = _time0
	player.invuln = 0.0
	clear_input()


func _notes() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		parts.append(String(n.get("text", "")))
	return " | ".join(parts)
