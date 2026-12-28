extends ScenarioBase
## Юное дерево (#955, docs/adr/0019-cat-dna.md, § 4.2): между ростком и взрослым деревом.
##  * стадия «юное дерево» — у деревьев (дают брёвна), не у куста, колосков и гнезда;
##  * котик сажает семечко яблони: до YOUNG_FROM роста — росток (рамка узкая и низкая), дальше —
##    юное дерево ступенями размера, рамка — рамка взрослого в том же размере; выросло — взрослое;
##  * юное дерево рубится ЛКМ по его кроне: одно бревно и семечко назад, плодов и второго
##    семечка нет; росток — только семечко назад; взрослое — все брёвна, как раньше;
##  * лесоруб юное дерево не рубит — только взрослое;
##  * ждать взрослого выгоднее: бревно юного дерева выходит дольше, чем бревно взрослого, — у
##    каждого дерева, и у пальмы с её двумя брёвнами;
##  * юное дерево видно и после сохранения: рост — из времени посадки.

const GLADE: int = 64

var _origin: Vector2i = Vector2i.ZERO
var _cols: Array[int] = []


func run() -> void:
	clear_input()
	await wait(0.2)
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	# Рост — от времени посадки, а время посадки меньше нуля значит «выросло само»: часы игры —
	# вперёд, чтобы ростку было когда «посадиться» раньше.
	var clock0: float = Game.game_time
	Game.game_time = maxf(Game.game_time, 5000.0)
	_origin = _build_glade()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.changed.emit()
	ok("на полянке хватает места под посадки", _cols.size() >= 4, "столбцов %d" % _cols.size())
	_kinds()
	_economy()
	await _stages()
	await _chop_young()
	await _chop_sapling()
	await _lumber_skips()
	Game.game_time = clock0
	clear_input()
	finish()


# ------------------------------------------------------------------ КАКИЕ РАСТЕНИЯ

func _kinds() -> void:
	var trees: Array = []
	var others: Array = []
	for k in Plant.KINDS.keys():
		if Plant.has_young(String(k)):
			trees.append(k)
		else:
			others.append(k)
	trees.sort()
	others.sort()
	ok("юное дерево — у деревьев, у куста, колосков, гнезда, коровки и боровиков его нет",
			trees == ["apple", "mushroom", "palm", "rubber", "sakura", "spruce"]
			and others == ["boletus", "bush", "cow", "nest", "wheat"],
			"деревья %s, прочие %s" % [str(trees), str(others)])


## Бревно юного дерева выходит за YOUNG_FROM роста, бревно взрослого — за grow / logs: у каждого
## дерева взрослое выгоднее.
func _economy() -> void:
	var worse: Array = []
	for k in Plant.KINDS.keys():
		if not Plant.has_young(String(k)):
			continue
		var info: Dictionary = Plant.info(String(k))
		var grow: float = float(info["grow"])
		var young_per_log: float = Plant.YOUNG_FROM * grow / float(Plant.YOUNG_LOGS)
		var adult_per_log: float = grow / float(info["logs"])
		if young_per_log <= adult_per_log:
			worse.append("%s: юное %.0f с, взрослое %.0f с" % [k, young_per_log, adult_per_log])
	ok("ждать взрослого выгоднее: бревно юного дерева выходит дольше, чем бревно взрослого", worse.is_empty(), str(worse))


# ------------------------------------------------------------------ СТАДИИ

func _stages() -> void:
	var tree: Plant = await _plant(IDs.I.SEED_APPLE)
	ok("котик посадил семечко яблони — росток", tree != null and not tree.grown() and tree.young_scale() == 0.0)
	if tree == null:
		return
	var grow: float = float(Plant.info("apple")["grow"])
	var adult: Rect2 = Plant.HIT.get(tree.variant(), Plant.HIT["apple"])
	var seen: Array = []
	var rects: Array = []
	for g in [0.3, 0.59, 0.6, 0.79, 0.8, 0.99, 1.0]:
		tree.born = Game.game_time - grow * float(g)
		seen.append([g, tree.young_scale(), tree.grown()])
		rects.append(tree.hit_rect())
	var scales_ok: bool = float(seen[0][1]) == 0.0 and float(seen[1][1]) == 0.0 and is_equal_approx(float(seen[2][1]), 0.5) \
			and is_equal_approx(float(seen[3][1]), 0.5) and is_equal_approx(float(seen[4][1]), 0.75) \
			and is_equal_approx(float(seen[5][1]), 0.75) and float(seen[6][1]) == 0.0 and bool(seen[6][2]) and not bool(seen[5][2])
	ok("до %.0f %% роста — росток, дальше юное дерево ступенями (половина, три четверти), выросло — взрослое" % (Plant.YOUNG_FROM * 100.0),
			scales_ok, str(seen))
	var sapling: Rect2 = rects[0]
	var half: Rect2 = rects[2]
	var three: Rect2 = rects[4]
	var full: Rect2 = rects[6]
	var base: Vector2 = tree.global_position
	ok("рамка ростка узкая и низкая, юного дерева — рамка взрослого в его размере, взрослого — прежняя",
			sapling.size.x <= 14.0 and sapling.size.y <= 32.0
			and half.size.is_equal_approx(adult.size * 0.5) and half.position.is_equal_approx(base + adult.position * 0.5)
			and three.size.is_equal_approx(adult.size * 0.75) and full.size.is_equal_approx(adult.size)
			and full.position.is_equal_approx(base + adult.position),
			"росток %s, половина %s, три четверти %s, взрослое %s" % [str(sapling.size), str(half.size), str(three.size), str(full.size)])
	# Рост — из времени посадки: в записи растения и после загрузки стадия та же.
	tree.born = Game.game_time - grow * 0.7
	var spec: Array = World.plant_specs()[tree.index]
	ok("стадия идёт из времени посадки — в записи растения оно есть", absf(float(spec[3]) - tree.born) < 0.01
			and is_equal_approx(tree.young_scale(), 0.5), str(spec))
	tree.alive = false


# ------------------------------------------------------------------ РУБКА

## Юное дерево рубят ЛКМ по кроне: одно бревно и семечко назад.
func _chop_young() -> void:
	var tree: Plant = await _plant(IDs.I.SEED_APPLE)
	if tree == null:
		ok("второе семечко посажено", false)
		return
	var grow: float = float(Plant.info("apple")["grow"])
	tree.born = Game.game_time - grow * 0.7
	var crown: Vector2 = tree.hit_rect().get_center() + Vector2(0.0, -tree.hit_rect().size.y * 0.25)
	player.inv.selected = 9
	player.global_position = tree.global_position + Vector2(-26.0, -11.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var bag0: Dictionary = _bag()
	aim(crown)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	var cut: bool = await wait_until(func() -> bool: return not tree.alive, float(Plant.info("apple")["chop"]) + 3.0)
	# Что упало — сразу, как дерево срублено (лежащую вещь может подобрать и не герой).
	var logs: int = _got(IDs.I.LOG, tree, bag0)
	var seeds: int = _got(IDs.I.SEED_APPLE, tree, bag0)
	var apples: int = _got(IDs.I.APPLE, tree, bag0)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("юное дерево рубится ЛКМ по кроне: одно бревно и семечко назад, яблок нет", cut
			and logs == Plant.YOUNG_LOGS and seeds == 1 and apples == 0,
			"срублено %s, брёвен %d, семечек %d, яблок %d" % [str(cut), logs, seeds, apples])
	_clear_drops(tree)


## Росток — как раньше: только семечко назад.
func _chop_sapling() -> void:
	var tree: Plant = await _plant(IDs.I.SEED_APPLE)
	if tree == null:
		ok("третье семечко посажено", false)
		return
	var grow: float = float(Plant.info("apple")["grow"])
	tree.born = Game.game_time - grow * 0.3
	var bag0: Dictionary = _bag()
	# Что упало, считаем сразу, в том же кадре: лежащую вещь в мире может подобрать и не герой.
	var said: String = Tr.shown(Game.chop_plant(player, tree.index))
	var logs: int = _got(IDs.I.LOG, tree, bag0)
	var seeds: int = _got(IDs.I.SEED_APPLE, tree, bag0)
	ok("росток рубят — только семечко назад, брёвен нет", not tree.alive and logs == 0 and seeds == 1,
			"срублен %s, брёвен %d, семечек %d (на земле %d, в рюкзаке %d → %d), строка «%s»" % [str(not tree.alive), logs, seeds,
			_drops(IDs.I.SEED_APPLE, tree), int(bag0[IDs.I.SEED_APPLE]), player.inv.count_of(IDs.I.SEED_APPLE), said])
	_clear_drops(tree)


## Лесоруб рубит только взрослое: юное дерево ему не дерево.
func _lumber_skips() -> void:
	var tree: Plant = await _plant(IDs.I.SEED_APPLE)
	if tree == null:
		ok("четвёртое семечко посажено", false)
		return
	var grow: float = float(Plant.info("apple")["grow"])
	tree.born = Game.game_time - grow * 0.9
	var young_out: Array = Game.plant_fell(tree.index)
	tree.born = -1.0
	var adult_out: Array = Game.plant_fell(tree.index)
	ok("лесоруб юное дерево не рубит, взрослое — рубит, как раньше", young_out.is_empty() and not adult_out.is_empty()
			and int(adult_out[0][1]) == int(Plant.info("apple")["logs"]), "юное %s, взрослое %s" % [str(young_out), str(adult_out)])
	tree.alive = false


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _build_glade() -> Vector2i:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 4, World.W - GLADE - 4)
	var top: int = World.H
	for x in range(x0, x0 + GLADE):
		top = mini(top, World.surface[x])
	var fy: int = maxi(top - 16, 10)
	clear_box(Vector2i(x0 - 1, fy - 9), GLADE + 2, 9)
	for x in range(x0, x0 + GLADE):
		World.set_tile(x, fy, IDs.T.GRASS)
	# Растения прежних сценариев в полосе полянки (tree_dna и seed_memory сажают на том же месте)
	# снимаются: иначе места под посадки не хватало — на сиде 2 оставалось два столбца из четырёх.
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive:
			var px: int = World.world_to_cell((p as Plant).global_position).x
			if px >= x0 - 5 and px < x0 + GLADE + 5:
				(p as Plant).alive = false
	var busy: Array[int] = []
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).alive:
			busy.append(World.world_to_cell((p as Plant).global_position).x)
	var last: int = -100
	for col in range(4, GLADE - 3):
		var free: bool = col - last >= 9
		for bx in busy:
			if absi(bx - (x0 + col)) < 5:
				free = false
		if free:
			_cols.append(col)
			last = col
	return Vector2i(x0, fy)


## Посадить семечко seed в следующем свободном столбце полянки: семечко в лапе, ПКМ по клетке над
## травой. Итог — новый росток (null — не посадилось).
func _plant(seed: int) -> Plant:
	if _cols.is_empty():
		return null
	var col: int = _cols.pop_front()
	player.global_position = Vector2(float((_origin.x + col - 2) * World.TILE) + 8.0, float(_origin.y * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.25)
	player.inv.slots[0] = ItemStack.new(seed, 1)
	player.inv.changed.emit()
	player.inv.selected = 0
	var n0: int = World.plants.size()
	aim(World.cell_to_world(Vector2i(_origin.x + col, _origin.y - 1)))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	return World.plants[n0] if World.plants.size() == n0 + 1 else null


## Сколько чего в рюкзаке героя: бревно, семечко яблони, яблоко.
func _bag() -> Dictionary:
	return {IDs.I.LOG: player.inv.count_of(IDs.I.LOG), IDs.I.SEED_APPLE: player.inv.count_of(IDs.I.SEED_APPLE),
			IDs.I.APPLE: player.inv.count_of(IDs.I.APPLE)}


## Сколько предмета id дало растение p: лежит у ствола и уже притянулось в рюкзак (bag0 — рюкзак
## до рубки).
func _got(id: int, p: Plant, bag0: Dictionary) -> int:
	return _drops(id, p) + player.inv.count_of(id) - int(bag0.get(id, 0))


## Сколько предмета id лежит в мире у ствола растения p (и летит к герою).
func _drops(id: int, p: Plant) -> int:
	var n: int = 0
	for c in scene.get_children():
		if c is ItemEntity and not c.is_queued_for_deletion() and (c as ItemEntity).item_id == id \
				and absf((c as Node2D).global_position.x - p.global_position.x) < 64.0:
			n += (c as ItemEntity).count
	return n


func _clear_drops(p: Plant) -> void:
	for c in scene.get_children():
		if c is ItemEntity and absf((c as Node2D).global_position.x - p.global_position.x) < 64.0:
			c.queue_free()
