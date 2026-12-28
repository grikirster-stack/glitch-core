extends ScenarioBase
## Резина (docs/rubber.md). Владелец, декабрь 2026: «добавим каучуковое дерево, с него можно
## собирать сок; если смешать его с серой — получится резиновый блок. Его можно ставить на дно
## шахты: упал с высоты — урон меньше, ну и отскок. Плюс проработать механику отскока».
##  * мир: каучуковые деревья на лугах (первые — недалеко от лагеря, в списке растений —
##    последними), серные жилы в самой глубине; мир старше резины получает серу рассветами,
##    а дерево на застроенном месте в нём не встаёт;
##  * дерево: E собирает сок из плошки прямо в рюкзак, сок набегает снова; срубил — брёвна и
##    семечко, семечко сажается; рецепт открывается подбором и даёт два блока;
##  * батут: резина возвращает долю удара, слой толще — отскок сильнее; с зажатым прыжком —
##    раскачка до потолка слоя и не выше; с зажатым S — сел без отскока; прыжок с места выше;
##  * падение: на резину — безопасно втрое выше, дальше урон вдвое меньше, и с отскоком тоже;
##    раскачка на батуте сама не ушибает;
##  * стена отбрасывает, труба из двух стенок поднимает зигзагом, потолок отбивает вниз;
##  * предмет и котик-ниндзя на резине подпрыгивают, звёздочка рикошетит золотой.

## Площадка в небе: ряд клеток P, слева направо — три батута (1, 2 и 3 слоя), камень,
## коридор со стеной, труба и комнатка с резиновым потолком.
const P: int = 30
const TILE: float = 16.0
const PAD_1: int = 0
const PAD_2: int = 6
const PAD_3: int = 12
const STONE_PAD: int = 18
const LANE: int = 24      ## коридор: пол LANE…LANE+10, каменная стена слева, резиновая справа
const TUBE: int = 40      ## труба: стенки TUBE и TUBE+4, между ними три клетки
const TUBE_H: int = 18
const ROOM: int = 48      ## комнатка: пол ROOM…ROOM+2, резиновый потолок в трёх клетках над ним

var bx: int = 0
var top: float = float(P) * TILE


func run() -> void:
	player.invuln = 1.0e9
	_data()
	await _world()
	await _tree()
	_build()
	await _bounce()
	await _pump()
	await _falls()
	await _jumps()
	await _wall()
	await _tube()
	await _ceiling()
	await _things()
	await _star()
	await _stall_sells()
	_grove_asks()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ И МИР

## Своя роща каучука — сок спрашивают и без запаса (ребёнок вырастил два дерева, а заказа не дождался);
## дикие деревья и один росток не в счёт; серу и резину по-прежнему — только с полки.
func _grove_asks() -> void:
	var asked: Dictionary = {}
	for s in 40:
		for o in Farm.make_plan(900 + s, 1, Biomes.MEADOW, {}, [IDs.I.LATEX]):
			asked[int(o[0])] = true
	ok("растёт своя роща — сок каучука заказывают и без запаса", asked.has(IDs.I.LATEX) and not asked.has(IDs.I.RUBBER)
			and not asked.has(IDs.I.SULFUR), str(asked.keys()))
	Game._ensure_flora()
	var shop: Stall = MachineBase.create("Stall") as Stall
	shop.cell = World.beacon_cell
	shop.owner_uid = WormPets.uid_of(player)
	var wild: bool = shop.open_goods().is_empty()
	var row: int = World.surface[World.beacon_cell.x]
	var first: Plant = World.add_planted("rubber", World.beacon_cell.x + 5, row, -1.0, 0, String(player.nick))
	var one: bool = shop.open_goods().is_empty()
	var second: Plant = World.add_planted("rubber", World.beacon_cell.x + 7, row, Game.game_time, 0, String(player.nick))
	Game._flora_added()
	var sprout: bool = shop.open_goods().is_empty()
	second.born = -1.0
	ok("роща — два взрослых посаженных дерева: дикие, одно и росток не в счёт", wild and one and sprout
			and shop.open_goods() == [IDs.I.LATEX], str([wild, one, sprout, shop.open_goods()]))
	first.alive = false
	second.alive = false
	shop.free()


func _data() -> void:
	var rec: Dictionary = DB.find_recipe_for(IDs.I.RUBBER)
	ok("рецепт: %d сока каучука и сера — %d резиновых блока" % [Balance.RUBBER_CRAFT_LATEX, Balance.RUBBER_CRAFT_OUT],
			not rec.is_empty() and int(rec["amount"]) == Balance.RUBBER_CRAFT_OUT and rec["in"].size() == 2
			and int(rec["in"].get(IDs.I.LATEX, 0)) == Balance.RUBBER_CRAFT_LATEX and int(rec["in"].get(IDs.I.SULFUR, 0)) == 1)
	ok("рецепт закрыт, пока в рюкзаке не побывал сок или сера", not rec.is_empty() and not DB.recipe_unlocked(rec, player))
	ok("резина прыгучая, ставится блоком и копается обратно", DB.tile_rubber(IDs.T.RUBBER) and DB.tile_bouncy(IDs.T.RUBBER)
			and not DB.tile_rubber(IDs.T.MUSH_CAP) and DB.tile_drop(IDs.T.RUBBER) == IDs.I.RUBBER
			and DB.item_place(IDs.I.RUBBER) == "tile:%d" % IDs.T.RUBBER and DB.tile_drop(IDs.T.SULFUR_ORE) == IDs.I.SULFUR)
	# Раскачка сама не ушибает: потолок отскока каждого слоя ниже его безопасной высоты.
	var gentle: bool = true
	for n in range(1, Balance.RUBBER_LAYERS + 1):
		gentle = gentle and float(ItemNotes.rubber_height(n)) < float(Balance.RUBBER_SAFE_TILES[n - 1])
	ok("потолок отскока ниже безопасной высоты слоя: %d, %d и %d клеток" % [ItemNotes.rubber_height(1),
			ItemNotes.rubber_height(2), ItemNotes.rubber_height(3)], gentle and ItemNotes.rubber_height(1) < ItemNotes.rubber_height(2)
			and ItemNotes.rubber_height(2) < ItemNotes.rubber_height(3))
	_trade()


## Прилавок и верстак: сок и резину покупают там, где растёт каучук, серу — везде; за ними
## приходят, только когда они лежат в сундуках у прилавка.
func _trade() -> void:
	var warm: Array = _stall_items(Biomes.MEADOW, Farm.STARS_MAX)
	var city: Array = _stall_items(Biomes.CITY, Farm.STARS_MAX)
	var snow: Array = _stall_items(Biomes.SNOW, Farm.STARS_MAX)
	var first: Array = _stall_items(Biomes.MEADOW, 1)
	var third: Array = _stall_items(Biomes.MEADOW, 3)
	ok("каучук растёт в Мурграде и Городе, в Снегу и Адском краю — нет", Biomes.rubber_grows(Biomes.MEADOW)
			and Biomes.rubber_grows(Biomes.CITY) and not Biomes.rubber_grows(Biomes.SNOW) and not Biomes.rubber_grows(Biomes.HELL))
	ok("прилавок: сок, серу и резину покупают, где растёт каучук", warm.has(IDs.I.LATEX) and warm.has(IDs.I.SULFUR)
			and warm.has(IDs.I.RUBBER) and city.has(IDs.I.LATEX) and city.has(IDs.I.RUBBER), str(warm))
	ok("прилавок в Снегу: сера есть, сока и резины не просят — там их не добыть", snow.has(IDs.I.SULFUR)
			and not snow.has(IDs.I.LATEX) and not snow.has(IDs.I.RUBBER), str(snow))
	ok("сок покупают с первой звезды, серу — с третьей, резину — с четвёртой", first.has(IDs.I.LATEX)
			and not first.has(IDs.I.SULFUR) and third.has(IDs.I.SULFUR) and not third.has(IDs.I.RUBBER), str(third))
	# Товары «с полки»: без запаса в сундуках их не спрашивают ни в один день, ни при каких звёздах.
	var shelf: Array = [IDs.I.LATEX, IDs.I.SULFUR, IDs.I.RUBBER]
	var days: int = 40
	var unasked: bool = true
	var same: bool = true
	for s in days:
		for stars in range(1, Farm.STARS_MAX + 1):
			var plain: Array = Farm.make_plan(900 + s, stars, Biomes.MEADOW)
			for o in plain:
				if shelf.has(int(o[0])):
					unasked = false
			# Чужой запас (уголь) план меняет, а резину в него не приводит.
			for o in Farm.make_plan(900 + s, stars, Biomes.MEADOW, {IDs.I.COAL: 20}):
				if shelf.has(int(o[0])):
					unasked = false
			# Запаса мало на заказ (4 сока из 5) — как будто его нет.
			if Farm.make_plan(900 + s, stars, Biomes.MEADOW, {IDs.I.LATEX: 4, IDs.I.SULFUR: 3, IDs.I.RUBBER: 3}) != plain:
				same = false
	ok("без запаса у прилавка сок, серу и резину не спрашивают: %d дней, все звёзды" % days, unasked)
	ok("запаса меньше заказа — план тот же, что без него", same)
	# С запасом — приходят и за ними, и не больше, чем лежит в сундуках.
	var asked: Dictionary = {}
	var over: bool = false
	for s in days:
		var stock: Dictionary = {IDs.I.LATEX: 5, IDs.I.SULFUR: 4, IDs.I.RUBBER: 4}
		var got: Dictionary = {}
		for o in Farm.make_plan(900 + s, Farm.STARS_MAX, Biomes.MEADOW, stock):
			if shelf.has(int(o[0])):
				asked[int(o[0])] = int(asked.get(int(o[0]), 0)) + 1
				got[int(o[0])] = int(got.get(int(o[0]), 0)) + int(o[1])
		for id in got:
			if int(got[id]) > int(stock[id]):
				over = true
	ok("лежат в сундуках — за ними приходят: за соком, серой и резиной", asked.has(IDs.I.LATEX) and asked.has(IDs.I.SULFUR)
			and asked.has(IDs.I.RUBBER), "за %d дней: сок %d, сера %d, резина %d" % [days, int(asked.get(IDs.I.LATEX, 0)),
			int(asked.get(IDs.I.SULFUR, 0)), int(asked.get(IDs.I.RUBBER, 0))])
	ok("просят не больше, чем лежит: запас на один заказ — один покупатель", not over)
	var bench: Dictionary = WorkBench.recipe_for(IDs.I.RUBBER, null)
	ok("верстак делает резину по образцу: %s" % WorkBench.needs_text(bench), not bench.is_empty()
			and int(bench["in"].get(IDs.I.LATEX, 0)) == Balance.RUBBER_CRAFT_LATEX, WorkBench.needs_text(bench))


## Предметы, которые спрашивают у прилавка края biome при stars звёздах.
func _stall_items(biome: String, stars: int) -> Array:
	return Farm.goods(biome, stars).map(func(g) -> int: return int(g[0]))


## Настоящий прилавок на площадке: сок лежит в сундуке рядом — в плане дня ровно один заказ
## на него, покупатель берёт сок из сундука сам и уходит довольным.
func _stall_sells() -> void:
	release_all()
	var farm_was: Dictionary = Game.farm.duplicate(true)
	var time_was: float = Game.time_of_day
	Game.farm.clear()
	Game.time_of_day = 0.2
	var uid: int = WormPets.uid_of(player)
	var row: int = P - 1
	var at_stall: Vector2i = Vector2i(bx + LANE + 4, row)
	var at_chest: Vector2i = Vector2i(bx + LANE + 5, row)
	await _stand(LANE + 3)
	var chest: Chest = put_machine("Chest", at_chest, 0) as Chest
	var stall: Stall = put_machine("Stall", at_stall, 0) as Stall
	if chest == null or stall == null:
		ok("прилавок и сундук поставлены", false)
		return
	for m in [chest, stall]:
		if m.has_method("stamp"):
			m.call("stamp", player)
	var per_order: int = 0
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.LATEX:
			per_order = int(g[1])
	chest.receive_item(IDs.I.LATEX, per_order)
	await wait_until(func() -> bool: return int(Farm.state(uid)["day"]) == Game.day_number, 3.0)
	var plan: Array = (Farm.state(uid)["plan"] as Array).duplicate(true)
	var latex_orders: int = 0
	for o in plan:
		if int(o[0]) == IDs.I.LATEX:
			latex_orders += 1
		else:
			chest.receive_item(int(o[0]), int(o[1]))   # остальным покупателям — их товар
	ok("сок лежит в сундуке у прилавка — в плане дня один заказ на него", latex_orders == 1, str(plan))
	var happy: bool = false
	for k in plan.size():
		var came0: int = int(Farm.state(uid)["came"])
		stall._next_t = 0.05
		await wait_until(func() -> bool: return int(Farm.state(uid)["came"]) > came0, 3.0)
		if stall.queue.is_empty():
			break
		var c: Dictionary = stall.queue[stall.queue.size() - 1]
		var is_latex: bool = int(c["id"]) == IDs.I.LATEX
		var sold: bool = await wait_until(func() -> bool: return int(c["st"]) == Stall.Cs.HAPPY,
				Balance.STALL_ARRIVE + Balance.STALL_SERVE + 3.0)
		if is_latex:
			happy = sold
		await wait_until(func() -> bool: return stall.queue.is_empty(), Balance.STALL_LEAVE + 2.0)
	ok("покупатель пришёл за соком, взял его из сундука и ушёл довольным", happy and chest_count(chest, IDs.I.LATEX) == 0
			and int(Farm.state(uid)["hearts"]) >= 1, "сока в сундуке %d, сердечек %d" % [chest_count(chest, IDs.I.LATEX),
			int(Farm.state(uid)["hearts"])])
	remove_machine(at_stall)
	remove_machine(at_chest)
	Game.farm = farm_was
	Game.time_of_day = time_was


func _rubber_trees() -> Array:
	var out: Array = []
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == "rubber" and float(p.born) < 0.0:
			out.append(p)
	return out


func _world() -> void:
	var trees: Array = _rubber_trees()
	var mid: int = World.W / 2
	var near: int = 0
	var last_other: int = -1
	var first_rubber: int = 1 << 30
	for i in World.plants.size():
		if String(World.plants[i].kind) == "rubber":
			first_rubber = mini(first_rubber, i)
		elif not Plant.LATE_KINDS.has(String(World.plants[i].kind)) and not bool(World.plants[i].late):
			# Колоски и гнёзда пыхтунов пришли в игру позже каучука и стоят за ним; досаженные
			# деревья (World._fill_trees, флаг late) — тоже: на части сидов они идут после каучука.
			last_other = i
	for p in trees:
		var d: int = absi(World.world_to_cell(p.global_position).x - mid)
		# У лагеря — в полосе RUBBER_NEAR или, где в ней нет места, сразу за ней (World.PIE_PLANT_FAR).
		if d >= World.RUBBER_NEAR.x and d <= World.RUBBER_NEAR.y + World.PIE_PLANT_FAR:
			near += 1
	ok("каучуковые деревья растут на лугах, первые — недалеко от лагеря", trees.size() >= 2 and trees.size() <= World.RUBBER_TREES
			and near >= 1, "деревьев %d, у лагеря %d" % [trees.size(), near])
	ok("в списке растений они последние: номера прежних не съехали", first_rubber > last_other,
			"первое каучуковое %d, последнее прежнее %d" % [first_rubber, last_other])
	# Серные жилы — только в самой глубине.
	var key: String = str(IDs.T.SULFUR_ORE)
	var cells: int = 0
	var shallow: int = 0
	for y in World.H:
		for x in World.W:
			if World.get_tile(x, y) != IDs.T.SULFUR_ORE:
				continue
			cells += 1
			# Запас в двадцатую долю глубины: после жил поверхность ещё ровняют (лагерь, озёра).
			var s: int = World.surface[x]
			if float(y - s) / float(World.H - s) <= float(World.REGROW_DEPTH[IDs.T.SULFUR_ORE]) - 0.05:
				shallow += 1
	ok("серные жилы лежат в самой глубине", cells > 100 and shallow == 0 and int(World.ore_initial.get(key, 0)) == cells,
			"клеток %d, выше нормы %d, перепись %s" % [cells, shallow, str(World.ore_initial.get(key, "нет"))])
	ok("сера глубже кристалла, подсказка рецепта зовёт к лаве", float(World.REGROW_DEPTH[IDs.T.SULFUR_ORE])
			> float(World.REGROW_DEPTH[IDs.T.CRYSTAL_ORE]) and ItemNotes.how_to_get(IDs.I.SULFUR).contains("у лавы"),
			ItemNotes.how_to_get(IDs.I.SULFUR))
	# Мир старше резины: в файле серы нет ни в клетках, ни в переписи.
	var d0: Dictionary = World.save_state()
	var old_tiles: PackedByteArray = d0["tiles"]
	for i in old_tiles.size():
		if old_tiles[i] == IDs.T.SULFUR_ORE:
			old_tiles[i] = IDs.T.STONE
	d0["tiles"] = old_tiles
	var census: Dictionary = (d0["ore_initial"] as Dictionary).duplicate()
	census.erase(key)
	d0["ore_initial"] = census
	var loaded: bool = World.load_state(d0)
	ok("мир старше резины: серы в нём нет, а норма взята у генератора", loaded and World.ore_count(IDs.T.SULFUR_ORE) == 0
			and int(World.ore_initial.get(key, -1)) == cells, "норма %s" % str(World.ore_initial.get(key, "нет")))
	var added: Dictionary = World.regrow_ores(1)
	var first: int = World.ore_count(IDs.T.SULFUR_ORE)
	for day in range(2, 8):
		World.regrow_ores(day)
	var week: int = World.ore_count(IDs.T.SULFUR_ORE)
	ok("сера проступает рассветами: сначала новые жилы, потом они растут", int(added.get(IDs.T.SULFUR_ORE, 0)) == first
			and first >= 1 and first <= Balance.ORE_REGROW_SEEDS and week > first * 4, "рассвет 1 — %d, рассвет 7 — %d" % [first, week])
	await wait(0.1)


# ------------------------------------------------------------------ ДЕРЕВО

func _tree() -> void:
	var trees: Array = _rubber_trees()
	if trees.size() < 2:
		ok("для проверки дерева нужно два каучуковых дерева", false, str(trees.size()))
		return
	var a: Plant = trees[0]
	var b: Plant = trees[1]
	Game.flora_at(a.index)
	ok("на новом дереве плошка полная", Game.flora_at(a.index) == int(Plant.info("rubber")["max"]) and a.grown())
	var l0: int = player.inv.count_of(IDs.I.LATEX)
	player.global_position = a.global_position + Vector2(-14.0, -12.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var said: String = Tr.shown(Game.plant_pick(player, a.index))
	ok("E у дерева — сок из плошки сразу в рюкзаке", player.inv.count_of(IDs.I.LATEX) == l0 + int(Plant.info("rubber")["max"])
			and Game.flora_at(a.index) == 0 and said.contains("сок"), "«%s»" % said)
	var again: String = Tr.shown(Game.plant_pick(player, a.index))
	ok("плошка пуста — сок ещё набегает", again.contains("набегает") and player.inv.count_of(IDs.I.LATEX) == l0 + 3, "«%s»" % again)
	Game._tick_flora(float(Plant.info("rubber")["regrow"]) + 1.0)
	ok("сок набегает снова", Game.flora_at(a.index) == 1)
	# Работник корзины (хозяйство) берёт сок тем же путём, что плоды, — и тоже весь разом.
	for k in 2:
		Game._tick_flora(float(Plant.info("rubber")["regrow"]) + 1.0)
	var got: Array = Game.plant_take(a.index)
	ok("работник корзины забирает из плошки весь сок", int(got[0]) == IDs.I.LATEX and int(got[1]) == 3
			and Game.flora_at(a.index) == 0, str(got))
	# Рецепт: подбор открыл строку, из двух соков и серы — два блока.
	var rec: Dictionary = DB.find_recipe_for(IDs.I.RUBBER)
	ok("сок в рюкзаке — рецепт резины открылся", DB.recipe_unlocked(rec, player)
			and String(InvOps.craft_check(player, rec)["code"]) == "missing")
	player.inv.add(IDs.I.SULFUR, 1)
	var can: bool = String(InvOps.craft_check(player, rec)["code"]) == "ok"
	InvOps.do_craft(player, rec, null)
	ok("сок с серой — резиновые блоки", can and player.inv.count_of(IDs.I.RUBBER) == Balance.RUBBER_CRAFT_OUT
			and player.inv.count_of(IDs.I.SULFUR) == 0 and player.inv.count_of(IDs.I.LATEX) == l0 + 3 - Balance.RUBBER_CRAFT_LATEX)
	# Срубить: брёвна и семечко; семечко сажается.
	var logs0: int = player.inv.count_of(IDs.I.LOG)
	var seeds0: int = player.inv.count_of(IDs.I.SEED_RUBBER)
	player.global_position = b.global_position + Vector2(-14.0, -12.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var said2: String = Tr.shown(Game.chop_plant(player, b.index))
	ok("срубил — брёвна и семечко каучука", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.LOG) >= logs0 + 3 and player.inv.count_of(IDs.I.SEED_RUBBER) > seeds0, 4.0)
			and not b.alive, "«%s»" % said2)
	ok("семечко каучука — семечко каучукового дерева", World.seed_kind(IDs.I.SEED_RUBBER) == "rubber")
	var spot: Vector2i = World.world_to_cell(b.global_position) + Vector2i(0, -1)
	var why: String = Game.plant_seed(player, IDs.I.SEED_RUBBER, spot)
	var sprout: Plant = World.plants[World.plants.size() - 1]
	ok("семечко сажается: росток каучукового дерева", why == "" and String(sprout.kind) == "rubber" and sprout.born >= 0.0
			and not sprout.grown(), "«%s»" % why)
	# Мир старше резины: дерево, которого в файле нет, встаёт только на свободном месте.
	var specs: Array = []
	for s in World.plant_specs():
		if String(s[0]) != "rubber":
			specs.append(s)
	var cell: Vector2i = World.world_to_cell(a.global_position)
	World.set_tile(cell.x, cell.y - 2, IDs.T.STONE)
	World.apply_plant_specs(specs)
	var others: bool = true
	for t in trees:
		if t != a and t != b:
			others = others and bool(t.alive)
	ok("мир старше резины: на застроенном месте дерево не встаёт, остальные стоят", not a.alive and others)
	World.set_tile(cell.x, cell.y - 2, IDs.T.AIR)
	a.alive = true


# ------------------------------------------------------------------ ПЛОЩАДКА

func _build() -> void:
	bx = World.beacon_cell.x + 30
	if World.village_cell.x >= 0 and absi(World.village_cell.x - (bx + 30)) < 110:
		bx = World.beacon_cell.x - 90
	clear_box(Vector2i(bx - 6, 0), 66, P + 6)
	for k in 3:
		_fill(bx + PAD_1 + k, P, 1, IDs.T.RUBBER)
		_fill(bx + PAD_2 + k, P, 2, IDs.T.RUBBER)
		_fill(bx + PAD_3 + k, P, 3, IDs.T.RUBBER)
		_fill(bx + STONE_PAD + k, P, 1, IDs.T.STONE)
		_fill(bx + ROOM + k, P, 1, IDs.T.STONE)
		World.set_tile(bx + ROOM + k, P - 4, IDs.T.RUBBER)
	for x in range(bx + LANE, bx + LANE + 11):
		World.set_tile(x, P, IDs.T.STONE)
	for dy in range(1, 5):
		World.set_tile(bx + LANE, P - dy, IDs.T.STONE)
		World.set_tile(bx + LANE + 11, P - dy, IDs.T.RUBBER)
	World.set_tile(bx + LANE + 11, P, IDs.T.STONE)
	for x in range(bx + TUBE, bx + TUBE + 5):
		World.set_tile(x, P, IDs.T.STONE)
	for dy in range(1, TUBE_H + 1):
		World.set_tile(bx + TUBE, P - dy, IDs.T.RUBBER)
		World.set_tile(bx + TUBE + 4, P - dy, IDs.T.RUBBER)


## Столбик из n клеток тайла id вниз от (x, y).
func _fill(x: int, y: int, n: int, id: int) -> void:
	for k in n:
		World.set_tile(x, y + k, id)


## Середина клетки col площадки по x, px.
func _cx(col: int) -> float:
	return float(bx + col) * TILE + 8.0


## Поставить героя в воздух: tiles клеток над площадкой над клеткой col.
func _drop(col: int, tiles: int) -> void:
	player.global_position = Vector2(_cx(col), top - float(tiles) * TILE - 12.0)
	player.vel = Vector2.ZERO
	player.last_bounce = 0.0
	player.last_fall_damage = 0.0
	await wait(0.05)


## Поставить героя стоять на площадке над клеткой col и дождаться земли.
func _stand(col: int) -> void:
	release_all()
	player.global_position = Vector2(_cx(col), top - 11.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.2)


## Дождаться, пока герой перестанет прыгать и встанет.
func _settle(limit: float = 10.0) -> bool:
	var stood: bool = await wait_until(func() -> bool: return player.on_ground and player.bounce_chain == 0, limit)
	await wait(0.15)
	return stood


## Скорость удара после падения с tiles клеток, px/с (не выше предельной).
func _impact(tiles: int) -> float:
	return minf(Player.MAX_FALL, sqrt(2.0 * Player.GRAVITY * (float(tiles) * TILE + 1.0)))


# ------------------------------------------------------------------ БАТУТ

func _bounce() -> void:
	var got: Array = []
	for i in 3:
		var col: int = [PAD_1, PAD_2, PAD_3][i] + 1
		await _drop(col, 9)
		await wait_until(func() -> bool: return player.last_bounce > 0.0, 3.0)
		got.append(player.last_bounce)
		ok("слоёв резины под лапами — %d" % (i + 1), player.rubber_under(Player.RUBBER_PROXY_REACH) == i + 1,
				str(player.rubber_under(Player.RUBBER_PROXY_REACH)))
		var want: float = _impact(9) * float(Balance.RUBBER_BOUNCE_K[i])
		ok("упал на резину в %d слоя — подбросило на долю удара %.2f" % [i + 1, float(Balance.RUBBER_BOUNCE_K[i])],
				absf(float(got[i]) - want) < want * 0.04, "%.0f px/с, ждали %.0f" % [float(got[i]), want])
		var stood: bool = await _settle()
		ok("попрыгал и встал сам", stood and player.rubber_under() == i + 1, "цепочка %d" % player.bounce_chain)
	ok("слой толще — отскок сильнее", float(got[0]) < float(got[1]) and float(got[1]) < float(got[2]), str(got))
	# S — сесть без отскока.
	hold(KEY_S)
	await _drop(PAD_2 + 1, 9)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)
	release(KEY_S)
	ok("с зажатым S — сел на резину мягко, без отскока", player.last_bounce == 0.0 and player.on_ground
			and player.rubber_under() == 2, "отскок %.0f" % player.last_bounce)
	# Маленький шаг — не прыжок.
	await _stand(PAD_1 + 1)
	ok("стоит на резине спокойно", player.on_ground and player.last_bounce == 0.0 and player.bounce_chain == 0)


## Раскачка с зажатым прыжком: до потолка слоя и не выше; сама не ушибает.
func _pump() -> void:
	for i in [0, 2]:
		var col: int = [PAD_1, PAD_2, PAD_3][i] + 1
		await _stand(col)
		player.invuln = 0.0
		player.hp = player.max_hp()
		var y0: float = player.global_position.y
		var best: float = 0.0
		var apex: float = y0
		hold(KEY_SPACE)
		var t0: float = now()
		while now() - t0 < (5.5 if i == 0 else 7.0):
			best = maxf(best, player.last_bounce)
			apex = minf(apex, player.global_position.y)
			await get_tree().physics_frame
		var cap: float = float(Balance.RUBBER_BOUNCE_MAX[i])
		var tiles: float = (y0 - apex) / TILE
		ok("зажатый прыжок раскачивает батут в %d слой(я) до потолка: %.0f px/с" % [i + 1, cap], is_equal_approx(best, cap),
				"лучший отскок %.1f" % best)
		ok("и подбрасывает на %d клеток, не выше" % ItemNotes.rubber_height(i + 1), tiles >= float(ItemNotes.rubber_height(i + 1))
				and tiles < float(ItemNotes.rubber_height(i + 1)) + 1.0, "%.1f клетки" % tiles)
		ok("раскачка сама не ушибает", player.hp >= player.max_hp(), "здоровье %.0f" % player.hp)
		release(KEY_SPACE)
		hold(KEY_S)
		await wait_until(func() -> bool: return player.on_ground and player.bounce_chain == 0, 6.0)
		release(KEY_S)
		ok("S в полёте — сел и остановился", player.on_ground and player.rubber_under() == i + 1)
		player.invuln = 1.0e9


# ------------------------------------------------------------------ ПАДЕНИЕ

## Падение с tiles клеток на клетку col: урон, который оно нанесло (S — сесть без отскока).
func _fall_damage(col: int, tiles: int, sit: bool) -> float:
	await _stand(col)
	await wait(0.7)   # прошлый ушиб ещё бережёт героя 0,6 с
	player.invuln = 0.0
	player.hp = player.max_hp()
	if sit:
		hold(KEY_S)
	await _drop(col, tiles)
	await wait_until(func() -> bool: return player.on_ground or player.last_bounce > 0.0 or player.dead, 6.0)
	await wait(0.1)
	# Урон — по записи о падении, а не по здоровью: оно понемногу возвращается само.
	var dmg: float = player.last_fall_damage
	release(KEY_S)
	player.invuln = 1.0e9
	return dmg


func _falls() -> void:
	var per: float = Balance.FALL_DMG_PER_TILE
	var hard: float = await _fall_damage(STONE_PAD + 1, 20, false)
	ok("на камень с 20 клеток — больно", is_equal_approx(hard, (20.0 - Balance.FALL_SAFE_TILES) * per), "−%.0f" % hard)
	var one: float = await _fall_damage(PAD_1 + 1, 20, true)
	ok("на резину в один слой с 20 клеток — втрое мягче", is_equal_approx(one, (20.0 - 12.0) * per * Balance.RUBBER_FALL_K)
			and one < hard * 0.34, "−%.0f" % one)
	var three: float = await _fall_damage(PAD_3 + 1, 20, true)
	ok("на резину в три слоя с 20 клеток — не больно вовсе", three == 0.0 and player.last_fall_damage == 0.0, "−%.0f" % three)
	var deep: float = await _fall_damage(PAD_3 + 1, 30, true)
	ok("три слоя, 30 клеток — урон только за клетки сверх 24 и вдвое меньше",
			is_equal_approx(deep, (30.0 - 24.0) * per * Balance.RUBBER_FALL_K), "−%.0f" % deep)
	# Без S: тот же урон и отскок — резина смягчает, а не гасит.
	var bounced: float = await _fall_damage(PAD_1 + 1, 30, false)
	ok("с отскоком урон тот же: резина смягчает, а не гасит", is_equal_approx(bounced, (30.0 - 12.0) * per * Balance.RUBBER_FALL_K)
			and player.last_bounce > 0.0 and not player.dead, "−%.0f, отскок %.0f" % [bounced, player.last_bounce])
	ok("о смягчённом падении сказано: сколько сняло и сколько сняли бы камни", note_has("Резина смягчила: с 30 клеток −54 здоровья вместо −144"))
	await _settle()


# ------------------------------------------------------------------ ПРЫЖОК С МЕСТА

## Высота короткого прыжка с клетки col, px.
func _jump_height(col: int) -> float:
	await _stand(col)
	var y0: float = player.global_position.y
	var best: float = y0
	hold(KEY_SPACE)
	await wait(0.08)
	release(KEY_SPACE)
	var t0: float = now()
	while now() - t0 < 1.6:
		best = minf(best, player.global_position.y)
		await get_tree().physics_frame
	hold(KEY_S)
	await wait_until(func() -> bool: return player.on_ground and player.bounce_chain == 0, 4.0)
	release(KEY_S)
	return y0 - best


func _jumps() -> void:
	var ground: float = await _jump_height(STONE_PAD + 1)
	var one: float = await _jump_height(PAD_1 + 1)
	var three: float = await _jump_height(PAD_3 + 1)
	var k1: float = float(Balance.RUBBER_JUMP_K[0])
	ok("с резины прыжок с места выше в %.1f² раза" % k1, absf(one - ground * k1 * k1) < 6.0 and one > ground * 2.0,
			"камень %.0f px, резина %.0f px" % [ground, one])
	ok("с трёх слоёв — ещё выше", three > one * 1.3, "%.0f px" % three)


# ------------------------------------------------------------------ СТЕНА, ТРУБА, ПОТОЛОК

func _wall() -> void:
	# Камень: упёрся и встал.
	await _stand(LANE + 4)
	var w0: int = player.wall_bounces
	hold(KEY_A)
	await wait(0.8)
	release(KEY_A)
	ok("каменная стена останавливает", player.wall_bounces == w0 and absf(player.vel.x) < 1.0
			and player.global_position.x < _cx(LANE + 1) + 1.0, "x %.0f" % player.global_position.x)
	# Блок резины по пояс — не стена: в него упираются, как в любой другой.
	World.set_tile(bx + LANE + 2, P - 1, IDs.T.RUBBER)
	await _stand(LANE + 5)
	hold(KEY_A)
	await wait(0.8)
	release(KEY_A)
	ok("резиновый блок по пояс не отбрасывает: в него упираются", player.wall_bounces == w0 and absf(player.vel.x) < 1.0
			and player.global_position.x < _cx(LANE + 3) + 1.0, "x %.0f" % player.global_position.x)
	World.set_tile(bx + LANE + 2, P - 1, IDs.T.AIR)
	# Резина выше головы: отбросило назад.
	await _stand(LANE + 6)
	hold(KEY_D)
	var hit: bool = await wait_until(func() -> bool: return player.wall_bounces > w0, 2.0)
	var back: float = player.last_wall_bounce
	var want: float = Player.SPEED * Balance.RUBBER_WALL_K
	var from: float = player.global_position.x
	await wait(Balance.RUBBER_WALL_FLY - 0.05)
	ok("резиновая стена отбрасывает назад", hit and absf(back - want) < 8.0 and player.global_position.x < from - 14.0,
			"назад %.0f px/с, ждали %.0f; отлетел на %.0f px" % [back, want, from - player.global_position.x])
	release(KEY_D)
	await wait(0.4)
	ok("отпустил — встал, сам не скачет", player.on_ground and absf(player.vel.x) < 1.0)


func _tube() -> void:
	await _stand(TUBE + 2)
	var y0: float = player.global_position.y
	var w0: int = player.wall_bounces
	player.invuln = 0.0
	player.hp = player.max_hp()
	hold_all([KEY_SPACE, KEY_D])
	var t0: float = now()
	var out: bool = await wait_until(func() -> bool: return player.global_position.y < y0 - float(TUBE_H - 2) * TILE, 6.0)
	var took: int = player.wall_bounces - w0
	var secs: float = now() - t0
	release_all()
	ok("труба из двух резиновых стенок: с зажатым прыжком котик взлетает зигзагом", out and took >= 6 and secs < 4.0,
			"поднялся на %.1f клетки за %.1f с, отскоков от стен %d" % [(y0 - player.global_position.y) / TILE, secs, took])
	# Без прыжка стена только отбрасывает — вверх не толкает.
	await _stand(TUBE + 2)
	var y1: float = player.global_position.y
	hold(KEY_D)
	await wait(0.6)
	release(KEY_D)
	ok("без прыжка стена вверх не толкает", player.global_position.y > y1 - 2.0 and player.wall_bounces > w0 + took)
	await wait(0.5)
	ok("в трубе без клавиш котик не дрожит между стенками", player.on_ground and absf(player.vel.x) < 1.0)
	player.invuln = 1.0e9


func _ceiling() -> void:
	await _stand(ROOM + 1)
	player.last_ceil_bounce = 0.0
	hold(KEY_SPACE)
	await wait(0.08)
	release(KEY_SPACE)
	var hit: bool = await wait_until(func() -> bool: return player.last_ceil_bounce > 0.0, 1.5)
	# Голова до потолка — 26 px пути вверх: v² = v₀² − 2g·26; кадр удара — чуть позже и медленнее.
	var up: float = sqrt(Player.JUMP_VELOCITY * Player.JUMP_VELOCITY - 2.0 * Player.GRAVITY * (3.0 * TILE - Player.SIZE.y))
	var want: float = up * Balance.RUBBER_CEIL_K
	ok("резиновый потолок отбивает вниз", hit and player.last_ceil_bounce <= want + 1.0 and player.last_ceil_bounce > want - 24.0,
			"вниз %.0f px/с, ждали до %.0f" % [player.last_ceil_bounce, want])
	await wait_until(func() -> bool: return player.on_ground, 2.0)


# ------------------------------------------------------------------ ПРЕДМЕТ, НИНДЗЯ, ЗВЁЗДОЧКА

func _things() -> void:
	# Герой далеко: предмет к нему не тянется, ниндзя не мешает.
	await _stand(ROOM + 1)
	var on_rubber: ItemEntity = ItemEntity.drop(IDs.I.STONE, 1, Vector2(_cx(PAD_1 + 1), top - 5.0 * TILE))
	var on_stone: ItemEntity = ItemEntity.drop(IDs.I.STONE, 1, Vector2(_cx(STONE_PAD + 1), top - 5.0 * TILE))
	on_rubber.vel = Vector2.ZERO
	on_stone.vel = Vector2.ZERO
	var lay: bool = await wait_until(func() -> bool: return on_rubber.grounded and on_stone.grounded, 8.0)
	ok("предмет на резине подпрыгивает и ложится, на камне — лежит сразу", lay and on_rubber.bounces >= 2 and on_stone.bounces == 0
			and World.rubber_touch(on_rubber.global_position, ItemEntity.BODY, Vector2i(0, 1)),
			"отскоков: резина %d, камень %d" % [on_rubber.bounces, on_stone.bounces])
	on_rubber.queue_free()
	on_stone.queue_free()
	# Ниндзя живут только ночью: днём уходят в дым.
	Game.time_of_day = Balance.NIGHT_START + 0.02
	# Широкий батут: ниндзя уже в воздухе бежит к герою и с узкого слетел бы мимо.
	for x in range(bx + LANE + 1, bx + LANE + 11):
		World.set_tile(x, P, IDs.T.RUBBER)
	var ninja: NinjaCat = NinjaCat.create(Vector2.ZERO, 7)
	ninja.position = Vector2(_cx(LANE + 3), top - 5.0 * TILE)
	World.add_world_node(ninja)
	var tossed: bool = await wait_until(func() -> bool: return is_instance_valid(ninja) and ninja.bounces >= 1, 4.0)
	ok("котик-ниндзя на резине подпрыгивает", tossed, "отскоков %d" % (ninja.bounces if is_instance_valid(ninja) else -1))
	if is_instance_valid(ninja):
		ninja.queue_free()
	for x in range(bx + LANE + 1, bx + LANE + 11):
		World.set_tile(x, P, IDs.T.STONE)
	Game.time_of_day = 0.3
	await wait(0.1)


func _star() -> void:
	await _stand(ROOM + 1)
	# Вдоль коридора: в резиновую стену справа, от неё — в каменную слева.
	var y: float = top - 2.0 * TILE - 8.0
	var star: Shuriken = Shuriken.create(Vector2(_cx(LANE + 6), y), Vector2(Balance.SHURIKEN_SPEED, 0.0), null)
	World.add_world_node(star)
	var back: bool = await wait_until(func() -> bool: return is_instance_valid(star) and star.bounces >= 1, 3.0)
	ok("звёздочка от резины отскакивает золотой и летит обратно", back and star.reflected and star.vel.x < 0.0
			and star.stuck <= 0.0, "отскоков %d, скорость %s" % [star.bounces if is_instance_valid(star) else -1,
			str(star.vel) if is_instance_valid(star) else "нет"])
	# Воткнувшись, звёздочка становится предметом (её можно забрать — сценарий ninja_star),
	# а сама исчезает: следим по номеру узла, а не по ссылке.
	var sid: int = star.get_instance_id()
	var pins0: int = ItemEntity.pinned_count()
	var stuck: bool = await wait_until(func() -> bool: return not is_instance_id_valid(sid), 4.0)
	ok("а в камень втыкается — и торчит в нём предметом", stuck and ItemEntity.pinned_count() == pins0 + 1,
			"торчит %d" % ItemEntity.pinned_count())
