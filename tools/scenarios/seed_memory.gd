extends ScenarioBase
## Семечко помнит дерево (ADR-019 § 4.6, задача #955): скрещивание деревьев.
##  * помесь (Dna.cross): листва — от одного родителя, цветы — от другого, каждый ген — от
##    одного из них; одно семечко в одной клетке — то же дерево; одной ДНК нет — вся от другой;
##  * помнить может только семечко дерева, которое берёт ДНК: колоски, камень и мусор — нет;
##  * срубил дерево с ДНК — семечко помнит его ДНК; дерево без ДНК — семечко обычное;
##  * на земле семечко с памятью лежит само: с обычным не сливается; подобрал — своя стопка;
##  * память не теряется, когда стопку перекладывают в сундук и обратно, бросают, кладут в трюм,
##    записывают в файл (рюкзак, сундук, земля, трюм, груз в другой мир); на крафт и задания
##    первым уходит обычное семечко;
##  * посадил семечко с памятью — росток помесь дерева и посадившего; без нашивки — как дерево;
##    обычное семечко — как раньше, по посадившему;
##  * подсказка ячейки говорит, что семечко помнит и что вырастет.

const HEART: int = 0     ## схема ателье «сердечко»: красный и белый
const FISH: int = 3      ## «рыбка»: голубой и чёрный
const GLADE: int = 96

var _origin: Vector2i = Vector2i.ZERO
var _cols: Array[int] = []
var _seed: int = IDs.I.SEED_APPLE
## Что посадил сценарий: в конце снимается — полянку следующих сценариев не занимать.
var _planted: Array = []


func run() -> void:
	clear_input()
	await wait(0.2)
	Game.time_of_day = 0.3
	player.invuln = 1.0e9
	var worn: PackedByteArray = player.chest.duplicate()
	var uid0: int = player.net_uid
	_origin = _build_glade()
	_empty_bag()
	UI.hud.clear_notes()
	var d_heart: int = Dna.from_patch(Atelier.guide_cells(HEART))
	var d_fish: int = Dna.from_patch(Atelier.guide_cells(FISH))
	_crossing(d_heart, d_fish)
	_what_remembers(d_heart)
	var tree_dna: int = await _from_tree(d_heart)
	if tree_dna != Dna.NONE:
		await _ground_and_bag(tree_dna)
		_moves(tree_dna)
		_saving(tree_dna)
		_death_bag(tree_dna)
		_hold(tree_dna)
		await _planting(tree_dna, d_fish)
	player.net_uid = uid0
	player.set_chest(worn)
	_empty_bag()
	for p in _planted:
		if is_instance_valid(p):
			(p as Plant).alive = false
	for e in _ground(_seed):
		e.queue_free()
	clear_input()
	finish()


# ------------------------------------------------------------------ ПОМЕСЬ

func _crossing(a: int, b: int) -> void:
	var child: int = Dna.cross(a, b, 7)
	var leaf_a: bool = Dna.color_index(child, 0) == Dna.color_index(a, 0) and Dna.color_index(child, 1) == Dna.color_index(b, 1)
	var leaf_b: bool = Dna.color_index(child, 0) == Dna.color_index(b, 0) and Dna.color_index(child, 1) == Dna.color_index(a, 1)
	ok("помесь: листва от одного родителя, цветы — от другого", Dna.clean(child) == child and child != Dna.NONE
			and (leaf_a or leaf_b), "листва %d, цветы %d" % [Dna.color_index(child, 0), Dna.color_index(child, 1)])
	var mixed: bool = true
	var kids: Dictionary = {}
	for salt in 32:
		var c: int = Dna.cross(a, b, salt)
		kids[c] = true
		for g in Dna.GENES:
			var shift: int = int(g[0])
			var mask: int = int(g[1])
			var gene: int = (c >> shift) & mask
			if gene != ((a >> shift) & mask) and gene != ((b >> shift) & mask):
				mixed = false
	ok("каждый ген помеси — от одного из родителей; помеси разные, одна клетка — одна помесь", mixed and kids.size() >= 4
			and Dna.cross(a, b, 7) == child, "разных помесей %d" % kids.size())
	ok("одной ДНК нет или она не ДНК — вся от другой; родители одинаковые — ребёнок тот же",
			Dna.cross(a, Dna.NONE, 3) == a and Dna.cross(Dna.NONE, b, 3) == b and Dna.cross(a, a, 3) == a
			and Dna.cross(-5, b, 3) == b and Dna.cross(1 << 45, a, 3) == a)


func _what_remembers(d: int) -> void:
	ok("помнит только семечко дерева с ДНК: колоски, камень и мусор — нет",
			Plant.seed_memory(IDs.I.SEED_APPLE, d) == d and Plant.seed_memory(IDs.I.SEED_BUSH, d) == d
			and Plant.seed_memory(IDs.I.WHEAT, d) == Dna.NONE and Plant.seed_memory(IDs.I.STONE, d) == Dna.NONE
			and Plant.seed_memory(IDs.I.SEED_APPLE, 12345) == Dna.NONE)
	var s: ItemStack = ItemStack.new(IDs.I.SEED_APPLE, 1, d)
	s.take(1)
	ok("опустевшая стопка память забывает", s.is_empty() and s.dna == Dna.NONE)


# ------------------------------------------------------------------ С ДЕРЕВА

## Сажает яблоню с нашивкой-сердечком и яблоню без нашивки, растит и рубит обе (герой
## далеко — семечки не прилетают в лапы). Итог — ДНК первой яблони (NONE — не вышло).
func _from_tree(d_heart: int) -> int:
	player.set_chest(Atelier.guide_cells(HEART))
	var apple: Plant = await _plant(ItemStack.new(_seed, 1))
	player.set_chest(Atelier.blank())
	var plain_tree: Plant = await _plant(ItemStack.new(_seed, 1))
	if apple == null or apple.dna == Dna.NONE or plain_tree == null:
		ok("две яблони посажены: с ДНК и без", false)
		return Dna.NONE
	var tree_dna: int = apple.dna
	ok("яблоня посажена по нашивке-сердечку, вторая — без ДНК", Dna.color_index(tree_dna, 0) == Dna.color_index(d_heart, 0)
			and plain_tree.dna == Dna.NONE)
	_away()
	for tree in [apple, plain_tree]:
		(tree as Plant).born = Game.game_time - float(Plant.info("apple")["grow"]) - 1.0
		Game.chop_plant(player, (tree as Plant).index)
	await wait(0.8)
	var with_memory: Array = []
	var plain: Array = []
	for e in _ground(_seed):
		if (e as ItemEntity).dna == tree_dna:
			with_memory.append(e)
		elif (e as ItemEntity).dna == Dna.NONE:
			plain.append(e)
	ok("срубил яблоню с ДНК — семечко помнит её ДНК", with_memory.size() == 1)
	ok("срубил дерево без ДНК — семечко обычное", plain.size() == 1)
	return tree_dna


## Отойти от полянки: лежащие семечки не должны прилететь в лапы.
func _away() -> void:
	player.global_position = Vector2(float((_origin.x - 40) * World.TILE), float((_origin.y - 2) * World.TILE))
	player.vel = Vector2.ZERO


# ------------------------------------------------------------------ ЗЕМЛЯ И РЮКЗАК

func _ground_and_bag(tree_dna: int) -> void:
	var seeds: Array = _ground(_seed)
	var memory_e: ItemEntity = null
	var plain_e: ItemEntity = null
	for e in seeds:
		if (e as ItemEntity).dna == tree_dna:
			memory_e = e
		elif (e as ItemEntity).dna == Dna.NONE:
			plain_e = e
	if memory_e == null or plain_e == null:
		ok("на земле семечко с памятью и обычное", false, "семечек %d" % seeds.size())
		return
	# Обычное семечко бросили прямо на семечко с памятью — они не сливаются.
	var n_mem: int = memory_e.count
	var n_plain: int = plain_e.count
	var extra: ItemEntity = ItemEntity.drop(_seed, 2, memory_e.global_position + Vector2(0.0, -6.0))
	await wait(0.8)
	ok("на земле семечко с памятью лежит само: обычное к нему не прилипает", is_instance_valid(memory_e)
			and memory_e.count == n_mem and memory_e.dna == tree_dna and is_instance_valid(extra) and extra.dna == Dna.NONE)
	var plain_total: int = n_plain + 2
	# Подобрал всё — две стопки: с памятью и обычная.
	for e in [memory_e, plain_e, extra]:
		if is_instance_valid(e):
			player.global_position = (e as ItemEntity).global_position + Vector2(0.0, -2.0)
			player.vel = Vector2.ZERO
			await wait(0.7)
	var mem_slot: int = _slot_with(tree_dna)
	var plain_slot: int = _slot_with(Dna.NONE)
	ok("подобрал — своя стопка: семечки с памятью отдельно от обычных", mem_slot >= 0 and plain_slot >= 0
			and player.inv.slots[mem_slot].count == n_mem and player.inv.slots[plain_slot].count == plain_total
			and player.inv.count_of(_seed) == n_mem + plain_total,
			"с памятью %d в %d, обычных %d в %d" % [n_mem, mem_slot, plain_total, plain_slot])
	player.inv.add(_seed, 3, tree_dna)
	player.inv.add(_seed, 1)
	ok("такое же семечко ложится к своей стопке, обычное — к обычной", player.inv.slots[mem_slot].count == n_mem + 3
			and player.inv.slots[plain_slot].count == plain_total + 1)


func _moves(tree_dna: int) -> void:
	var mem_slot: int = _slot_with(tree_dna)
	if mem_slot < 0:
		ok("стопка с памятью в рюкзаке", false)
		return
	var n: int = player.inv.slots[mem_slot].count
	var box: Chest = put_machine("Chest", World.world_to_cell(player.global_position) + Vector2i(2, 0), 0) as Chest
	if box == null:
		return
	box.slots[0] = ItemStack.new(_seed, 3)
	InvOps.xfer(player.inv.slots, mem_slot, box.slots, 0, n, true)
	ok("на обычную стопку в сундуке память не ложится: стопки меняются местами", box.slots[0].dna == tree_dna
			and box.slots[0].count == n and player.inv.slots[mem_slot].dna == Dna.NONE and player.inv.slots[mem_slot].count == 3)
	InvOps.quick_from_chest(player.inv, box, 0)
	var back: int = _slot_with(tree_dna)
	ok("из сундука в рюкзак — память с ней", back >= 0 and player.inv.slots[back].count == n and box.slots[0].is_empty())
	InvOps.quick_from_inv(player.inv, box, back)
	var in_box: bool = false
	for s in box.slots:
		if s.id == _seed and s.dna == tree_dna and s.count == n:
			in_box = true
	InvOps.take_all(player.inv, box)
	ok("в сундук и «Забрать всё» — память на месте", in_box and _slot_with(tree_dna) >= 0
			and player.inv.slots[_slot_with(tree_dna)].count == n)
	remove_machine(box.cell)
	# На крафт и задания первым уходит обычное семечко.
	var plain_before: int = player.inv.count_of(_seed) - n
	player.inv.remove_id(_seed, 1)
	ok("тратится сначала обычное семечко", player.inv.slots[_slot_with(tree_dna)].count == n
			and player.inv.count_of(_seed) - n == plain_before - 1)
	# Бросил — летит с памятью.
	var at: int = _slot_with(tree_dna)
	InvOps.drop(player, player.inv.slots, at, 1)
	var thrown: ItemEntity = null
	for e in _ground(_seed):
		if (e as ItemEntity).dna == tree_dna:
			thrown = e
	ok("бросил — семечко летит с памятью, остальная стопка помнит тоже", thrown != null
			and player.inv.slots[at].count == n - 1 and player.inv.slots[at].dna == tree_dna)
	if thrown != null:
		thrown.queue_free()


func _saving(tree_dna: int) -> void:
	var at: int = _slot_with(tree_dna)
	var d: Dictionary = player.save_state()
	var row: Array = d["inv"][at] if at >= 0 else []
	player.inv.slots[at] = ItemStack.new()
	player.load_state(d)
	ok("запись рюкзака помнит семечко: третье поле — ДНК", row.size() == 3 and int(row[2]) == tree_dna
			and player.inv.slots[at].dna == tree_dna)
	var forged: Dictionary = d.duplicate(true)
	forged["inv"][at] = [IDs.I.STONE, 3, tree_dna]
	player.load_state(forged)
	var stone_mem: int = player.inv.slots[at].dna
	player.load_state(d)
	ok("память у камня из чужой записи не принимается", stone_mem == Dna.NONE)
	var box: Chest = put_machine("Chest", World.world_to_cell(player.global_position) + Vector2i(3, 0), 0) as Chest
	if box != null:
		box.slots[2] = ItemStack.new(_seed, 4, tree_dna)
		var st: Dictionary = box.save_state()
		box.slots[2] = ItemStack.new()
		box.load_state(JSON.parse_string(JSON.stringify(st)))
		ok("запись сундука помнит семечко и после JSON", box.slots[2].dna == tree_dna and box.slots[2].count == 4)
		remove_machine(box.cell)
	var lying: ItemEntity = ItemEntity.drop(_seed, 2, player.global_position + Vector2(200.0, -40.0), tree_dna)
	var recs: Array = []
	for rec in Save._items_state():
		if int(rec.get("dna", 0)) == tree_dna:
			recs.append(rec)
	lying.queue_free()
	var before: int = _ground(_seed).size()
	Save._place_items(recs)
	var restored: bool = false
	for e in _ground(_seed):
		if (e as ItemEntity).dna == tree_dna and (e as ItemEntity).count == 2:
			restored = true
			e.queue_free()
	ok("запись мира помнит семечко на земле", recs.size() == 1 and restored, "записей %d, было на земле %d" % [recs.size(), before])


## Мешок после гибели (хотбар высыпается в мешок) помнит семечко, подобрал — память в рюкзаке.
func _death_bag(tree_dna: int) -> void:
	var at: int = _slot_with(tree_dna)
	if at < 0:
		return
	player.inv.swap(0, at)
	var n: int = player.inv.slots[0].count
	var bag_e: ItemEntity = player.drop_hotbar_bag()
	var in_bag: bool = false
	if bag_e != null:
		for e in bag_e.bag:
			if int(e[0]) == _seed and (e as Array).size() == 3 and int(e[2]) == tree_dna and int(e[1]) == n:
				in_bag = true
		bag_e._collect_bag(player)
	ok("мешок после гибели помнит семечко; подобрал мешок — память в рюкзаке", in_bag and _slot_with(tree_dna) >= 0
			and player.inv.slots[_slot_with(tree_dna)].count == n)


func _hold(tree_dna: int) -> void:
	var hold: WorldHold = WorldHold.new()
	player.net_uid = 4343
	var at: int = _slot_with(tree_dna)
	var n: int = player.inv.slots[at].count if at >= 0 else 0
	hold.put(player, at)
	var listed: Array = hold.list_of(4343)
	var saved: Array = hold.save()
	var copy: WorldHold = WorldHold.new()
	copy.load_rows(JSON.parse_string(JSON.stringify(saved)))
	hold.take(player)
	ok("трюм помнит семечко: в отсеке, в записи мира и снова в рюкзаке", listed == [[_seed, n, tree_dna]]
			and copy.list_of(4343) == [[_seed, n, tree_dna]] and _slot_with(tree_dna) >= 0
			and player.inv.slots[_slot_with(tree_dna)].count == n, "%s | %s" % [str(listed), str(copy.list_of(4343))])
	# Груз в другой мир: строка записи — с ДНК третьим полем; кривая ДНК — семечко без памяти.
	var path: String = "user://seed_memory_cargo_%d.json" % OS.get_process_id()
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"uid": 4343, "from": "x", "name": "X", "nick": "", "t": 0.0,
			"items": [["SEED_APPLE", 2, tree_dna], ["SEED_APPLE", 1, 999], ["STONE", 5, tree_dna]]}))
	f.close()
	var cargo: Dictionary = Links.read_cargo(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	ok("груз в другой мир везёт память семечка; кривая память и память камня — мимо",
			cargo.get("items") == [[_seed, 2, tree_dna], [_seed, 1], [IDs.I.STONE, 5]], str(cargo.get("items")))
	player.net_uid = 0


# ------------------------------------------------------------------ ПОСАДКА

func _planting(tree_dna: int, d_fish: int) -> void:
	var at: int = _slot_with(tree_dna)
	if at < 0:
		ok("семечко с памятью в рюкзаке", false)
		return
	# Подсказка ячейки говорит, что семечко помнит.
	var lines: Array = []
	if UI.panel != null:
		UI.panel.player = player
		for l in UI.panel._tooltip_for({"kind": "inv", "i": at}):
			lines.append(String(l["t"]))
	ok("подсказка ячейки: семечко помнит дерево, посадишь — помесь", " ".join(lines).contains("Помнит дерево")
			and " ".join(lines).contains("помесь"), " | ".join(lines))
	var en: String = ""
	if UI.panel != null:
		Tr.set_language("en", false)
		for l in UI.panel._tooltip_for({"kind": "inv", "i": at}):
			if String(l["t"]).begins_with("Remembers"):
				en = String(l["t"])
		Tr.set_language(Tr.SOURCE, false)
	ok("по-английски строка о памяти — без кириллицы, цвета словами каталога", en.begins_with("Remembers the tree")
			and RegEx.create_from_string("[А-Яа-яЁё]").search(en) == null, en)
	# Котик с нашивкой-рыбкой сажает семечко яблони-сердечка — помесь.
	player.set_chest(Atelier.guide_cells(FISH))
	var planter: int = Dna.with_coat(player.dna, Avatar.resolve(int(player.look), Profile.Look.COLOR))
	var res: Array = await _plant_from(at)
	var kid: Plant = res[0]
	var cell: Vector2i = res[1]
	var want: int = Dna.cross(tree_dna, planter, hash([cell.x, cell.y]))
	ok("посадил семечко с памятью — росток помесь дерева и посадившего", kid != null and kid.dna == want
			and want != tree_dna and want != planter, "ДНК %d, ждали %d" % [kid.dna if kid != null else -1, want])
	if kid != null:
		var leaf_tree: bool = Dna.color_index(kid.dna, 0) == Dna.color_index(tree_dna, 0)
		ok("у помеси листва одного родителя, цветы — другого", (leaf_tree and Dna.color_index(kid.dna, 1) == Dna.color_index(planter, 1))
				or (not leaf_tree and Dna.color_index(kid.dna, 0) == Dna.color_index(planter, 0)
				and Dna.color_index(kid.dna, 1) == Dna.color_index(tree_dna, 1)))
	# Без нашивки — росток как дерево, с которого семечко.
	player.set_chest(Atelier.blank())
	at = _slot_with(tree_dna)
	var res2: Array = await _plant_from(at) if at >= 0 else [null, Vector2i.ZERO]
	ok("без нашивки семечко с памятью сажает такое же дерево", res2[0] != null and (res2[0] as Plant).dna == tree_dna)
	# Обычное семечко — как раньше: по посадившему.
	player.set_chest(Atelier.guide_cells(FISH))
	var plain_slot: int = _slot_with(Dna.NONE)
	var res3: Array = await _plant_from(plain_slot) if plain_slot >= 0 else [null, Vector2i.ZERO]
	ok("обычное семечко сажает дерево по посадившему, как раньше", res3[0] != null and (res3[0] as Plant).dna == planter)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _empty_bag() -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.changed.emit()


## Ячейка рюкзака с семечком яблони и такой памятью (−1 — нет).
func _slot_with(dna: int) -> int:
	for i in player.inv.slots.size():
		var s: ItemStack = player.inv.slots[i]
		if s.id == _seed and s.dna == dna and not s.is_empty():
			return i
	return -1


## Кучки предмета id на земле.
func _ground(id: int) -> Array:
	var out: Array = []
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and c.item_id == id and not c.is_queued_for_deletion():
				out.append(c)
	return out


## Травяная полянка в небе над миром (как в tree_dna): ровный ряд травы и воздух над ним.
func _build_glade() -> Vector2i:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 4, World.W - GLADE - 4)
	var top: int = World.H
	for x in range(x0, x0 + GLADE):
		top = mini(top, World.surface[x])
	var fy: int = maxi(top - 16, 10)
	clear_box(Vector2i(x0 - 1, fy - 9), GLADE + 2, 9)
	for x in range(x0, x0 + GLADE):
		World.set_tile(x, fy, IDs.T.GRASS)
	# Растения прежних сценариев в полосе полянки снимаются: места под посадки хватает всегда.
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
		var free: bool = col - last >= 6
		for bx in busy:
			if absi(bx - (x0 + col)) < 4:
				free = false
		if free:
			_cols.append(col)
			last = col
	return Vector2i(x0, fy)


## Посадить стопку stack в следующем свободном столбце полянки (в лапе — нулевая ячейка).
func _plant(stack: ItemStack) -> Plant:
	player.inv.slots[0] = stack
	player.inv.changed.emit()
	var res: Array = await _plant_from(0)
	return res[0]


## Посадить семечко из ячейки slot рюкзака: оно переезжает в нулевую ячейку хотбара, герой
## становится рядом со свободным столбцом и жмёт ПКМ. Итог — [росток или null, клетка посадки].
func _plant_from(slot: int) -> Array:
	if _cols.is_empty() or slot < 0:
		return [null, Vector2i.ZERO]
	if slot != 0:
		player.inv.swap(0, slot)
	var col: int = _cols.pop_front()
	var cell: Vector2i = Vector2i(_origin.x + col, _origin.y - 1)
	player.global_position = Vector2(float((_origin.x + col - 2) * World.TILE) + 8.0, float(_origin.y * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.25)
	player.inv.selected = 0
	var n0: int = World.plants.size()
	aim(World.cell_to_world(cell))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	var made: Plant = World.plants[n0] if World.plants.size() == n0 + 1 else null
	if made != null:
		_planted.append(made)
	return [made, cell]
