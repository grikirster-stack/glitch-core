extends ScenarioBase
## Молоко у коровки-котика и блинчики (#1216, docs/cats.md «Пекарня»; хотелка детей: «мука из
## пшеницы, молоко, хлеб, яблочный пирог, печенье», «молоко у коровки-котика»).
##  * данные: молоко — питьё (лечит и бодрит), блинчики — еда; блинчики — выпечка печки: мука, яйцо,
##    молоко и уголь, стопка из трёх; молоко в лапе выбирает блинчики; заметки «что это» и «где взять»;
##  * мир: коровки в каждом краю, первые — у лагеря, на траве, в конце списка растений; мир старше
##    коровок получает их только на свободном месте;
##  * коровка: подсказка «[E] — подоить коровку», про «срубить» ни слова; E — молоко в рюкзак,
##    «Собрано: молоко × 1…»; без молока — «ещё не нагуляла»; молоко нагуливается за regrow секунд;
##    не рубится, молоком её не посадить; корзина работника доит тоже;
##  * блинчики в своей печке по лапе и в печи пекарни — сразу; молоко можно выпить.

const P: int = 30
const TILE: float = 16.0
const W: int = 16

var bx: int = 0
var top: float = float(P) * TILE


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_data()
	await _world()
	await _cow()
	_basket()
	_old_world()
	_build()
	await _pancakes()
	_bakery()
	await _drink()
	await _biomes()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	ok("молоко и блинчики — еда: лечат и бодрят, не ставятся", DB.item_food(IDs.I.MILK) > 0.0
			and DB.item_food(IDs.I.PANCAKE) > 0.0 and float(Balance.FATIGUE_FOOD.get(IDs.I.MILK, 0.0)) > 0.0
			and float(Balance.FATIGUE_FOOD.get(IDs.I.PANCAKE, 0.0)) > 0.0 and DB.item_place(IDs.I.MILK) == ""
			and DB.item_place(IDs.I.PANCAKE) == "" and DB.item_name(IDs.I.MILK) == "Молоко"
			and DB.item_name(IDs.I.PANCAKE) == "Блинчики")
	ok("блинчики — пятая выпечка печки: мука, яйцо, молоко и уголь — стопка из %d" % Balance.PANCAKE_OUT,
			Oven.item_of(Oven.PANCAKES) == IDs.I.PANCAKE and Oven.out_of(Oven.PANCAKES) == Balance.PANCAKE_OUT
			and Oven.needs_text("", Oven.PANCAKES) == "мука, яйцо, молоко и уголь" and Oven.bake_for(IDs.I.MILK) == Oven.PANCAKES
			and Oven.bake_for(IDs.I.PANCAKE) == Oven.PANCAKES, Oven.needs_text("", Oven.PANCAKES))
	ok("у молока и блинчиков — «что это» и «где взять»", ItemNotes.about(IDs.I.MILK) != ""
			and ItemNotes.about(IDs.I.PANCAKE) != "" and ItemNotes.how_to_get(IDs.I.MILK).contains("коровку")
			and ItemNotes.how_to_get(IDs.I.PANCAKE).contains("молоком"), ItemNotes.how_to_get(IDs.I.MILK))
	ok("коровка-котик — растение мира: молоко, не рубится, низкая, позднее", Plant.KINDS.has("cow")
			and int(Plant.info("cow")["item"]) == IDs.I.MILK and Plant.is_fixed("cow") and Plant.is_low("cow")
			and Plant.picks_all("cow") and Plant.LATE_KINDS.has("cow") and WorldPack.PLANT_KINDS.has("cow"))


# ------------------------------------------------------------------ МИР

## Рядом с растением p (ближе 4 клеток) — ни одного другого живого.
func _lonely(p: Plant) -> bool:
	for q in World.plants:
		if q == p or not is_instance_valid(q) or not (q as Plant).alive:
			continue
		if (q as Plant).global_position.distance_to(p.global_position) < 4.0 * float(World.TILE):
			return false
	return true


func _cows() -> Array:
	var out: Array = []
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == "cow" and float(p.born) < 0.0 and bool(p.alive):
			out.append(p)
	return out


## Перепись коровок: сколько, сколько у лагеря, все ли на траве под открытым небом и после всех
## прежних растений (поздние виды и деревья, досаженные позже, не в счёт — как у колосков).
func _census() -> Dictionary:
	var mid: int = World.W / 2
	var near: int = 0
	var bad: Array = []
	var first: int = 1 << 30
	var last_other: int = -1
	for i in World.plants.size():
		var k: String = String(World.plants[i].kind)
		if k == "cow":
			first = mini(first, i)
		elif not Plant.LATE_KINDS.has(k) and not bool(World.plants[i].late):
			last_other = i
	var all: Array = _cows()
	for p in all:
		var c: Vector2i = World.world_to_cell(p.global_position)
		# У лагеря — в полосе near или, где в ней нет места, сразу за ней (World.PIE_PLANT_FAR).
		if absi(c.x - mid) <= int(World.COW_PLANTS["near"].y) + World.PIE_PLANT_FAR:
			near += 1
		if World.get_tile(c.x, c.y) != IDs.T.GRASS or World.get_tile(c.x, c.y - 1) != IDs.T.AIR \
				or World.get_tile(c.x, c.y - 2) != IDs.T.AIR or absi(c.x - mid) <= 26:
			bad.append(c)
	return {"n": all.size(), "near": near, "bad": bad, "after": first > last_other}


func _world() -> void:
	var c: Dictionary = _census()
	var want: int = int(World.COW_PLANTS["count"])
	ok("коровок в мире %d, у лагеря есть, стоят на траве под открытым небом" % want, int(c["n"]) == want
			and int(c["near"]) >= 1 and (c["bad"] as Array).is_empty(),
			"всего %d, у лагеря %d, не на месте %s" % [int(c["n"]), int(c["near"]), str(c["bad"])])
	ok("коровки — в списке растений после всех прежних: номера не съехали", bool(c["after"]))
	await wait(0.1)


func _come_to(p: Plant, dx: float = -22.0) -> void:
	release_all()
	player.global_position = p.global_position + Vector2(dx, -12.0)
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(p.reach_point())
	await wait(0.35)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)


func _cow() -> void:
	var all: Array = _cows()
	if all.is_empty():
		ok("для проверки нужна коровка", false)
		return
	# Коровка без соседей: яблоня или колоски рядом забирают E себе — ближайшее растение к
	# котику (сид 4711: у первой коровки яблоня, и плашка звала её потрясти).
	var cow: Plant = all[0]
	for p in all:
		if _lonely(p):
			cow = p
			break
	ok("у новой коровки молоко есть", Game.flora_at(cow.index) == 1 and cow.grown())
	UI.hud.clear_notes()
	await _come_to(cow)
	ok("подсказка у коровки: E — подоить, про «срубить» ни слова", UI.hud.hint_text == "[E] — подоить коровку",
			"«%s»" % UI.hud.hint_text)
	var m0: int = player.inv.count_of(IDs.I.MILK)
	await _press_e()
	ok("E у коровки — молоко в рюкзаке", player.inv.count_of(IDs.I.MILK) == m0 + 1 and Game.flora_at(cow.index) == 0
			and note_has("Собрано: молоко × 1") and note_has("выйдут блинчики"), "молока %d" % player.inv.count_of(IDs.I.MILK))
	select_empty_slot()
	await wait(0.3)
	ok("без молока: коровка ещё не нагуляла", Tr.shown(Game.plant_pick(player, cow.index)).contains("не нагуляла")
			and UI.hud.hint_text == "Коровка-котик: коровка ещё не нагуляла молока", "«%s»" % UI.hud.hint_text)
	Game._tick_flora(float(Plant.info("cow")["regrow"]) + 1.0)
	ok("молоко нагулялось снова", Game.flora_at(cow.index) == 1)
	var said: String = Tr.shown(Game.chop_plant(player, cow.index))
	ok("коровку не рубят: она на месте, молоко тоже", cow.alive and said.contains("не обижают")
			and Game.flora_at(cow.index) == 1, "«%s»" % said)
	ok("молоком коровку не посадить", Game.plant_seed(player, IDs.I.MILK, World.world_to_cell(cow.global_position)
			+ Vector2i(5, -1)) != "")


func _basket() -> void:
	var all: Array = _cows()
	if all.is_empty():
		return
	var cow: Plant = all[0]
	Game._tick_flora(float(Plant.info("cow")["regrow"]) + 1.0)
	var got: Array = Game.plant_take(cow.index)
	ok("корзина работника доит коровку: молоко", int(got[0]) == IDs.I.MILK and int(got[1]) == 1
			and Game.flora_at(cow.index) == 0, str(got))


## Мир старше коровок: в файле их нет — встают только на свободном месте.
func _old_world() -> void:
	var all: Array = _cows()
	if all.size() < 2:
		ok("для проверки старого мира нужны две коровки", false)
		return
	var specs: Array = []
	for s in World.plant_specs():
		if String(s[0]) != "cow":
			specs.append(s)
	var built: Plant = all[0]
	var c2: Vector2i = World.world_to_cell(built.global_position)
	World.set_tile(c2.x, c2.y - 1, IDs.T.STONE)
	World.apply_plant_specs(specs)
	var rest: bool = true
	for p in all:
		if p != built:
			rest = rest and bool(p.alive)
	ok("мир старше коровок: на застроенном месте коровки нет, остальные пасутся", not built.alive and rest)
	World.set_tile(c2.x, c2.y - 1, IDs.T.AIR)
	built.alive = true


# ------------------------------------------------------------------ БЛИНЧИКИ

func _build() -> void:
	bx = World.beacon_cell.x + 30
	if World.village_cell.x >= 0 and absi(World.village_cell.x - (bx + W / 2)) < 90:
		bx = World.beacon_cell.x - 60
	clear_box(Vector2i(bx - 6, 0), W + 13, P + 6)
	for x in range(bx, bx + W + 1):
		World.set_tile(x, P, IDs.T.STONE)


func _cell(col: int) -> Vector2i:
	return Vector2i(bx + col, P - 1)


func _stand(col: int) -> void:
	release_all()
	player.global_position = Vector2(float(bx + col) * TILE + 8.0, top - 11.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _pack(items: Dictionary, hold: int = 0) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	for id in items:
		player.inv.add(int(id), int(items[id]))
	player.inv.changed.emit()
	if hold > 0 and slot_of(hold) >= 0 and slot_of(hold) < player.inv.hotbar_size:
		player.inv.selected = slot_of(hold)
	else:
		select_empty_slot()


func _one_set() -> Dictionary:
	return {IDs.I.FLOUR: Balance.PANCAKE_FLOUR, IDs.I.EGG: Balance.PANCAKE_EGGS, IDs.I.MILK: Balance.PANCAKE_MILK,
			IDs.I.COAL: Balance.PANCAKE_COAL}


func _pancakes() -> void:
	await _stand(4)
	var oven: Oven = put_machine("Oven", _cell(6), 0) as Oven
	if oven == null:
		return
	aim(oven.global_position)
	_pack(_one_set(), IDs.I.MILK)
	await wait(0.3)
	ok("молоко в лапе — подсказка печки про блинчики",
			UI.hud.hint_text == "[E] — блинчики: мука, яйцо, молоко, уголь · [X] — забрать", "«%s»" % UI.hud.hint_text)
	UI.hud.clear_notes()
	await _press_e()
	ok("E — печка печёт блинчики: «Заложено! Блинчики испекутся …»", oven.bake == Oven.PANCAKES and oven.baking
			and oven.in_oven == Oven.PANCAKES and player.inv.count_of(IDs.I.MILK) == 0
			and note_has("Заложено! Блинчики испекутся через %d секунд" % int(Balance.OVEN_BAKE_TIME)), _notes())
	await wait(0.3)
	ok("подсказка: блинчики пекутся", UI.hud.hint_text.begins_with("[E] — заложить ещё. Блинчики пекутся:"),
			"«%s»" % UI.hud.hint_text)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PANCAKE) == Balance.PANCAKE_OUT,
			Balance.OVEN_BAKE_TIME + 4.0)
	ok("испеклась стопка блинчиков — %d штуки — и уже в рюкзаке" % Balance.PANCAKE_OUT, got,
			"блинчиков %d" % player.inv.count_of(IDs.I.PANCAKE))
	# Без молока печка говорит, где его взять.
	_pack({IDs.I.FLOUR: 1, IDs.I.EGG: 1, IDs.I.COAL: 1})
	UI.hud.clear_notes()
	oven.interact(player)
	ok("без молока: «Для блинчиков нужно …», где взять молоко", note_has("Для блинчиков нужно: мука, яйцо, молоко и уголь")
			and note_has("у коровки-котика"), _notes())
	remove_machine(_cell(6))


func _bakery() -> void:
	_pack(_one_set(), IDs.I.MILK)
	var said: String = Tr.shown(HouseInterior.bake(player))
	ok("печь пекарни: молоко в лапе — стопка блинчиков сразу", player.inv.count_of(IDs.I.PANCAKE) == Balance.PANCAKE_OUT
			and player.inv.count_of(IDs.I.MILK) == 0 and said.begins_with("Блинчики готовы!"), said)
	_pack({})


func _drink() -> void:
	await _stand(4)
	_pack({IDs.I.MILK: 1}, IDs.I.MILK)
	player.hp = 50.0
	var fatigue0: float = player.fatigue
	aim(player.global_position + Vector2(60.0, -40.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("ПКМ с молоком — выпил: здоровье прибавилось, усталость не выросла", player.inv.count_of(IDs.I.MILK) == 0
			and player.hp >= 50.0 + DB.item_food(IDs.I.MILK) - 0.01 and player.fatigue <= fatigue0,
			"здоровье %.0f" % player.hp)
	player.hp = player.max_hp()
	_pack({})


## Коровки пасутся в каждом краю.
func _biomes() -> void:
	var seed0: int = World.world_seed
	var rows: Array = []
	var fine: bool = true
	for b in Biomes.ORDER:
		if String(b) == Biomes.MEADOW:
			continue
		make_biome(String(b), seed0)
		await wait(0.1)
		var c: Dictionary = _census()
		rows.append("%s: коровок %d, у лагеря %d, не на месте %s, в конце %s" % [Biomes.name_of(String(b)), int(c["n"]),
				int(c["near"]), str(c["bad"]), str(c["after"])])
		# В Городе котиков у лагеря — мостовые: коровки пасутся на лугах за городом.
		var near_ok: bool = int(c["near"]) >= 1 or String(b) == Biomes.CITY
		fine = fine and int(c["n"]) >= 2 and near_ok and (c["bad"] as Array).is_empty() and bool(c["after"])
	ok("коровки пасутся в каждом краю, на траве, у лагеря (в Городе — за городом)", fine, "; ".join(PackedStringArray(rows)))
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.1)


func _notes() -> String:
	var texts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		texts.append(String(n.get("text", "")))
	return " | ".join(texts)
