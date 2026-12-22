extends ScenarioBase
## Передышка после налёта: пока сломанное тенями рядом с меткой базы не починено, новый налёт не
## приходит. Раньше тени каждую ночь били одну и ту же сломанную постройку: в игре ребёнка —
## 17 налётов из 17, все с поломкой, пока хозяин был в Мурграде за сотню клеток.

const NIGHTS: int = 7
## Полка с сундуком — в двух клетках над землёй: выше тень не запрыгнет и выберет другой сундук.
const SHELF: Vector2i = Vector2i(6, -2)

var _day: int = 2


func run() -> void:
	var far: Vector2 = player.global_position + Vector2(100.0 * World.TILE, -30.0 * World.TILE)
	var chest_cell: Vector2i = _flat_chest()
	var chest: Chest = World.machines.get(chest_cell) as Chest
	ok("сундук у метки базы стоит", chest != null, str(chest_cell))
	if chest == null:
		finish()
		return
	chest.slots[0] = ItemStack.new(IDs.I.CRYSTAL, 5)
	var hits: int = 0
	var raids: int = 0
	for _n in NIGHTS:
		player.global_position = far
		var res: String = _night()
		raids += int(res != "тихо")
		hits += int(res == "device")
	print("ЗАМЕР хозяин далеко: ночей %d, налётов %d, поломок %d, сломано построек %d" % [NIGHTS, raids, hits, _broken().size()])
	ok("хозяина нет: налёт один, дальше тихо", raids == 1 and hits == 1, "налётов %d, поломок %d" % [raids, hits])
	ok("сломана одна постройка", _broken().size() == 1, str(_broken().size()))
	ok("в сундуке всё цело", chest.slots[0].id == IDs.I.CRYSTAL and chest.slots[0].count == 5)
	# Передышка переживает сохранение: отметка поломки лежит в постройке.
	var state: Dictionary = Threat.save_state()
	Threat.load_state(state)
	ok("после загрузки тихо", _night() == "тихо")
	var hurt: MachineBase = _broken()[0]
	await _hint(hurt)
	# Хозяин дома, но не починил: тени тоже ждут.
	ok("хозяин дома, поломка на месте: тихо", _night() == "тихо")
	# Починка посреди тихой ночи не зовёт теней тут же.
	hurt.raid_restart()
	Threat.tick(0.05)
	ok("починил ночью — этой ночью тихо", Game.raid_phase == 0)
	ok("следующей ночью налёт снова идёт", _night() == "device")
	ok("сломана снова одна постройка", _broken().size() == 1, str(_broken().size()))
	# Не чинит, а убирает: ломать опять есть что.
	var gone: MachineBase = _broken()[0]
	World.machines.erase(gone.cell)
	gone.queue_free()
	var next: String = _night()
	ok("сломанное убрали — налёты идут", next == "device", next)
	# Поломка за пределами базы передышки не даёт.
	for m in _broken():
		m.raid_restart()
	var away_cell: Vector2i = World.beacon_cell + Vector2i(40, -3)
	World.set_tile(away_cell.x, away_cell.y, IDs.T.AIR)
	MachineBase.place_machine("Chest", away_cell)
	(World.machines[away_cell] as Chest).raid_stop()
	next = _night()
	ok("поломка вдали от метки не в счёт", next == "device", next)
	# Удар пришёл, когда цель уже убрали: дальние постройки ни при чём.
	for m in _broken():
		m.raid_restart()
	ok("ближайшая постройка — только у базы",
			Threat._raid_nearest_machine(World.beacon_cell + Vector2i(80, -60)) == null)
	finish()


## Плашка у помятого сундука говорит, чем чинить; камень в лапе — зовёт починить.
func _hint(hurt: MachineBase) -> void:
	ok("помят сундук", hurt is Chest, hurt.kind)
	player.global_position = World.cell_to_world(hurt.cell) + Vector2(14.0, 0.0)
	player.vel = Vector2.ZERO
	player.inv.selected = 0
	player.inv.slots[0] = ItemStack.new()
	aim(hurt.global_position)
	var line: String = UI.hud._hint_for(player.global_position)
	ok("плашка говорит, чем чинить", line == UI.hud.HINT_CHEST_DENTED, "«%s»" % line)
	player.inv.slots[0] = ItemStack.new(IDs.I.STONE, 2)
	line = UI.hud._hint_for(player.global_position)
	ok("камень в лапе — починить", line == UI.hud.HINT_REPAIR, "«%s»" % line)
	# Курсор в стороне, на пустой клетке: E всё равно чинит — и плашка об этом, а не «поставить».
	aim(hurt.global_position + Vector2(0.0, -2.0 * World.TILE))
	await wait(0.1)
	line = UI.hud._hint_for(player.global_position)
	ok("курсор в стороне — всё равно починить", line == UI.hud.HINT_REPAIR, "«%s»" % line)
	player.inv.slots[0] = ItemStack.new()
	# Телефон: пустой свой сундук и помятым можно забрать — кнопка в плашке остаётся.
	var box: Chest = World.machines.get(World.beacon_cell + SHELF) as Chest
	var kept_slot: ItemStack = box.slots[0]
	var was_hp: float = box.hp
	box.slots[0] = ItemStack.new()
	box.hp = 20.0
	player.global_position = World.cell_to_world(box.cell) + Vector2(14.0, 0.0)
	aim(box.global_position)
	await wait(0.1)
	var touch: bool = UI.touch_on
	UI.touch_on = true
	line = UI.hud._hint_for(player.global_position)
	UI.touch_on = touch
	ok("телефон: помятый пустой сундук — «Забрать» и чем чинить",
			line.contains("забрать: Сундук") and line.contains("камень"), "«%s»" % line)
	box.slots[0] = kept_slot
	box.hp = was_hp


## Одна ночь целиком: тихо, либо чем кончился налёт.
func _night() -> String:
	_day += 1
	RaidCommon.arm(_day)
	var before: int = Game.raid_number
	Threat.tick(0.05)
	if Game.raid_number == before:
		return "тихо"
	RaidCommon.tick(Game.raid_remain + 0.2)
	RaidCommon.tick(Balance.VENT_TELEGRAPH + 0.2)
	for ph in RaidCommon.raid_phantoms():
		ph.global_position = World.cell_to_world(Game.raid_target)
		ph.approach_at = ph.global_position
		ph.approach_t = 4.0
		ph.raid_gnaw = Balance.RAID_GNAW   # догрызла: здесь проверяют, что после поломки
		ph.state = ph.St.CHASE
	for _i in 8:
		if Game.raid_phase != 2:
			break
		Game.time_of_day = 0.70
		Threat.tick(0.05)
		for ph in RaidCommon.raid_phantoms():
			ph._physics_process(0.05)
	var damage: String = Game.raid_damage
	RaidCommon.tick(Game.raid_remain + 0.3)
	return damage if damage != "" else "не дошёл"


func _broken() -> Array:
	var out: Array = []
	for m in World.machines.values():
		if is_instance_valid(m) and m is MachineBase and m.raid_stopped:
			out.append(m)
	return out


func _flat_chest() -> Vector2i:
	var cell: Vector2i = World.beacon_cell + SHELF
	for y in range(-1, 2):
		for x in range(-1, 2):
			World.set_tile(cell.x + x, cell.y + y, IDs.T.STONE if y == 1 else IDs.T.AIR)
	MachineBase.place_machine("Chest", cell)
	return cell
