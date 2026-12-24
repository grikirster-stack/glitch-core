extends ScenarioBase
## Карточка котолёта, когда ядра у него нет (#1501). Запись прогона ребёнка: «Поставь ядро у
## котолёта» — а ядра нет ни в рюкзаке, ни в мире; простой 396 с. Карточка — по тому, где ядро:
##  * в сундуке (с начала игры — в сундуке лагеря) — «Возьми ядро из сундука», стрелка к нему;
##  * в чужом сундуке или в ящике заказа — туда не зовёт (Chest.calls_to);
##  * в рюкзаке — «Поставь ядро у котолёта», стрелка к котолёту;
##  * стоит далеко — «Перенеси ядро к котолёту», стрелка к ядру;
##  * нигде — «Сделай Радужное ядро»: ключ «Сделай…» — тап по карточке открывает рецепт;
##  * ядро у котолёта — дальше дуги.

const CORE := IDs.I.RAINBOW_CORE


func run() -> void:
	await get_tree().process_frame
	var v: Voyage = Game.voyage
	v._land_rocket()
	v.loaded_for = v.target_biome()
	await wait(0.4)
	var ready: bool = v.is_loaded() and v.rocket != null and v.fuel < 1.0
	ok("котолёт загружен у лагеря, бак пуст", ready, "котолёт %s, рейс «%s»" % [str(v.rocket_cell), v.target_biome()])
	if not ready:
		finish()
		return
	var door: Vector2 = v.rocket.door_pos()
	var chest_cell: Vector2i = World.camp_chest_cell
	var chest: Chest = World.machines.get(chest_cell) as Chest
	ok("ядро с начала игры — в сундуке лагеря", chest != null and _in_chest(chest) > 0 and player.inv.count_of(CORE) == 0)

	var card: Dictionary = v.card()
	ok("ядро в сундуке — «Возьми ядро из сундука», стрелка к сундуку",
			String(card.get("text", "")) == "Возьми ядро из сундука" and _at(card).distance_to(World.cell_to_world(chest_cell)) < 1.0,
			str(card))

	var owner0: int = chest.owner_uid
	chest.owner_uid = WormPets.uid_of(player) + 777
	card = v.card()
	ok("сундук чужой — карточка в него не зовёт", String(card.get("text", "")) == "Сделай Радужное ядро", str(card))
	chest.owner_uid = owner0

	_take_from(chest)
	player.inv.add(CORE, 1)
	card = v.card()
	ok("ядро в рюкзаке — «Поставь ядро у котолёта», стрелка к котолёту",
			String(card.get("text", "")) == "Поставь ядро у котолёта" and _at(card).distance_to(door) < 1.0, str(card))

	# Поставил далеко — у базы, а не у котолёта.
	var far: Vector2i = _spot(v.rocket_cell.x + (Voyage.CORE_NEAR + 14) * (1 if v.rocket_cell.x < World.W / 2 else -1))
	var placed: bool = MachineBase.place_machine("RainbowCore", far)
	player.inv.remove_id(CORE, 1)
	await wait(0.4)
	card = v.card()
	ok("ядро стоит далеко — «Перенеси ядро к котолёту», стрелка к ядру",
			placed and Game.core_cell == far and not v.core_near and String(card.get("text", "")) == "Перенеси ядро к котолёту"
			and _at(card).distance_to(World.cell_to_world(far)) < 1.0, "%s, ядро %s" % [str(card), str(Game.core_cell)])

	var core: MachineBase = World.machines.get(far) as MachineBase
	if core != null:
		core.dismantle()
		core.queue_free()
	await wait(0.4)
	card = v.card()
	ok("ядра нигде нет — «Сделай Радужное ядро», тап по карточке — рецепт",
			not Game.core_placed() and String(card.get("text", "")).begins_with("Сделай") and int(card.get("icon", 0)) == CORE,
			str(card))

	var near: Vector2i = _spot(v.rocket_cell.x + 4)
	MachineBase.place_machine("RainbowCore", near)
	await wait(0.4)
	card = v.card()
	# Горелки у котика нет — первый шаг к дуге о ней (ArcGoal, сценарий arc_steps).
	ok("ядро у котолёта — дальше дуги", v.core_near and String(card.get("detail", "")).begins_with("Красная дуга: "), str(card))
	# Следующим сценариям — мир без котолёта и ядра.
	var left: MachineBase = World.machines.get(near) as MachineBase
	if left != null:
		left.dismantle()
		left.queue_free()
	v.reset()
	finish()


func _at(card: Dictionary) -> Vector2:
	var at = card.get("at", Vector2.INF)
	return at if at is Vector2 else Vector2.INF


func _in_chest(chest: Chest) -> int:
	var n: int = 0
	for s in chest.slots:
		if s != null and s.id == CORE:
			n += s.count
	return n


func _take_from(chest: Chest) -> void:
	for s in chest.slots:
		if s != null and s.id == CORE:
			s.count = 0
			s.id = IDs.I.NONE


## Клетка над поверхностью в столбце x, свободная под постройку.
func _spot(x: int) -> Vector2i:
	var c: Vector2i = Vector2i(x, World.surface[x] - 1)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	World.set_tile(c.x, c.y - 1, IDs.T.AIR)
	return c
