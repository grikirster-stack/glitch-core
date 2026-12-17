extends ScenarioBase
## Ручной червь шипит на копателя (ADR-024, «Тени и червь»; #1316): они делят одни тоннели.
##  * копатель дальше шести клеток от норы, тень-эхо рядом и копатель налёта червя не тревожат;
##  * копатель ближе шести клеток — «ШШ!» над норой, и он бежит от неё, как от Мура; герою рядом
##    сказано, что случилось;
##  * спящий (голодный) червь шипит тоже; второй раз за смену герою об этом не говорят;
##  * червь в рейсе копателя не видит — нора пуста;
##  * запись сети норы несёт «шипит» (девятый байт хвоста): у клиента «ШШ!» тоже.

var _floor_y: float = 0.0
var _mid_x: float = 0.0
var _cell: Vector2i = Vector2i.ZERO
var _burrow: WormBurrow = null


func run() -> void:
	await wait(0.3)
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	Game.time_of_day = Balance.NIGHT_START + 0.02
	_clearing()
	WormBurrow._scare_told.clear()
	_burrow = put_machine("WormBurrow", _cell, 0) as WormBurrow
	if _burrow == null:
		finish()
		return
	_burrow.adopt(player, 3)
	_stand_hero(-40.0)
	await wait(0.4)
	ok("нора с червём на площадке, червь дома", _burrow.has_worm and _burrow.state != WormBurrow.St.AWAY,
			"состояние %d" % _burrow.state)
	await _ignored()
	await _scares()
	await _sleepy()
	await _away()
	_net()
	_cleanup()
	remove_machine(_cell)
	clear_input()
	Game.time_of_day = 0.3
	player.invuln = 0.0
	finish()


func _cleanup() -> void:
	for p in get_tree().get_nodes_in_group("phantom"):
		p.queue_free()


## Ровная каменная площадка в стороне от лагеря: копателю и тени ничто не мешает.
func _clearing() -> void:
	var x: int = World.beacon_cell.x - 55
	var row: int = World.surface[x]
	for c in range(x - 30, x + 31):
		World.set_tile(c, row, IDs.T.STONE)
		for y in range(row - 5, row):
			World.set_tile(c, y, IDs.T.AIR)
	_cell = Vector2i(x, row - 1)
	_mid_x = World.cell_to_world(Vector2i(x, row)).x
	_floor_y = float(row * World.TILE)


## Точка на полу площадки в dx px от норы, для тела высотой h.
func _at(dx: float, h: float = Player.SIZE.y) -> Vector2:
	return Vector2(_mid_x + dx, _floor_y - h * 0.5 - 0.5)


func _stand_hero(dx: float) -> void:
	clear_input()
	player.global_position = _at(dx)
	player.vel = Vector2.ZERO


func _phantom(dx: float, kind: String, frozen: bool) -> Phantom:
	var p: Phantom = spawn_phantom_at(_at(dx), kind) as Phantom
	if p != null:
		p.global_position = _at(dx)
		p.set_physics_process(not frozen)
	return p


func _ignored() -> void:
	var far: Phantom = _phantom(Balance.PET_SCARE_R + 70.0, "burrower", true)
	var raider: Phantom = _phantom(50.0, "burrower", true)
	if raider != null:
		raider.raid = true
	var echo: Phantom = _phantom(40.0, "echo", true)
	await wait(0.8)
	ok("копатель дальше шести клеток, копатель налёта и тень-эхо у норы червя не тревожат",
			_burrow.burrowers_scared == 0 and far != null and far._forced_flee <= 0.0 and raider != null
			and raider._forced_flee <= 0.0 and echo != null and echo._forced_flee <= 0.0 and _burrow._hiss_t <= 0.0,
			"отогнал %d" % _burrow.burrowers_scared)
	_cleanup()
	await wait(0.2)


func _scares() -> void:
	UI.hud.clear_notes()
	var digger: Phantom = _phantom(64.0, "burrower", false)
	if digger == null:
		ok("копатель у норы появился", false)
		return
	var scared: bool = await wait_until(func() -> bool: return _burrow.burrowers_scared >= 1, 2.0)
	var flags: int = int(_burrow.net_state()[_burrow.net_state().size() - 1])
	ok("копатель в четырёх клетках от норы — «ШШ!», и он бежит от неё", scared and _burrow._hiss_t > 0.0
			and digger._forced_flee > 0.0 and digger.state == Phantom.St.FLEE and (flags & WormBurrow.NF_HISS) != 0,
			"гон %.1f с, флаги %d" % [digger._forced_flee, flags])
	ok("герою рядом сказано: «Червь … шипит на копателя»", note_has("шипит на копателя"), _notes())
	var ran: bool = await wait_until(func() -> bool:
		return not is_instance_valid(digger) or digger.global_position.distance_to(_burrow.global_position) > Balance.PET_SCARE_R + 16.0, 6.0)
	ok("копатель ушёл дальше шести клеток от норы", ran, "%.0f px" % (digger.global_position.distance_to(_burrow.global_position)
			if is_instance_valid(digger) else -1.0))
	_cleanup()
	await wait(0.2)


func _sleepy() -> void:
	_burrow._go(WormBurrow.St.SLEEP, WormBurrow.Why.HUNGRY)
	_burrow._timer = 999.0
	_burrow._scare_cd = 0.0
	_burrow._hiss_t = 0.0
	var before: int = _burrow.burrowers_scared
	UI.hud.clear_notes()
	await wait(0.3)
	var digger: Phantom = _phantom(-64.0, "burrower", false)
	var woke: bool = await wait_until(func() -> bool: return _burrow.burrowers_scared > before, 2.0)
	ok("спящий червь тоже шипит на копателя", woke and digger != null and digger._forced_flee > 0.0)
	ok("второй раз за смену герою об этом не говорят", not note_has("шипит на копателя"), _notes())
	_cleanup()
	await wait(0.2)


func _away() -> void:
	_burrow._go(WormBurrow.St.AWAY, WormBurrow.Why.NONE)
	_burrow._timer = 999.0
	_burrow._trip = 999.0
	_burrow._scare_cd = 0.0
	_burrow._hiss_t = 0.0
	var before: int = _burrow.burrowers_scared
	var digger: Phantom = _phantom(48.0, "burrower", true)
	await wait(0.8)
	ok("червь в рейсе копателя не видит: нора пуста", _burrow.burrowers_scared == before and digger != null
			and digger._forced_flee <= 0.0, "отогнал %d" % (_burrow.burrowers_scared - before))
	_cleanup()
	_burrow._go(WormBurrow.St.HOME, WormBurrow.Why.NONE)
	await wait(0.2)


func _net() -> void:
	_burrow._hiss_t = 1.0
	var pack: PackedByteArray = _burrow.net_state()
	var twin: WormBurrow = MachineBase.create("WormBurrow") as WormBurrow
	var used: int = twin.apply_net_state(pack)
	ok("запись сети норы: девятый байт хвоста — «шипит», клиент рисует «ШШ!»", used == pack.size()
			and pack.size() == MachineBase.NET_BASE_BYTES + WormBurrow.NET_TAIL and WormBurrow.NET_TAIL == 9
			and twin._hiss_t > 0.0 and twin.has_worm, "прочитано %d из %d" % [used, pack.size()])
	twin.free()
	_burrow._hiss_t = 0.0
	var quiet: WormBurrow = MachineBase.create("WormBurrow") as WormBurrow
	quiet.apply_net_state(_burrow.net_state())
	ok("не шипит — и у клиента тихо", quiet._hiss_t <= 0.0)
	quiet.free()


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
