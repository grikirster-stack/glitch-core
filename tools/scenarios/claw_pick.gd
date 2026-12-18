extends ScenarioBase
## Кирка-коготь (docs/cats.md, «Инструменты и приспособления»). Хотелка детей: «кирка-коготь —
## копает быстрее»; ревизия управления (docs/kids-controls.md): инструменты — самое узнаваемое
## из Minecraft, чего в игре не было.
##  * три ступени — медная, железная, кристальная — множители копки растут (Balance.CLAW_PICKS);
##    описания предметов и шаги «как пользоваться» называют те же числа;
##  * рецепт медной появляется с первым медным слитком; следующую делают из предыдущей —
##    старая кирка уходит в новую, в рюкзаке остаётся одна;
##  * кирку не берут в лапу: она работает из любой ячейки рюкзака; копка железной руды с
##    киркой быстрее ровно во столько раз, сколько записано в балансе; из двух кирок считается
##    лучшая; убрали кирку — копка прежняя;
##  * ступень кирки едет в записи героя по сети (PF2_PICK), марионетка берёт её оттуда;
##  * пока котик копает, кирка у него в лапе: клюв цвета металла, загнут вниз и слева, и
##    справа, между ударами поднят.

## Клетки коридора у базы (от ядра вправо): герой и порода перед ним.
const HERO: int = 10
const ROCK: int = 12
## Порода для замера: железная руда — копается дольше камня, шаг кадра заметен меньше.
const ROCK_TILE: int = IDs.T.IRON_ORE
## Допуск замера, доля: кадр физики — 1/60 с, копка руды — полторы секунды и дольше.
const TOL: float = 0.06

var _bx: int = 0
var _row: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	var base: int = stand_in_corridor(3)
	_row = base - 1
	_bx = World.beacon_cell.x
	_strip_picks()
	await _stand(HERO)
	_tables()
	_recipes()
	_craft_chain()
	await _dig_times()
	_net_bits()
	_picture()
	_cleanup()
	finish()


func _cell(dx: int) -> Vector2i:
	return Vector2i(_bx + dx, _row)


func _stand(dx: int) -> void:
	player.global_position = Vector2(float((_bx + dx) * World.TILE) + 8.0, float((_row + 1) * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.25)


## Убрать из рюкзака все кирки (и забыть, что они там были).
func _strip_picks() -> void:
	for id in Balance.CLAW_PICKS:
		player.inv.remove_id(int(id), player.inv.count_of(int(id)))
		player.inv.seen_items.erase(int(id))


func _recipe(out_id: int) -> Dictionary:
	for r in DB.recipes:
		if int(r["out"]) == out_id:
			return r
	return {}


# ------------------------------------------------------------------ ТАБЛИЦЫ

func _tables() -> void:
	var ids: Array = Balance.CLAW_PICKS.keys()
	var ks: Array = []
	for id in ids:
		ks.append(float(Balance.CLAW_PICKS[id]))
	ok("три ступени кирки-когтя: медная, железная, кристальная", ids == [IDs.I.CLAW_PICK, IDs.I.CLAW_PICK_IRON,
			IDs.I.CLAW_PICK_CRYSTAL], str(ids))
	ok("каждая ступень копает быстрее предыдущей, и все — быстрее лап", ks.size() == 3 and ks[0] > 1.0
			and ks[1] > ks[0] and ks[2] > ks[1], str(ks))
	ok("ступень по предмету и предмет по ступени сходятся; не кирка — ступень 0, множитель 1",
			Balance.pick_tier(IDs.I.CLAW_PICK) == 1 and Balance.pick_tier(IDs.I.CLAW_PICK_CRYSTAL) == 3
			and Balance.pick_tier(IDs.I.STONE) == 0 and Balance.pick_item(2) == IDs.I.CLAW_PICK_IRON
			and Balance.pick_item(0) == IDs.I.NONE and Balance.pick_item(4) == IDs.I.NONE
			and is_equal_approx(Balance.pick_k(0), 1.0) and is_equal_approx(Balance.pick_k(4), 1.0)
			and is_equal_approx(Balance.pick_k(2), ks[1]))
	var loose: Array = []
	for id in ids:
		if DB.item_place(int(id)) != "" or DB.item_max_stack(int(id)) != 1 or not CraftCats.known(int(id)):
			loose.append(DB.item_name(int(id)))
	ok("кирка не ставится, лежит по одной и записана в раздел крафта", loose.is_empty(), str(loose))
	# Слова описаний — по числам баланса: поменяли множитель — поменяй и слово.
	ok("описания называют те же числа, что баланс: на четверть, в полтора раза, почти вдвое",
			is_equal_approx(ks[0], 1.25) == ItemNotes.about(IDs.I.CLAW_PICK).contains("на четверть")
			and is_equal_approx(ks[1], 1.5) == ItemNotes.about(IDs.I.CLAW_PICK_IRON).contains("в полтора раза")
			and (ks[2] >= 1.75 and ks[2] < 2.0) == ItemNotes.about(IDs.I.CLAW_PICK_CRYSTAL).contains("почти вдвое"),
			"%s | %s | %s" % [ItemNotes.about(IDs.I.CLAW_PICK), ItemNotes.about(IDs.I.CLAW_PICK_IRON),
			ItemNotes.about(IDs.I.CLAW_PICK_CRYSTAL)])
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.CLAW_PICK)
	var numbers: String = steps[1] if steps.size() > 1 else ""
	ok("«как пользоваться»: числа ступеней — из баланса, шаги у всех трёх кирок одни",
			steps.size() >= 3 and numbers.contains(ItemNotes.times(ks[0])) and numbers.contains(ItemNotes.times(ks[1]))
			and numbers.contains(ItemNotes.times(ks[2])) and ItemNotes.howto(IDs.I.CLAW_PICK_CRYSTAL) == steps, numbers)
	ok("множитель словами: 1.25 — «1,25», 1.5 — «1,5», 2 — «2»", ItemNotes.times(1.25) == "1,25"
			and ItemNotes.times(1.5) == "1,5" and ItemNotes.times(2.0) == "2", "%s %s %s" % [ItemNotes.times(1.25),
			ItemNotes.times(1.5), ItemNotes.times(2.0)])
	ok("строка первой находки: «Медная кирка — кирка-коготь: лежит в рюкзаке…»",
			ItemNotes.first_line(IDs.I.CLAW_PICK).begins_with("Медная кирка — кирка-коготь: лежит в рюкзаке"),
			ItemNotes.first_line(IDs.I.CLAW_PICK))
	# Имя предмета стоит в подсказках построек («Раздатчик ждёт: … у носика», «делает: …, за
	# смену 99»): длиннее самого длинного прежнего имени оно в плашку не влезает.
	var long_names: Array = []
	for id in ids:
		if DB.item_name(int(id)).length() > DB.item_name(IDs.I.MAIL_PAD).length():
			long_names.append(DB.item_name(int(id)))
	ok("имена кирок не длиннее «Почтовой площадки» — влезают в плашки построек", long_names.is_empty(), str(long_names))


# ------------------------------------------------------------------ РЕЦЕПТЫ

func _recipes() -> void:
	var copper: Dictionary = _recipe(IDs.I.CLAW_PICK)
	var iron: Dictionary = _recipe(IDs.I.CLAW_PICK_IRON)
	var crystal: Dictionary = _recipe(IDs.I.CLAW_PICK_CRYSTAL)
	ok("медная кирка — три медных слитка и два бревна", not copper.is_empty()
			and copper["in"] == {IDs.I.COPPER_INGOT: 3, IDs.I.LOG: 2}, str(copper.get("in", {})))
	ok("железную делают из медной, кристальную — из железной", not iron.is_empty() and not crystal.is_empty()
			and iron["in"] == {IDs.I.CLAW_PICK: 1, IDs.I.IRON_INGOT: 3}
			and crystal["in"] == {IDs.I.CLAW_PICK_IRON: 1, IDs.I.CRYSTAL: 3},
			"%s | %s" % [str(iron.get("in", {})), str(crystal.get("in", {}))])
	if copper.is_empty() or iron.is_empty() or crystal.is_empty():
		return
	# Подбор: строки появляются по мере того, как в рюкзаке бывают входы.
	var seen0: Dictionary = player.inv.seen_items.duplicate()
	for id in [IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT, IDs.I.CRYSTAL, IDs.I.CLAW_PICK, IDs.I.CLAW_PICK_IRON,
			IDs.I.CLAW_PICK_CRYSTAL]:
		player.inv.seen_items.erase(id)
	var hidden: bool = not DB.recipe_unlocked(copper, player) and not DB.recipe_unlocked(iron, player)
	player.inv.seen_items[IDs.I.IRON_INGOT] = true
	player.inv.seen_items[IDs.I.CRYSTAL] = true
	ok("железо и кристаллы сами по себе не открывают улучшения",
			not DB.recipe_unlocked(iron, player) and not DB.recipe_unlocked(crystal, player))
	player.inv.seen_items[IDs.I.COPPER_INGOT] = true
	var with_copper: bool = DB.recipe_unlocked(copper, player) and not DB.recipe_unlocked(iron, player) \
			and not DB.recipe_unlocked(crystal, player)
	player.inv.seen_items[IDs.I.CLAW_PICK] = true
	var with_pick: bool = DB.recipe_unlocked(iron, player) and not DB.recipe_unlocked(crystal, player)
	player.inv.seen_items[IDs.I.CLAW_PICK_IRON] = true
	var with_iron: bool = DB.recipe_unlocked(crystal, player)
	player.inv.seen_items.erase(IDs.I.CLAW_PICK)
	ok("найденную железную кирку можно сделать снова", DB.recipe_unlocked(iron, player))
	player.inv.seen_items = seen0
	ok("без меди строк кирки нет; медный слиток открывает медную кирку", hidden and with_copper,
			"скрыты %s, с медью %s" % [str(hidden), str(with_copper)])
	ok("медная кирка в рюкзаке открывает строку железной, железная — кристальной", with_pick and with_iron,
			"железная %s, кристальная %s" % [str(with_pick), str(with_iron)])
	ok("чего не хватает на железную кирку — подсказка называет рецепт медной",
			ItemNotes.how_to_get(IDs.I.CLAW_PICK).begins_with("сделай лапками")
			and ItemNotes.how_to_get(IDs.I.CLAW_PICK).length() <= ItemNotes.SOURCE_MAX
			and ItemNotes.how_to_get(IDs.I.CLAW_PICK_IRON).length() <= ItemNotes.SOURCE_MAX,
			"%s | %s" % [ItemNotes.how_to_get(IDs.I.CLAW_PICK), ItemNotes.how_to_get(IDs.I.CLAW_PICK_IRON)])


## Сделать рецепт героя, как это делает панель рюкзака у хоста. true — сделан.
func _craft(out_id: int) -> bool:
	var rec: Dictionary = _recipe(out_id)
	if rec.is_empty():
		return false
	var chk: Dictionary = InvOps.craft_check(player, rec)
	if String(chk["code"]) != "ok":
		return false
	InvOps.do_craft(player, rec, chk["near"])
	return true


func _craft_chain() -> void:
	_strip_picks()
	var inv: Inventory = player.inv
	# Стартовый набор (слитки, брёвна) на время убираем: считаем ровно то, что положили сами.
	var kept: Dictionary = {}
	for id in [IDs.I.COPPER_INGOT, IDs.I.IRON_INGOT, IDs.I.CRYSTAL, IDs.I.LOG]:
		kept[id] = inv.count_of(id)
		inv.remove_id(id, int(kept[id]))
	inv.add(IDs.I.COPPER_INGOT, 2)
	inv.add(IDs.I.LOG, 2)
	ok("двух слитков на кирку мало", not _craft(IDs.I.CLAW_PICK) and inv.count_of(IDs.I.CLAW_PICK) == 0
			and inv.count_of(IDs.I.COPPER_INGOT) == 2)
	inv.add(IDs.I.COPPER_INGOT, 1)
	var made: bool = _craft(IDs.I.CLAW_PICK)
	ok("три медных слитка и два бревна — медная кирка-коготь в рюкзаке", made and inv.count_of(IDs.I.CLAW_PICK) == 1
			and inv.count_of(IDs.I.COPPER_INGOT) == 0 and inv.count_of(IDs.I.LOG) == 0,
			"кирок %d, слитков осталось %d, брёвен %d" % [inv.count_of(IDs.I.CLAW_PICK),
			inv.count_of(IDs.I.COPPER_INGOT), inv.count_of(IDs.I.LOG)])
	ok("с медной киркой котик копает быстрее лап", player.pick_tier() == 1
			and is_equal_approx(player.tool_k(), float(Balance.CLAW_PICKS[IDs.I.CLAW_PICK])),
			"ступень %d, ×%.2f" % [player.pick_tier(), player.tool_k()])
	inv.add(IDs.I.IRON_INGOT, 3)
	var up_iron: bool = _craft(IDs.I.CLAW_PICK_IRON)
	ok("медная кирка и три железных слитка — железная; медная ушла в неё", up_iron
			and inv.count_of(IDs.I.CLAW_PICK_IRON) == 1 and inv.count_of(IDs.I.CLAW_PICK) == 0 and player.pick_tier() == 2,
			"железных %d, медных %d" % [inv.count_of(IDs.I.CLAW_PICK_IRON), inv.count_of(IDs.I.CLAW_PICK)])
	inv.add(IDs.I.CRYSTAL, 3)
	var up_crystal: bool = _craft(IDs.I.CLAW_PICK_CRYSTAL)
	ok("железная кирка и три кристалла — кристальная; в рюкзаке одна кирка", up_crystal
			and inv.count_of(IDs.I.CLAW_PICK_CRYSTAL) == 1 and inv.count_of(IDs.I.CLAW_PICK_IRON) == 0
			and player.pick_tier() == 3, "кристальных %d, железных %d" % [inv.count_of(IDs.I.CLAW_PICK_CRYSTAL),
			inv.count_of(IDs.I.CLAW_PICK_IRON)])
	_strip_picks()
	for id in kept:
		inv.remove_id(int(id), inv.count_of(int(id)))
		inv.add(int(id), int(kept[id]))


# ------------------------------------------------------------------ КОПКА

## Сколько игровых секунд герой копает клетку породы перед собой (−1 — не выкопал).
func _dig_time() -> float:
	var c: Vector2i = _cell(ROCK)
	World.set_tile(c.x, c.y, ROCK_TILE)
	await wait(0.3)
	aim(World.cell_to_world(c))
	await wait(0.1)
	var t0: float = now()
	press_mouse(MOUSE_BUTTON_LEFT)
	while World.get_tile_v(c) != IDs.T.AIR and now() - t0 < 8.0:
		await get_tree().physics_frame
	var took: float = now() - t0
	release_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = World.get_tile_v(c) == IDs.T.AIR
	World.set_tile(c.x, c.y, IDs.T.AIR)
	await wait(0.4)
	return took if broke else -1.0


## Положить кирку в последнюю ячейку рюкзака: не в хотбар и не в лапу.
func _pack(id: int, slot_from_end: int = 1) -> void:
	player.inv.slots[player.inv.size - slot_from_end] = ItemStack.new(id, 1)
	player.inv.changed.emit()


func _dig_times() -> void:
	_strip_picks()
	await _stand(HERO)
	player.inv.selected = empty_slot()
	var hard: float = DB.tile_hard(ROCK_TILE)
	var skill: float = player.fatigue_work_k() * Skills.dig_k(player.skills)
	var bare: float = await _dig_time()
	ok("лапами: железная руда копается твёрдость / навык секунд", bare > 0.0
			and absf(bare - hard / skill) <= hard / skill * TOL + 0.05,
			"%.2f с, ждали %.2f с" % [bare, hard / skill])
	if bare <= 0.0:
		return
	var times: Array = []
	for id in Balance.CLAW_PICKS:
		_strip_picks()
		_pack(int(id))
		var k: float = float(Balance.CLAW_PICKS[id])
		var t: float = await _dig_time()
		times.append(t)
		ok("%s в дальней ячейке рюкзака: руда копается в %s раза быстрее" % [DB.item_name(int(id)), ItemNotes.times(k)],
				t > 0.0 and absf(bare / t - k) <= k * TOL, "%.2f с против %.2f с — ×%.2f, ждали ×%.2f" % [t, bare,
				bare / maxf(t, 0.001), k])
	ok("в лапе не кирка: работает она из рюкзака", Balance.pick_tier(player.inv.selected_stack().id) == 0
			and player.inv.selected < player.inv.hotbar_size, DB.item_name(player.inv.selected_stack().id))
	# Две кирки разом: считается лучшая.
	_strip_picks()
	_pack(IDs.I.CLAW_PICK, 1)
	_pack(IDs.I.CLAW_PICK_CRYSTAL, 2)
	var both: float = await _dig_time()
	ok("медная и кристальная в рюкзаке — копает кристальная", player.pick_tier() == 3 and both > 0.0
			and times.size() == 3 and absf(both - float(times[2])) <= float(times[2]) * TOL + 0.03,
			"%.2f с, одна кристальная — %.2f с" % [both, float(times[2]) if times.size() == 3 else -1.0])
	# Кирку убрали — копка прежняя.
	_strip_picks()
	var again: float = await _dig_time()
	ok("кирку убрали из рюкзака — копка снова как лапами", player.pick_tier() == 0 and again > 0.0
			and absf(again - bare) <= bare * TOL + 0.03, "%.2f с, было %.2f с" % [again, bare])
	player.inv.remove_id(DB.tile_drop(ROCK_TILE), player.inv.count_of(DB.tile_drop(ROCK_TILE)))


# ------------------------------------------------------------------ СЕТЬ И РИСУНОК

func _net_bits() -> void:
	_strip_picks()
	var none: int = (int(player.net_state_row(0)["flags2"]) & NetCodec.PF2_PICK_MASK) >> NetCodec.PF2_PICK_SHIFT
	_pack(IDs.I.CLAW_PICK_IRON)
	var row: Dictionary = player.net_state_row(0)
	var iron: int = (int(row["flags2"]) & NetCodec.PF2_PICK_MASK) >> NetCodec.PF2_PICK_SHIFT
	_strip_picks()
	_pack(IDs.I.CLAW_PICK_CRYSTAL)
	var flags2: int = int(player.net_state_row(0)["flags2"])
	var crystal: int = (flags2 & NetCodec.PF2_PICK_MASK) >> NetCodec.PF2_PICK_SHIFT
	ok("ступень кирки едет в записи героя: нет — 0, железная — 2, кристальная — 3", none == 0 and iron == 2
			and crystal == 3, "%d %d %d" % [none, iron, crystal])
	ok("биты кирки не задевают остальные флаги второго байта и влезают в байт",
			(NetCodec.PF2_PICK_MASK & (NetCodec.PF2_GLIDE | NetCodec.PF2_ELYTRA | NetCodec.PF2_BOOST
			| NetCodec.PF2_SLEEP | NetCodec.PF2_TIRED)) == 0 and NetCodec.PF2_PICK_MASK < 256
			and (3 << NetCodec.PF2_PICK_SHIFT) == NetCodec.PF2_PICK_MASK and flags2 < 256)
	# Марионетка: рюкзака у неё нет — ступень из строки STATE.
	_strip_picks()
	var role0: int = player.net_role
	player.net_role = Player.NetRole.PUPPET
	player.net_pick = 2
	var puppet_tier: int = player.pick_tier()
	var puppet_k: float = player.tool_k()
	player.net_pick = 0
	player.net_role = role0
	ok("марионетка берёт ступень из записи, а не из рюкзака", puppet_tier == 2
			and is_equal_approx(puppet_k, float(Balance.CLAW_PICKS[IDs.I.CLAW_PICK_IRON])) and player.pick_tier() == 0,
			"ступень %d, ×%.2f" % [puppet_tier, puppet_k])


## Середина многоугольника рисунка.
func _mid(part: Dictionary) -> Vector2:
	var pts: PackedVector2Array = part["points"]
	var sum: Vector2 = Vector2.ZERO
	for p in pts:
		sum += p
	return sum / float(maxi(pts.size(), 1))


func _picture() -> void:
	var pivot: Vector2 = Vector2(4.0, -2.0)
	var right: Vector2 = pivot + Vector2(40.0, 0.0)
	var left: Vector2 = pivot + Vector2(-40.0, 0.0)
	var beat: float = Player.MINE_BEAT        # на бите клюв смотрит в клетку
	ok("без кирки и без копки в лапе ничего нет", player.pick_marks(pivot, right, beat, 0).is_empty()
			and player.pick_marks(pivot, right, 0.0, 2).is_empty())
	var parts: Array = player.pick_marks(pivot, right, beat, 2)
	var colors: Array = []
	for p in parts:
		colors.append(p["color"])
	ok("копает с железной киркой — в лапе рукоять и клюв цвета железа", parts.size() == Player.PICK_PARTS.size()
			and colors.has(DB.item_color(IDs.I.CLAW_PICK_IRON)) and colors.has(DB.WOOD), "частей %d" % parts.size())
	var crystal_parts: Array = player.pick_marks(pivot, right, beat, 3)
	var crystal_colors: Array = []
	for p in crystal_parts:
		crystal_colors.append(p["color"])
	ok("у кристальной кирки клюв другого цвета", crystal_colors.has(DB.item_color(IDs.I.CLAW_PICK_CRYSTAL))
			and not crystal_colors.has(DB.item_color(IDs.I.CLAW_PICK_IRON)))
	if parts.is_empty():
		return
	# Остриё когтя — последняя часть: ниже лапы и впереди неё, с какой стороны ни копай.
	var tip_r: Vector2 = _mid(parts[parts.size() - 1])
	var parts_l: Array = player.pick_marks(pivot, left, beat, 2)
	var tip_l: Vector2 = _mid(parts_l[parts_l.size() - 1])
	ok("коготь загнут вниз и смотрит в клетку: справа и слева от героя", tip_r.y > pivot.y and tip_r.x > pivot.x
			and tip_l.y > pivot.y and tip_l.x < pivot.x, "справа %s, слева %s, лапа %s" % [str(tip_r), str(tip_l), str(pivot)])
	# Между ударами кирка поднята: клюв выше, чем на бите.
	var head_beat: Vector2 = _mid(parts[2])
	var head_mid: Vector2 = _mid(player.pick_marks(pivot, right, beat * 1.5, 2)[2])
	ok("между ударами кирка поднята — замах в такт лучу", head_mid.y < head_beat.y - 2.0,
			"клюв на бите y=%.1f, между битами y=%.1f" % [head_beat.y, head_mid.y])


func _cleanup() -> void:
	_strip_picks()
	var c: Vector2i = _cell(ROCK)
	World.set_tile(c.x, c.y, IDs.T.AIR)
	clear_input()
