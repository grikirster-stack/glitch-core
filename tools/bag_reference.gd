extends "res://tools/load_reference.gd"
## Эталон ADR-037: вещи под курсором. Настоящее окно рюкзака берёт стопки, кладёт их в сундуки и
## ящики, раскладывает, бросает и мастерит, а герой стоит рядом. В engine/target/bag.bin — файлы миров
## и нажатия: что сказало окно, что в лапе, в рюкзаке, в сундуках, на земле и в списке рецептов.
## То же самое повторяет engine/examples/verify_bag.rs.
##
##     python3 -B tools/ci_tool.py res://tools/bag_reference.gd --quit-after 2

const BAG_OUTPUT := "res://engine/target/bag.bin"
## Сид, край и мастерская ли это.
const WORLDS := [[31337, "meadow", false], [4242, "snow", false], [12345, "hell", false], [31337, "city", true]]
const PARTIES := 30
const MOVES := 50
const BOXES: Array[String] = ["Chest", "Chest", "Chest", "OrderBox", "RequestBox"]
## Из этого складываются рюкзак и сундуки: стопки разных размеров, сырьё, семечки с памятью, прокатное.
const POOL: Array[int] = [IDs.I.STONE, IDs.I.STONE, IDs.I.COAL, IDs.I.LOG, IDs.I.CLAY, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT,
	IDs.I.IRON_INGOT, IDs.I.GLASS, IDs.I.CRYSTAL, IDs.I.SEED_APPLE, IDs.I.BURNER, IDs.I.PLANKS, IDs.I.APPLE, IDs.I.RENT_SLED]
## Окну не нужны карточка «Сейчас» и навыки: их в ядре ещё нет.
const PANEL := """extends "res://scripts/ui/inventory_panel.gd"
func skills_on() -> bool:
	return false
func _goals_now() -> Array:
	return []
"""

var _ops: GDScript
var _panel: Control
var _boxes: Array = []
var _party := 0
## Что помнят семечки: ничего или одно из двух деревьев.
var _memory: Array[int] = [0]


func _run() -> void:
	_prepare()
	_game.scenario_mode = false   # иначе новой игре не дадут стартовые чертежи
	_ops = load("res://scripts/net/inv_ops.gd")
	var script := GDScript.new()
	script.source_code = PANEL
	script.reload()
	_memory.append_array([_dna(), _dna()])
	var cases: Array = []
	for world: Array in WORLDS:
		_rng.seed = world[0] + String(world[1]).hash()
		var file := _yard(world[0], world[1], world[2])
		if not _open(file):
			return
		_boxes = _world.machines.values().filter(func(m: Node) -> bool: return "slots" in m)
		_panel = script.new()
		root.add_child(_panel)
		var steps: Array = []
		for party in PARTIES:
			steps.append(_step(_deal(party == 0 and not world[2])))
			for move in MOVES:
				steps.append(_step(_move()))
		var chain := _unlock_chain()
		_panel.close()
		_sweep()
		cases.append({
			"file": file,
			"skills": Skills.pack(_hero.skills),
			"chain": chain,
			"steps": steps,
			"lived": var_to_bytes(_save.gather()),
		})
		_panel.free()
	print("Рюкзак под курсором — %d миров по %d нажатий" % [cases.size(), PARTIES * MOVES])
	_finish(BAG_OUTPUT, {"worlds": cases})


# ------------------------------------------------------------------ МИР

## Сундуки и ящики в небе вокруг героя: свои, чужие, ничьи, базы и на месте сундука лагеря.
func _yard(seed_value: int, biome: String, creative: bool) -> PackedByteArray:
	_save._clear_world_nodes()
	_world.biome = biome
	_world.generate(seed_value)
	_game.voyage.reset()
	_game.creative = creative
	_game.stats_crafted = _rng.randi_range(0, 9)
	_game.blueprints = PackedStringArray()
	# В первом мире чертежей нет: там героя встречает стартовый набор.
	if seed_value != SEEDS[0]:
		for plan: String in _game.blueprint_order():
			if _rng.randf() < 0.5:
				_game.blueprints.append(plan)
	_game.village = _game.village.map(func(_quest: Variant) -> Array: return [int(seed_value == SEEDS[1]), 0])
	var middle := Vector2i(_world.W / 2, 14)
	for i in 14:
		var c := middle + Vector2i(_rng.randi_range(-9, 9), _rng.randi_range(-5, 5))
		var kind: String = BOXES[_rng.randi_range(0, BOXES.size() - 1)] if i > 0 else "Chest"
		if not _machines.place_machine(kind, c):
			continue
		var box: Node = _world.machines[c]
		box.owner_uid = [0, 0, 0, -1, 77][_rng.randi_range(0, 4)]
		box.permanent = _rng.randf() < 0.15
		box.stash = kind == "Chest" and _rng.randf() < 0.2
		if i == 0:
			# Сундук лагеря — всегда свой, даже если его нельзя разобрать, и замочка на нём не бывает.
			_world.camp_chest_cell = c
			box.permanent = seed_value != SEEDS[0]
		if kind == "OrderBox":
			for k in _rng.randi_range(0, 4):
				box.set_order(k, POOL[_rng.randi_range(0, POOL.size() - 1)])
				box.want_n[k] = [1, 5, 40, 99][_rng.randi_range(0, 3)] if box.want_id[k] != IDs.I.NONE else 0
	_hero.global_position = _world.cell_to_world(middle)
	_hero.rent_left = {IDs.I.SLED: 100.0, IDs.I.SKIS: 50.0}
	_hero.prank_short = seed_value == SEEDS[2]
	_hero.mouse_t = 30.0 if _hero.prank_short else 0.0
	_hero.cure_item = load("res://scripts/entities/potion_mix.gd").CURES[2] if _hero.prank_short else 0
	return _save.encode(_save.gather())


func _some() -> ItemStack:
	var id: int = POOL[_rng.randi_range(0, POOL.size() - 1)]
	var most: int = root.get_node("DB").item_max_stack(id)
	var count: int = [1, 2, 9, most, _rng.randi_range(1, most)][_rng.randi_range(0, 4)]
	return ItemStack.new(id, mini(count, most), _memory[_rng.randi_range(0, 2)] if id == IDs.I.SEED_APPLE else 0)


# ------------------------------------------------------------------ НАЖАТИЯ

## Новая партия: другое место героя, другие вещи в рюкзаке и в сундуках. kit — выдать стартовый набор.
func _deal(kit: bool) -> Dictionary:
	_panel.close()
	_party += 1
	var full: float = [0.0, 0.3, 0.7, 0.95][_party % 4]
	var middle: Vector2 = _world.cell_to_world(Vector2i(_world.W / 2, 14))
	_hero.global_position = middle + Vector2(_rng.randf_range(-260.0, 260.0), _rng.randf_range(-60.0, 60.0))
	_hero.facing = [-1, 1][_rng.randi_range(0, 1)]
	_hero.inv.selected = _rng.randi_range(0, 9)
	_hero.inv.seen_items = {}
	for i in _hero.inv.slots.size():
		_hero.inv.slots[i] = _some() if not kit and _rng.randf() < full else ItemStack.new()
	var boxes: Array = []
	for box in _boxes:
		var share: float = [0.0, 0.2, 0.9, 1.0][_rng.randi_range(0, 3)]
		for i in box.slots.size():
			var stack := _some() if _rng.randf() < share else ItemStack.new()
			var marked: bool = box.stores_garden_crop(box.owner_uid) and _rng.randf() < 0.3
			stack.garden_crop = _rng.randi_range(0, stack.count) if marked else 0
			box.slots[i] = stack
		boxes.append(_slots(box.slots))
	var act := {"do": "deal", "hero": _hero.global_position, "facing": _hero.facing, "bag": _slots(_hero.inv.slots),
			"selected": _hero.inv.selected, "boxes": boxes, "kit": kit}
	if kit:
		var game: Node = load("res://scripts/main.gd").new()
		game._give_kit(_hero)
		game._grant_starter_blueprints()
		game.free()
	_panel.open(_hero)
	return act


func _move() -> Dictionary:
	var chest: Node = _panel.chest
	var second := _rng.randf() < 0.4
	var kind := "chest" if chest != null and _rng.randf() < 0.5 else "bag"
	var i := _rng.randi_range(0, 23 if kind == "chest" else 35)
	var act := {"kind": kind, "i": i, "second": second}
	match _rng.randi_range(0, 24):
		0, 1, 2:
			var box: Node = _boxes[_rng.randi_range(0, _boxes.size() - 1)] if _rng.randf() < 0.7 else null
			if box == null:
				_panel.open(_hero)
			else:
				_panel.open_chest(_hero, box)
			return {"do": "open", "cell": box.cell if box != null else Vector2i(-1, -1)}
		3:
			_panel.close()
			_panel.open(_hero)
			return {"do": "open", "cell": Vector2i(-1, -1)}
		4, 5, 6, 7:
			act["n"] = _panel.quick_move_chest(i) if kind == "chest" else _panel.quick_move_inv(i)
			act["do"] = "quick"
			return act
		8 when chest != null:
			return {"do": "empty", "n": _panel.take_all()}
		9 when chest != null:
			return {"do": "fill", "n": _panel.put_all()}
		10 when chest != null:
			_panel.toggle_stash()
			return {"do": "lock"}
		8, 9, 10:
			return {"do": "sort", "n": _panel.sort_bag()}
		11:
			return {"do": "throw", "second": second, "n": _panel.drop_held(1 if second else -1)}
		12:
			act["n"] = _panel.drop_slot("inv" if kind == "bag" else kind, i)
			act["do"] = "drop"
			return act
		13, 14, 15, 16:
			return _make()
		18:
			# Окно закрывают, а рюкзак забит: стопке из лапы остаются сундук и земля.
			for slot in _hero.inv.slots.size():
				if _hero.inv.slots[slot].is_empty():
					_hero.inv.slots[slot] = ItemStack.new(IDs.I.GLASS, 99)
			_panel.held = _some() if second else ItemStack.new(IDs.I.RENT_SLED, 1)
			act = {"do": "stuff", "hand": _slots([_panel.held])}
			_panel.close()
			_panel.open(_hero)
			return act
		17:
			# Вещь прилетела в рюкзак, пока окно открыто: рецепты по ней встают в конец списка.
			var id: int = _thing()
			_hero.inv.add(id, 2)
			return {"do": "find", "item": id}
	if kind == "chest":
		_panel._click_chest(i, second)
	else:
		_panel._click_inv(i, second)
	act["do"] = "click"
	return act


## Подсказка именно из окна: после первой находки и у бесплатных строк её нет.
func _unlock_hint(rec: Dictionary) -> Variant:
	for line in _panel._recipe_tooltip(rec):
		var text: String = line["t"]
		if text.begins_with("Откроет: "):
			return text
	return null


## Со слитком зеркало уже открыто, стекло откроет только призму. Горелка и рычаг
## открывают целые группы, а кнопка после рычага второй раз их не обещает.
func _unlock_chain() -> Array:
	if _game.creative:
		return []
	var saved: Dictionary = _hero.inv.seen_items
	_hero.inv.seen_items = {IDs.I.SAND: true, IDs.I.COPPER_INGOT: true, IDs.I.STONE: true}
	var rows: Array = []
	for item in [IDs.I.GLASS, IDs.I.BURNER, IDs.I.LEVER, IDs.I.BUTTON, IDs.I.SENSOR]:
		var rec: Dictionary = root.get_node("DB").find_recipe_for(item)
		var before: Variant = _unlock_hint(rec)
		_hero.inv.seen_items[item] = true
		rows.append([item, before, _unlock_hint(rec)])
	_hero.inv.seen_items = saved
	return rows


## Сделать вещь — чаще ту, на которую всё есть.
func _make() -> Dictionary:
	var rows: Array = _panel._recipes("hand")
	if rows.is_empty():
		return {"do": "wait"}
	_panel._count_inventory()
	var ready: Array = rows.filter(func(rec: Dictionary) -> bool: return _panel._recipe_code(rec) == "ok")
	var pick := rows if ready.is_empty() or _rng.randf() < 0.3 else ready
	var rec: Dictionary = pick[_rng.randi_range(0, pick.size() - 1)]
	var act := {"do": "craft", "made": _row(rec), "lack": [_panel._recipe_status(rec)["reason"], _panel._lack_how(rec)]}
	act["before"] = _unlock_hint(rec)
	_panel._craft(rec)
	act["after"] = _unlock_hint(rec)
	return act


# ------------------------------------------------------------------ ЧТО ВЫШЛО

## Убрать с земли всё, что упало, и сказать, что это было.
func _sweep() -> Array:
	var drops: Array = []
	for e: Node2D in _save._item_nodes():
		var speed: Vector2 = e.vel if e.dropped_by != 0 else Vector2.ZERO   # остальные подпрыгивают как придётся
		drops.append([e.item_id, e.count, e.dna, e.global_position, speed, e.pickup_delay, e.despawn])
		e.free()
	return drops


func _step(act: Dictionary) -> Dictionary:
	var drops := _sweep()
	var sections: Array = []
	_panel.cat = 0
	_panel._cats_sync()
	for number: int in _panel._cats:
		sections.append([number, _panel._cat_n[number]])
	_panel.cat = 0 if _panel._cats.is_empty() else _panel._cats[_rng.randi_range(0, _panel._cats.size() - 1)]
	_panel._count_inventory()
	var asked: int = POOL[_rng.randi_range(0, POOL.size() - 1)]
	var out := {
		"act": act,
		"homes": PackedInt32Array(_ops.sort_homes(_hero).map(func(box: Node) -> int: return box.cell.y * _world.W + box.cell.x)),
		"asked": asked,
		"goal": _panel._ingredient_goal(asked),
		"said": _panel.last_feedback if act["do"] not in ["deal", "open", "stuff"] else "",
		"sounds": _ears.take(),
		"hand": _slots([_panel.held]),
		"bag": _slots(_hero.inv.slots),
		"open": _hero.inv.open,
		"box": _slots(_panel.chest.slots) if _panel.chest != null else PackedInt64Array(),
		"boxes": str(_boxes.map(func(box: Node) -> Array: return [box.stash, _slots(box.slots)])).hash(),
		"peeks": _peeks(act["do"]),
		"drops": drops,
		"sections": sections,
		"section": _panel.cat,
		"rows": PackedInt32Array(_panel.listed().map(_row)),
	}
	if act["do"] == "deal":
		out["hints"] = _panel._recipes("hand").map(_unlock_hint)
	_panel.last_feedback = ""
	return out


## После раздачи, сортировки и смены окна проверяем все склады. Между ними — тот,
## где герой сейчас перекладывает вещи. Сначала индекс клетки, затем пары из Chest.peek_for.
func _peeks(action: String) -> Array:
	var boxes := _boxes if action in ["deal", "sort", "open", "stuff"] else [_panel.chest]
	var out: Array = []
	for box in boxes:
		if box == null:
			continue
		var row := PackedInt64Array([box.cell.y * _world.W + box.cell.x])
		for pair in box.peek_for(_hero):
			row.append(pair[0])
			row.append(pair[1])
		out.append(row)
	return out


## Строка списка номером: у рецепта — его место в DB.recipes, у вещи мастерской — номер вещи.
func _row(rec: Dictionary) -> int:
	return rec["out"] if rec.has("free") else root.get_node("DB").recipes.find(rec)


func _slots(stacks: Array) -> PackedInt64Array:
	var out := PackedInt64Array()
	for s: ItemStack in stacks:
		out.append_array([s.id, s.count, s.dna, s.garden_crop])
	return out
