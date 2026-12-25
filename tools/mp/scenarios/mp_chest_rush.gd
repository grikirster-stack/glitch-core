extends "res://tools/mp/scenarios/mp_inventory.gd"
## mp_chest_rush: двое роются в одном сундуке наперегонки. Каждый клиент случайно жмёт то, что есть в окне
## сундука: стопка в лапу и обратно, половина, обмен, Shift, «Забрать всё», «Сложить всё», «Разложить»,
## бросок на землю, закрыть с вещью в лапе — часто не дожидаясь ответа хоста. А хост в это время сам меняет
## местами ячейки сундука, как корзина и работники. Ничего не должно пропасть или удвоиться: сумма вещей в
## сундуке, двух рюкзаках и на земле сверяется каждый кадр, а в конце у клиентов то же, что у хоста.
##
## Долгая проба руками: -- --mp-scenario=mp_chest_rush --seed=7 --fuzz-ops=2000

const MOVES: int = 160
## Вещи сундука: стопки разной глубины, вещи без стопки и семечки с разной памятью.
const LOAD: Array = [[IDs.I.LAMP, 30], [IDs.I.LAMP, 7], [IDs.I.GLASS, 64], [IDs.I.GLASS, 11], [IDs.I.PRISM, 5],
		[IDs.I.MIRROR, 9], [IDs.I.SCRAP, 40], [IDs.I.IRON_INGOT, 21], [IDs.I.ELYTRA, 1], [IDs.I.ELYTRA, 1]]
const KEYS: Array = ["rush", "rush_end", "rush0", "rush1"]

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _done: Dictionary = {}


func _moves() -> int:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fuzz-ops="):
			return int(a.get_slice("=", 1))
	return MOVES


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	var heroes: Array = [hero_of(0), hero_of(1)]
	var ch: Chest = World.ruin_caches[0]["chest"] if not World.ruin_caches.is_empty() else null
	var spots: Array = _stands(ch.global_position) if ch != null else []
	if heroes.has(null) or spots.size() < 2:
		ok("прокси, тайник и два места у него есть", false, str(spots))
		share_put("rush", {})
		await barrier("rush")
		finish()
		return
	_rng.seed = int(scene.get("seed_value")) * 5779 + 3
	player.global_position = surface_stand(World.world_to_cell(World.spawn_point).x - 50)
	player.vel = Vector2.ZERO
	var goods: Array = LOAD.map(func(row: Array) -> ItemStack: return ItemStack.new(row[0], row[1]))
	for memory in [Dna.NONE, _tree(0), _tree(1)]:
		goods.append(ItemStack.new(IDs.I.SEED_APPLE, 6, memory))
	for i in Chest.CAP:
		ch.slots[i] = goods[i] if i < goods.size() else ItemStack.new()
	for i in 2:
		var p: Player = heroes[i]
		p.invuln = 1.0e9
		for k in p.inv.size:
			p.inv.slots[k] = ItemStack.new()
		p.inv.slots[p.inv.hotbar_size + i] = ItemStack.new(IDs.I.CRYSTAL, 13 + i)
		p.inv.changed.emit()
		ok("клиент %d у тайника" % i, await teleport_proxy(p, spots[i]))
	var before: Dictionary = _sum(ch, heroes)
	share_put("rush", {"cell": ch.cell, "moves": _moves(), "seed": _rng.seed})
	await barrier("rush")

	# Сумма — каждый кадр: видно, на каком ходу вещь пропала или удвоилась.
	var broken: Array = []
	var shuffles: int = 0
	var next: float = now() + 0.5
	var limit: float = now() + 60.0 + _moves() * 0.5
	while now() < limit and (share_get("rush0") == null or share_get("rush1") == null):
		await get_tree().process_frame
		if now() >= next:
			next = now() + _rng.randf_range(0.2, 0.9)
			_shuffle(ch)
			shuffles += 1
		var sum: Dictionary = _sum(ch, heroes)
		if broken.is_empty() and sum != before:
			broken.append("команда %d: %s" % [int(InvOps.stats.get("exec", 0)), _gap(before, sum)])
	ok("хост: ни одна вещь не пропала и не удвоилась ни на одном кадре", broken.is_empty(), "; ".join(broken))
	ok("оба клиента доиграли", share_get("rush0") != null and share_get("rush1") != null)
	await wait(1.0)
	ok("хост: в конце сумма та же", _sum(ch, heroes) == before, _gap(before, _sum(ch, heroes)))
	print("  хост: команд %d, отказов %d, сам переложил %d раз; на земле %d вещей" % [
			int(InvOps.stats.get("exec", 0)), int(InvOps.stats.get("host_refused", 0)), shuffles, _fallen().size()])
	share_put("rush_end", {"chest": _full(ch.slots), "inv0": _full(heroes[0].inv.slots), "inv1": _full(heroes[1].inv.slots)})
	await barrier("rush_end")
	await barrier("done")
	share_clear(KEYS)
	finish()


## Как корзина или работник: две ячейки сундука меняются местами; половина раз — без сигнала, тогда
## подписчики узнают из опроса.
func _shuffle(ch: Chest) -> void:
	var a: int = _rng.randi_range(0, Chest.CAP - 1)
	var b: int = _rng.randi_range(0, Chest.CAP - 1)
	var s: ItemStack = ch.slots[a]
	ch.slots[a] = ch.slots[b]
	ch.slots[b] = s
	if _rng.randf() < 0.5:
		InvOps.chest_changed(ch)


## Память семечка: дерево-сердечко с окрасом coat.
func _tree(coat: int) -> int:
	return Dna.with_coat(Dna.from_patch(Atelier.guide_cells(0)), coat)


func _fallen() -> Array:
	return get_tree().current_scene.get_children().filter(func(c: Node) -> bool:
		return c is ItemEntity and not c.is_queued_for_deletion())


## Сколько чего в сундуке, рюкзаках и на земле — только вещи этой пробы; память семечка — отдельно.
func _sum(ch: Chest, heroes: Array) -> Dictionary:
	var out: Dictionary = {}
	for row in LOAD:
		out[[int(row[0]), 0]] = 0
	out[[IDs.I.CRYSTAL, 0]] = 0
	var stacks: Array = ch.slots.duplicate()
	for h: Player in heroes:
		stacks.append_array(h.inv.slots)
	for s: ItemStack in stacks:
		if not s.is_empty() and (out.has([s.id, 0]) or s.id == IDs.I.SEED_APPLE):
			out[[s.id, s.dna]] = int(out.get([s.id, s.dna], 0)) + s.count
	for e: ItemEntity in _fallen():
		if out.has([e.item_id, 0]) or e.item_id == IDs.I.SEED_APPLE:
			out[[e.item_id, e.dna]] = int(out.get([e.item_id, e.dna], 0)) + e.count
	return out


static func _gap(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a.merged(b):
		if int(a.get(key, 0)) != int(b.get(key, 0)):
			out.append("%s (память %d) %d→%d" % [DB.item_name(key[0]), key[1], int(a.get(key, 0)), int(b.get(key, 0))])
	return ", ".join(out)


static func _full(arr: Array) -> Array:
	return arr.map(func(s: ItemStack) -> Array: return [0, 0, 0] if s.is_empty() else [s.id, s.count, s.dna])


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("rush")
	var plan = share_get("rush")
	if not (plan is Dictionary) or (plan as Dictionary).is_empty():
		finish()
		return
	var ch: Chest = World.machines.get(plan["cell"]) as Chest
	var panel: InventoryPanel = UI.panel
	_rng.seed = int(plan["seed"]) + 101 + i
	player.invuln = 1.0e9
	var shut: int = 0
	for step in int(plan["moves"]):
		if not panel.visible or panel.chest != ch:
			if panel.visible:
				panel.close()
			if not await _open(panel, ch):
				shut += 1
				if shut >= 5:
					break
				continue
		shut = 0
		_move(panel)
		# Треть ходов — не дожидаясь ничего: команды уходят пачкой.
		if _rng.randf() > 0.33:
			await wait(_rng.randf_range(0.0, 0.12))
	ok("c%d: сундук открывается всякий раз" % i, shut == 0, "не открылся %d раз подряд" % shut)
	panel.close()
	ok("c%d: хост ответил на все команды" % i, await wait_until(func() -> bool: return InvOps.pending_count() == 0, WAIT),
			"ждут %d" % InvOps.pending_count())
	ok("c%d: лапа пуста, окно закрыто" % i, panel.held.is_empty() and not panel.visible, str(panel.held))
	share_put("rush%d" % i, true)
	await barrier("rush_end", -1, 120.0)
	var theirs = share_get("rush_end")
	ok("c%d: рюкзак — как у хоста" % i, theirs is Dictionary and await wait_until(func() -> bool:
		return _full(player.inv.slots) == theirs["inv%d" % i], WAIT))
	ok("c%d: сундук открылся — внутри то же, что у хоста" % i, theirs is Dictionary and await _open(panel, ch)
			and await wait_until(func() -> bool: return _full(ch.slots) == theirs["chest"], WAIT))
	print("  клиент %d: ходов %s; команд %d, отказов %d" % [i, str(_done), int(InvOps.stats.get("sent", 0)),
			int(InvOps.stats.get("refused", 0))])
	panel.close()
	await barrier("done")
	finish()


## E у сундука. Отпустить и нажать снова в одном кадре лапа не может: хост увидел бы одно долгое нажатие.
func _open(panel: InventoryPanel, ch: Chest) -> bool:
	await wait(0.12)
	hold(KEY_E)
	var opened: bool = await wait_until(func() -> bool: return panel.visible and panel.chest == ch, 3.0)
	release(KEY_E)
	clear_input()
	return opened


## Один случайный ход окна сундука.
func _move(panel: InventoryPanel) -> void:
	var r: float = _rng.randf()
	var right: bool = _rng.randf() < 0.35
	var in_chest: int = _rng.randi_range(0, Chest.CAP - 1)
	var in_bag: int = _rng.randi_range(0, mini(player.inv.open, player.inv.size) - 1)
	var name: String = ""
	if r < 0.34:
		name = "сундук"
		panel._click_chest(in_chest, right)
	elif r < 0.64:
		name = "рюкзак"
		panel._click_inv(in_bag, right)
	elif r < 0.74:
		name = "Shift"
		if right:
			panel.quick_move_inv(in_bag)
		else:
			panel.quick_move_chest(in_chest)
	elif r < 0.79:
		name = "забрать всё"
		panel.take_all()
	elif r < 0.86:
		name = "сложить всё"
		panel.put_all()
	elif r < 0.89:
		name = "разложить"
		panel.sort_bag()
	elif r < 0.93:
		name = "бросить"
		if panel.held.is_empty():
			panel.drop_slot("inv", in_bag, 1)
		else:
			panel.drop_held(1)
	elif r < 0.96:
		name = "бросить из сундука"
		panel.drop_slot("chest", in_chest, 1)
	else:
		name = "закрыть"
		panel.close()
	_done[name] = int(_done.get(name, 0)) + 1
