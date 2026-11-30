extends ScenarioBase
## Рубка дерева (отзыв ребёнка, ноябрь 2026: «странно работает разрушение деревьев»).
## Раньше: срубил нижний стебель — остальное дерево исчезало без брёвен, а выкопанная
## под деревом земля оставляла его висеть в воздухе. Теперь упавшие стебли роняют
## брёвна, и дерево без опоры падает и при копке земли под ним. Только шов ввода.


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var tree: Dictionary = _find_tree()
	ok("в мире есть дерево у поверхности", not tree.is_empty(), str(tree))
	if tree.is_empty():
		finish()
		return
	var root: Vector2i = tree["root"]
	var trunk: int = int(tree["trunk"])
	# Встать рядом с корнем: клетка сбоку на уровне корня, пол под ней.
	var stand: Vector2i = _stand_by(root)
	stand_at_cell(stand)
	player.vel = Vector2.ZERO
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			break
	var logs0: int = _logs_total()
	aim(World.cell_to_world(root))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	var cut: bool = await wait_until(func() -> bool: return World.get_tile_v(root) != IDs.T.TREE, 6.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.6)
	var left: int = _tree_cells_above(root)
	print("  [замер] дерево: стеблей %d, корень %s, после — стеблей над корнем %d, брёвен %d → %d" % [
			trunk, str(root), left, logs0, _logs_total()])
	ok("корень срублен ЛКМ", cut)
	ok("дерево без опоры упало целиком", left == 0, "осталось %d" % left)
	ok("упавшие стебли дали брёвна (не меньше стеблей)", _logs_total() - logs0 >= trunk,
			"стеблей %d, брёвен +%d" % [trunk, _logs_total() - logs0])
	# Земля под другим деревом: дерево не висит в воздухе.
	var t2: Dictionary = _find_tree(root.x + 4)
	if not t2.is_empty():
		var r2: Vector2i = t2["root"]
		var ground: Vector2i = r2 + Vector2i(0, 1)
		stand_at_cell(_stand_by(r2))
		aim(World.cell_to_world(ground))
		await wait(0.1)
		press_mouse(MOUSE_BUTTON_LEFT)
		await wait_until(func() -> bool: return not World.is_solid_cell(ground), 6.0)
		release_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.4)
		if not World.is_solid_cell(ground):
			ok("выкопал землю под деревом — оно не висит в воздухе",
					World.get_tile_v(r2) != IDs.T.TREE, "корень %s: %d" % [str(r2), World.get_tile_v(r2)])
	clear_input()
	finish()


## Дерево: нижний стебель на твёрдом, ствол вверх. from_x — искать правее.
func _find_tree(from_x: int = -1) -> Dictionary:
	var sp: Vector2i = World.world_to_cell(World.spawn_point)
	var x0: int = maxi(from_x, sp.x - 120) if from_x >= 0 else sp.x - 120
	for x in range(x0, sp.x + 120):
		for y in range(maxi(1, sp.y - 30), mini(World.H - 1, sp.y + 30)):
			var c: Vector2i = Vector2i(x, y)
			if World.get_tile_v(c) != IDs.T.TREE:
				continue
			# Свечник небесного островка держит лиану — фундамент Мурграда, не рубится.
			if World.is_protected(c):
				continue
			if not World.is_solid_cell(c + Vector2i(0, 1)):
				continue
			var n: int = _tree_cells_above(c)
			if n >= 3:
				return {"root": c, "trunk": n}
	return {}


## Стеблей подряд от c вверх (включая c).
func _tree_cells_above(c: Vector2i) -> int:
	var n: int = 0
	var k: Vector2i = c
	while World.get_tile_v(k) == IDs.T.TREE:
		n += 1
		k += Vector2i(0, -1)
	return n


func _stand_by(c: Vector2i) -> Vector2i:
	for dx in [2, -2, 3, -3, 1, -1]:
		var s: Vector2i = c + Vector2i(int(dx), 0)
		if World.is_solid_cell(s) or World.is_solid_cell(s + Vector2i(0, -1)):
			continue
		if World.is_solid_cell(s + Vector2i(0, 1)):
			return s
	return c + Vector2i(2, 0)


## Брёвна в рюкзаке и на земле (магнит может не дотянуться до верхних).
func _logs_total() -> int:
	var n: int = player.inv.count_of(IDs.I.LOG)
	for c in scene.get_children():
		if c is ItemEntity and int(c.get("item_id")) == IDs.I.LOG:
			n += int(c.get("count"))
	return n
