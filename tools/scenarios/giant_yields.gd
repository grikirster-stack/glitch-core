extends ScenarioBase
## Большой Мур не отбирает E у построек (#753; жалоба: «Мур подошёл к споровой грядке, торчит
## там и получает любовь — урожай не собрать»).
##  * Мур стоит у грядки с волокном на лотке: цель E и подсказка — грядка, E забирает волокно,
##    Мура никто не гладит;
##  * лоток пуст — E снова гладит Мура (+здоровье);
##  * курсор на Муре — гладим его, даже когда лоток полон; курсор на грядке — грядка;
##  * тап и ПКМ: по грядке — грядка, по голове Мура и по его ногам — Мур, мимо — ничего;
##  * рубим дерево, у которого стоит спокойный Мур, — он не обижается, и пока
##    кнопку держат после — тоже; взмах по нему самому — обижает;
##  * сундук и дверь рядом с Муром: E открывает сундук, E открывает дверь;
##  * сердитый Мур без фрукта в лапе E у грядки не отбирает; с яблоком — E мирит сразу,
##    волокно остаётся на лотке.

var _ax: int = 0
var _fy: int = 0
var _g: GiantCat = null
var _bed: SporeBed = null
var _bed_cell: Vector2i = Vector2i.ZERO
var _chest_cell: Vector2i = Vector2i.ZERO
var _door_cell: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.mobs_in_scenario = true
	Game.fish_in_scenario = false
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	await wait(0.3)
	for old in get_tree().get_nodes_in_group("giant_cat"):
		old.free()
	Game._giant = null
	Game._giant_seed = -1
	Game._tick_giant()
	_g = Game.giant() as GiantCat
	ok("Большой Мур есть", _g != null)
	if _g == null:
		_cleanup()
		return
	_arena()
	await wait(0.4)
	await _bed_first()
	await _pet_when_idle()
	_aimed()
	_taps()
	await _chop_near()
	await _chest_and_door()
	await _angry()
	_cleanup()


## Свободное место для площадки: ни терминала, ни ядра, ни домика Мурграда ближе FREE клеток.
## Иначе E достался бы им (терминал читают, житель у дома разговаривает) — и проверка
## была бы не про Мура.
const FREE: int = 24
## Озеро (и лужа двора) — не ближе стольких клеток от середины площадки: полуширина площадки
## 10 и берег. На сиде 6006 площадка легла на озеро: вода ушла, рачок со дна упал на каменный
## пол в 9 px от героя, и E ловила рачка, а не брала волокно с лотка (рачок рядом важнее
## постройки, если курсор не на ней, — так задумано).
const LAKE_GAP: int = 16


func _spot_free(x: int) -> bool:
	for t in World.terminals:
		if absi((t as Vector2i).x - x) <= FREE:
			return false
	if Game.core_cell.x >= 0 and absi(Game.core_cell.x - x) <= FREE:
		return false
	for r in World.protected_rects:
		if x >= (r as Rect2i).position.x - FREE and x <= (r as Rect2i).end.x + FREE:
			return false
	for l in World.lakes:
		if x >= int(l[0]) - LAKE_GAP and x < int(l[0]) + int(l[1]) + LAKE_GAP:
			return false
	return true


func _free_spot(from: int) -> int:
	for step in range(0, World.W, 6):
		for side in [1, -1]:
			var x: int = from + side * step
			if x >= 30 and x <= World.W - 30 and _spot_free(x):
				return x
	return clampi(from, 30, World.W - 30)


## Площадка: ровный каменный пол, Мур стоит столбом (как спящий), герой — в его клетке,
## грядка — справа от героя, сундук и дверь позже встанут слева.
func _arena() -> void:
	_ax = _free_spot(World.world_to_cell(_g.global_position).x + 40)
	_fy = World.surface[_ax]
	for x in range(_ax - 10, _ax + 11):
		for y in range(_fy - 8, _fy):
			if World.machines.has(Vector2i(x, y)):
				remove_machine(Vector2i(x, y))
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, _fy, IDs.T.STONE)
		World.set_tile(x, _fy + 1, IDs.T.STONE)
	_g.global_position = Vector2(float(_ax * World.TILE) + 8.0, float(_fy * World.TILE) - _g.size.y * 0.5 - 0.5)
	_g.vel = Vector2.ZERO
	_g.home = _g.global_position
	_g.state = GiantCat.St.WANDER
	# Мур «торчит»: не гуляет и не просыпается посреди проверки.
	_g.set_physics_process(false)
	clear_plants(_g.global_position)
	_bed_cell = Vector2i(_ax + 1, _fy - 1)
	_chest_cell = Vector2i(_ax - 1, _fy - 1)
	_door_cell = Vector2i(_ax - 2, _fy - 1)
	_bed = put_machine("SporeBed", _bed_cell, 0) as SporeBed
	player.global_position = World.cell_to_world(Vector2i(_ax, _fy - 1))
	player.vel = Vector2.ZERO
	player.hp = 50.0
	select_empty_slot()
	_aim_away()


## Курсор — в небо над героем: ни на постройке, ни на Муре.
func _aim_away() -> void:
	aim(player.global_position + Vector2(0.0, -160.0))


func _kind() -> String:
	return String(player.interact_target().get("kind", ""))


func _petted() -> bool:
	return _g._pet_at.has(player.get_instance_id())


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.15)


# ------------------------------------------------------------------ грядка и Мур

func _bed_first() -> void:
	ok("рядом ни терминала, ни жителя, ни двери домика — E делят только Мур и постройки",
			_spot_free(_ax) and player._village_target(player.global_position).is_empty()
			and player._entry_door().is_empty(), "столбец %d" % _ax)
	ok("грядка поставлена, герой дотягивается и до неё, и до Мура", _bed != null
			and _bed.global_position.distance_to(player.global_position) < Player.E_MACHINE
			and _g.global_position.distance_to(player.global_position) < Player.E_GIANT,
			"до грядки %.0f px, до Мура %.0f px" % [_bed.global_position.distance_to(player.global_position) if _bed != null else -1.0,
			_g.global_position.distance_to(player.global_position)])
	if _bed == null:
		return
	_bed.tray = 2
	var fiber0: int = player.inv.count_of(IDs.I.SPORE_FIBER)
	await wait(0.2)
	var tg: Dictionary = player.interact_target()
	ok("Мур у грядки с волокном: цель E — грядка", String(tg.get("kind", "")) == Player.ET_SPORE_BED
			and tg.get("node") == _bed, String(tg.get("kind", "")))
	ok("и подсказка — про волокно", UI.hud.hint_text == HUD.HINT_SPORE_BED, "«%s»" % UI.hud.hint_text)
	await _tap_e()
	ok("E забирает волокно с лотка", _bed.tray == 0 and player.inv.count_of(IDs.I.SPORE_FIBER) == fiber0 + 2,
			"на лотке %d, в рюкзаке +%d" % [_bed.tray, player.inv.count_of(IDs.I.SPORE_FIBER) - fiber0])
	ok("Мура при этом никто не гладил", not _petted() and is_equal_approx(player.hp, 50.0), "здоровье %.0f" % player.hp)


func _pet_when_idle() -> void:
	select_empty_slot()
	await wait(0.2)
	ok("лоток пуст — цель E и подсказка снова про Мура", _kind() == Player.ET_GIANT
			and UI.hud.hint_text == HUD.HINT_GIANT_PET, "%s, «%s»" % [_kind(), UI.hud.hint_text])
	await _tap_e()
	ok("E гладит Мура: +%d здоровья" % int(Balance.GIANT_PET_HEAL), _petted()
			and player.hp >= 50.0 + Balance.GIANT_PET_HEAL - 0.01, "здоровье %.0f" % player.hp)


func _aimed() -> void:
	_bed.tray = 2
	aim(_g.global_position + Vector2(0.0, -24.0))
	player.building_cell = player._aim_cell(_g.global_position + Vector2(0.0, -24.0))
	ok("курсор на Муре — гладим его, хоть лоток и полон", _kind() == Player.ET_GIANT, _kind())
	aim(_bed.global_position)
	player.building_cell = _bed_cell
	ok("курсор на грядке — грядка, хоть Мур и рядом", _kind() == Player.ET_SPORE_BED, _kind())
	_aim_away()
	player.building_cell = player._aim_cell(player.global_position + Vector2(0.0, -160.0))


## Тап и ПКМ по вещи (Player.use_target, как тап в режиме «копать»).
func _taps() -> void:
	_bed.tray = 2
	var bed_tap: Dictionary = player.use_target(_bed.global_position, false)
	var head_tap: Dictionary = player.use_target(_g.global_position + Vector2(0.0, -30.0), false)
	var legs_tap: Dictionary = player.use_target(_g.global_position + Vector2(0.0, 18.0), false)
	var miss: Dictionary = player.use_target(player.global_position + Vector2(0.0, -160.0), false)
	ok("тап по грядке — грядка", String(bed_tap.get("kind", "")) == Player.ET_SPORE_BED, str(bed_tap.get("kind", "")))
	ok("тап по голове Мура — Мур", String(head_tap.get("kind", "")) == Player.ET_GIANT, str(head_tap.get("kind", "")))
	ok("тап по ногам Мура — тоже Мур (он вдвое выше жителя)", String(legs_tap.get("kind", "")) == Player.ET_GIANT,
			str(legs_tap.get("kind", "")))
	ok("тап мимо обоих — ничего", miss.is_empty(), str(miss.get("kind", "")))
	_bed.tray = 0


## Дерево, у которого стоит спокойный Мур: рубка его не обижает; без дерева взмах — обижает.
func _chop_near() -> void:
	select_empty_slot()
	_g.state = GiantCat.St.WANDER
	var tree: Plant = World._add_plant("oak", _ax + 1, _fy)
	var trunk: Vector2 = tree.global_position + Vector2(-6.0, -20.0)
	var chopped0: int = player.trees_chopped
	var free_slots: Array[int] = []
	for i in player.inv.slots.size():
		if player.inv.slots[i].is_empty():
			free_slots.append(i)
	aim(trunk)
	await wait(0.1)
	ok("ствол и Мур — под одним курсором", World.plant_at(trunk) == tree and _g.hit_test(trunk, 16.0))
	press_mouse(MOUSE_BUTTON_LEFT)
	for k in 40:
		await wait(0.1)
		if player.trees_chopped > chopped0:
			break
	# Дерево упало, а кнопку ещё держат: под курсором теперь один Мур.
	await wait(0.5)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	ok("рубим дерево у лап Мура — оно срублено, Мур не обижен", player.trees_chopped == chopped0 + 1 and not _g.angry(),
			"срублено %d, сердит %s" % [player.trees_chopped - chopped0, _g.angry()])
	aim(_g.global_position)
	await wait(0.5)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	ok("взмах по самому Муру его обижает, как раньше", _g.angry())
	_g._calm(false)
	_g.state = GiantCat.St.WANDER
	_aim_away()
	# Упавшее с дерева — вон: жёлудь в лапе сменил бы подсказки следующих проверок.
	for it in get_tree().root.find_children("*", "ItemEntity", true, false):
		it.queue_free()
	await wait(0.6)
	for i in free_slots:
		player.inv.slots[i] = ItemStack.new()


# ------------------------------------------------------------------ сундук и дверь

func _chest_and_door() -> void:
	select_empty_slot()
	var chest: MachineBase = put_machine("Chest", _chest_cell, 0)
	await wait(0.2)
	ok("сундук рядом с Муром: цель E — сундук", chest != null and _kind() == Player.ET_CHEST
			and UI.hud.hint_text.begins_with(HUD.HINT_CHEST), "%s, «%s»" % [_kind(), UI.hud.hint_text])
	remove_machine(_chest_cell)
	World.set_tile(_door_cell.x, _door_cell.y, IDs.T.DOOR)
	var pet_at: float = float(_g._pet_at.get(player.get_instance_id(), -1.0))
	await wait(0.2)
	ok("дверь рядом с Муром: цель E — дверь", _kind() == Player.ET_DOOR, _kind())
	await _tap_e()
	ok("E открывает дверь, Мура не гладит", World.get_tile_v(_door_cell) == IDs.T.DOOR_OPEN
			and is_equal_approx(float(_g._pet_at.get(player.get_instance_id(), -1.0)), pet_at),
			"клетка двери %d" % World.get_tile_v(_door_cell))
	World.set_tile(_door_cell.x, _door_cell.y, IDs.T.AIR)


# ------------------------------------------------------------------ сердитый Мур

func _angry() -> void:
	_g.provoke(player)
	_bed.tray = 2
	select_empty_slot()
	await wait(0.2)
	ok("сердитый Мур, фрукта в лапе нет: E у грядки — грядка", _g.angry() and _kind() == Player.ET_SPORE_BED, _kind())
	player.inv.add(IDs.I.APPLE, 1)
	for k in player.inv.hotbar_size:
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == IDs.I.APPLE:
			player.inv.selected = k
	await wait(0.3)
	ok("сердитый Мур и яблоко в лапе: цель E — Мур, подсказка — угостить", _kind() == Player.ET_GIANT
			and UI.hud.hint_text == HUD.HINT_GIANT_FEED, "%s, «%s»" % [_kind(), UI.hud.hint_text])
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	await _tap_e()
	ok("E мирит Мура яблоком, волокно остаётся на лотке", not _g.angry()
			and player.inv.count_of(IDs.I.APPLE) == apples - 1 and _bed.tray == 2, "на лотке %d" % _bed.tray)


func _cleanup() -> void:
	clear_input()
	for c in [_bed_cell, _chest_cell]:
		if World.machines.has(c):
			remove_machine(c)
	if _door_cell != Vector2i.ZERO:
		World.set_tile(_door_cell.x, _door_cell.y, IDs.T.AIR)
	for n in get_tree().get_nodes_in_group("cat_mob"):
		n.queue_free()
	Game._giant = null
	Game._giant_seed = -1
	Game.mobs_in_scenario = false
	player.invuln = 0.0
	finish()
