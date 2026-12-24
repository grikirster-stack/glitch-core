extends ScenarioBase
## Деревьев в мире не меньше нижней границы (World.TREES_MIN, #925). Обычно сакур, яблонь и
## пальм выходит 21–30, но на части сидов рельеф оставляет мало ровной травы — было 16–18:
## меньше плодов, брёвен и лакомств для червя. С «Миром дня» (ADR-023) номер мира — дата, и
## такой мир в неудачный день доставался сразу всем: 14 декабря 2026 года — 16 деревьев.
##  * мир, где деревьев хватает, генератор не трогает: досаженных нет;
##  * бедные миры (сид из задачи и три мира дня) добирают до границы; досаженные деревья —
##    сакуры и яблони на ровной траве, не у лагеря, не на мостовой и не вплотную к другим
##    растениям; стоят в конце списка растений — номера прежних не сдвинулись;
##  * в «Снеге» и грибном лесу граница та же (#1516), а досаженные — ёлочки и грибы, что ближе к
##    лагерю: на сидах от 8919 ёлочек выходило 12–20, и за брёвнами на груз ходили через полмира;
##  * та же сборка второй раз ставит их туда же (мир дня у всех одинаковый);
##  * в мире из сохранения старше этой правки досаженное дерево встаёт, только если его место
##    не застроено; срубленное в новом сохранении остаётся срубленным.

## Сиды, где деревьев было меньше двадцати: из задачи #925 и миры дня 14.12.2026, 19.01.2027,
## 04.02.2027 (было 18, 16, 16 и 18).
const POOR: Array = [1933408769, 20261214, 20270119, 20270204]
const RICH: int = 31337


## Край со своим деревом: [край, дерево, сид].
const OWN: Array = [["snow", "spruce", 8919], ["mushroom", "mushroom", 8919], ["snow", "spruce", 16838]]


func run() -> void:
	var seed0: int = int(World.world_seed)
	var biome0: String = World.biome
	# Раннер сценариев ставит Мурград на траву; игроку мир достаётся таким, каким его строит
	# сид (деревня бывает в небе и в пещере) — меряем его.
	var force0: int = World.village_force
	World.village_force = -1
	regen_world(RICH)
	await wait(0.1)
	ok("мир, где деревьев хватает (%d), не тронут: досаженных нет" % World.fruit_trees(),
			_late().is_empty() and World.fruit_trees() >= World.TREES_MIN, "досажено %d" % _late().size())
	for s in POOR:
		regen_world(int(s))
		await wait(0.1)
		var late: Array = _late()
		var bad: Array = _bad_spots(late)
		ok("сид %d: деревьев %d — не меньше %d; досажено %d: сакуры и яблони на ровной траве, не у лагеря и не вплотную к соседям, в конце списка"
				% [int(s), World.fruit_trees(), World.TREES_MIN, late.size()],
				World.fruit_trees() >= World.TREES_MIN and not late.is_empty() and bad.is_empty() and _late_are_last(late)
				and World.floating_tree_cells().is_empty(), " | ".join(PackedStringArray(bad.slice(0, 4))))
	# Та же сборка — те же места: мир дня у всех котиков один.
	var first: Array = _cells(_late())
	var all_first: Array = World.plant_specs()
	regen_world(int(POOR[POOR.size() - 1]))
	await wait(0.1)
	ok("вторая сборка того же сида ставит досаженные деревья туда же, остальные растения — тоже",
			_cells(_late()) == first and World.plant_specs() == all_first and not first.is_empty(), str(first))
	_old_save()
	_new_save()
	_own_trees()
	World.village_force = force0
	World.biome = biome0
	regen_world(seed0)
	await wait(0.1)
	finish()


func _own_trees() -> void:
	for row in OWN:
		World.biome = String(row[0])
		regen_world(int(row[2]))
		var late: Array = _late()
		var bad: Array = _bad_spots(late, [String(row[1])])
		ok("%s, сид %d: своих деревьев %d — не меньше %d; досажено %d" % [row[0], int(row[2]), World.grove_trees(),
				World.TREES_MIN, late.size()], World.grove_trees() >= World.TREES_MIN and not late.is_empty()
				and bad.is_empty() and _late_are_last(late), " | ".join(PackedStringArray(bad.slice(0, 4))))


## Досаженные деревья мира по порядку списка растений. Яблоня двора у Большого дерева (ADR-012,
## этап Д3а) тоже пришла в генератор позже и стоит последней, но она не из досаженных.
func _late() -> Array:
	var out: Array = []
	for p in World.plants:
		if is_instance_valid(p) and (p as Plant).late and p != World.yard_apple:
			out.append(p)
	return out


## Сколько растений в списке до яблони двора (она — последняя, если есть).
func _before_yard() -> int:
	var n: int = World.plants.size()
	return n - 1 if n > 0 and World.yard_apple != null and World.plants.back() == World.yard_apple else n


func _cells(trees: Array) -> Array:
	var out: Array = []
	for p in trees:
		out.append([String((p as Plant).kind), World.world_to_cell((p as Plant).global_position)])
	return out


## Досаженные стоят в конце списка растений: после первого из них — только они.
func _late_are_last(late: Array) -> bool:
	if late.is_empty():
		return true
	var from: int = World.plants.find(late[0])
	for i in range(from, _before_yard()):
		if not (World.plants[i] as Plant).late:
			return false
	return from == _before_yard() - late.size()


## Что не так с местами досаженных деревьев (пусто — всё так).
func _bad_spots(late: Array, kinds: Array = ["sakura", "apple"]) -> Array:
	var bad: Array = []
	for p in late:
		var tree: Plant = p
		var c: Vector2i = World.world_to_cell(tree.global_position)
		if not (String(tree.kind) in kinds):
			bad.append("%s: вид %s" % [str(c), tree.kind])
		if c.y != World.surface[c.x] or World.get_tile(c.x, c.y) != IDs.T.GRASS:
			bad.append("%s: не трава на поверхности" % str(c))
		if absi(c.x - World.W / 2) <= 26 or World.is_paved(c.x):
			bad.append("%s: у лагеря или на мостовой" % str(c))
		if not World._plant_room(c):
			bad.append("%s: нет места стволу" % str(c))
		for d in range(-2, 3):
			if absi(World.surface[c.x + d] - c.y) > 1:
				bad.append("%s: склон" % str(c))
				break
		for q in World.plants:
			if q == p or not is_instance_valid(q):
				continue
			var gap: int = absi(World.world_to_cell((q as Plant).global_position).x - c.x)
			if gap < World.TREE_MIN_GAP:
				bad.append("%s: до растения %s — %d клеток" % [str(c), (q as Plant).kind, gap])
				break
	return bad


## Мир из сохранения старше правки: в его списке растений досаженных деревьев нет. Они встают,
## где место свободно; место, которое игрок успел застроить, остаётся за ним.
func _old_save() -> void:
	var late: Array = _late()
	if late.size() < 2:
		ok("для проверки старого сохранения в мире есть хотя бы два досаженных дерева", false, "досажено %d" % late.size())
		return
	var old: Array = World.plant_specs().slice(0, World.plants.find(late[0]))
	var built: Vector2i = World.world_to_cell((late[0] as Plant).global_position)
	World.set_tile(built.x, built.y - 1, IDs.T.STONE)
	World.apply_plant_specs(old)
	var grown: int = 0
	for i in range(1, late.size()):
		if (late[i] as Plant).alive:
			grown += 1
	ok("мир из сохранения старше правки: досаженные деревья встают, где место свободно, а на застроенном — нет",
			not (late[0] as Plant).alive and grown == late.size() - 1, "встало %d из %d" % [grown, late.size() - 1])
	World.set_tile(built.x, built.y - 1, IDs.T.AIR)


## Новое сохранение: досаженное дерево — в списке, как любое; срубленное остаётся срубленным.
func _new_save() -> void:
	var late: Array = _late()
	if late.is_empty():
		return
	for p in late:
		(p as Plant).alive = true
	(late[late.size() - 1] as Plant).alive = false
	var specs: Array = World.plant_specs()
	for p in late:
		(p as Plant).alive = true
	World.apply_plant_specs(specs)
	var standing: int = 0
	for p in late:
		if (p as Plant).alive:
			standing += 1
	ok("в новом сохранении досаженное дерево — как любое: срубленное остаётся срубленным, остальные стоят",
			not (late[late.size() - 1] as Plant).alive and standing == late.size() - 1, "стоит %d из %d" % [standing, late.size()])
