extends ScenarioBase
## Котёл и секретный рецепт мира (docs/adr/0029-cauldron.md): три дара края — и «Мышиное зелье».
##  * рецепт (Brew): у каждого края своя кладовая даров, у каждого мира — свои три дара из неё;
##    тот же сид — тот же рецепт, разные сиды — разные; счёт верных даров; свой мир сервера;
##  * предметы: котёл — постройка с рецептом, зелье — без рецепта и без лавки, с описанием и шагами;
##  * котёл: чужую вещь не берёт и называет дары края, повтор не берёт, пустой лапой дар
##    возвращается; третий дар — варит Balance.BREW_TIME секунд; не тот набор — дары пропали,
##    сказано, сколько верных, и котёл это помнит; рецепт мира — зелье в рюкзак, мир запомнил
##    рецепт, котёл его показывает;
##  * садовница называет один дар рецепта — один раз, когда котёл уже был в лапах; и говорит,
##    в чьём доме старая книжка с рецептом (этап К4): на полке там второй дар — тому, у кого котёл
##    был в лапах; у других жителей полки обычные, полка есть у каждого, кто может хранить книжку;
##  * сохранение и сеть котла; запись мира помнит, что рецепт найден;
##  * зелье: правая кнопка — герой мышка на Balance.POTION_TIME секунд; бежит быстрее, лапки
##    не работают, урон идёт, второе зелье не пьётся, перед концом рисунок мигает и герою
##    сказано, что он снова котик;
##  * мышку не замечают тень и ниндзя; котика — замечают (контроль);
##  * сохранение героя-мышки и байт формы в пакетах сети;
##  * лаз в одну клетку (этап К2): котик упирается, мышка проходит; срок вышел в лазе —
##    герой остаётся мышкой, тени его уже видят, ему сказано выбраться; сохранение в лазе;
##    выбрался на простор — снова котик, стоит на полу;
##  * книга рецептов (RecipeAlbum): первое зелье в краю — запись в профиле и строка со
##    счётом, второе — без строки; карточки зелья и котла в журнале; мастерская книгу не
##    трогает; все края — книга собрана; хроника мира помнит, что рецепт найден;
##  * жители и мышка: котика садовница встречает стоя, мышку замечает, подбегает и узнаёт.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const HALL_W: int = 30
const HALL_H: int = 8
const BIOMES: Array = ["meadow", "snow", "mushroom", "city", "mountains", "hell"]
## Лаз в одну клетку: над какими клетками пола зала стоит каменный потолок (от левой стены).
const HOLE_FROM: int = 16
const HOLE_TO: int = 20
## В скольких px от садовницы встаёт герой: видно издалека, бежать недолго.
const NEIGHBOR_GAP: float = 44.0

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null
## Что герою сказали после первого зелья и говорили ли про книгу после второго.
var _book_line: String = ""
var _book_again: bool = false


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 34, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	Game.brew_state = 0
	_clear_book()
	_recipe()
	_items()
	await _gifts()
	await _miss()
	await _gardener()
	_recipe_book()
	await _found()
	await _kept()
	await _drink()
	await _paws()
	await _unseen()
	await _fade()
	await _hole()
	await _neighbors()
	_take_all()
	if _pot != null and is_instance_valid(_pot):
		remove_machine(_pot_cell)
	clear_input()
	finish()


# ------------------------------------------------------------------ РЕЦЕПТ

func _recipe() -> void:
	var sizes: PackedStringArray = PackedStringArray()
	var fine: bool = true
	for b in BIOMES:
		var pool: Array = Brew.larder(String(b))
		sizes.append("%s %d" % [b, pool.size()])
		var uniq: Dictionary = {}
		for id in pool:
			uniq[int(id)] = true
			fine = fine and DB.item_defs.has(int(id)) and not DB.item_legacy(int(id))
		fine = fine and uniq.size() == pool.size() and pool.size() >= Brew.LARDER_MIN and pool.size() <= Cauldron.NET_NONE
		for id in [IDs.I.FLOWER, IDs.I.WHEAT, IDs.I.EGG, IDs.I.COAL]:
			fine = fine and pool.has(id)
	ok("у каждого края кладовая не меньше пяти разных даров; цветок, колосок, яйцо и уголь — везде", fine, ", ".join(sizes))
	ok("плоды — местные: на лугу яблоко и вишня, в Снегу шишка, в Грибном лесу гриб",
			Brew.larder("meadow").has(IDs.I.APPLE) and Brew.larder("meadow").has(IDs.I.CHERRY)
			and Brew.larder("snow").has(IDs.I.SEED_SPRUCE) and not Brew.larder("snow").has(IDs.I.CHERRY)
			and Brew.larder("mushroom").has(IDs.I.MUSHROOM) and not Brew.larder("mushroom").has(IDs.I.APPLE))
	var same: bool = true
	var parts_ok: bool = true
	var seen: Dictionary = {}
	for s in range(1, 41):
		var r: Array = Brew.recipe(s, "meadow")
		same = same and r == Brew.recipe(s, "meadow")
		var uniq: Dictionary = {}
		for id in r:
			uniq[int(id)] = true
			parts_ok = parts_ok and Brew.larder("meadow").has(int(id))
		parts_ok = parts_ok and r.size() == Brew.PARTS and uniq.size() == Brew.PARTS
		var key: Array = r.duplicate()
		key.sort()
		seen[str(key)] = true
	ok("рецепт мира — три разных дара из кладовой края; тот же сид — тот же рецепт", same and parts_ok)
	ok("у разных миров рецепты разные: на сорока сидах луга — не меньше десяти из двадцати возможных",
			seen.size() >= 10 and Brew.combos(Brew.larder("meadow").size()) == 20, "разных %d" % seen.size())
	ok("у одного сида в разных краях рецепт свой", Brew.recipe(7, "meadow") != Brew.recipe(7, "snow")
			or Brew.recipe(8, "meadow") != Brew.recipe(8, "snow"))
	var r0: Array = [IDs.I.APPLE, IDs.I.EGG, IDs.I.COAL]
	ok("котёл считает верные дары: 0, 1, 2 и все три; порядок не важен",
			Brew.hits(r0, [IDs.I.FLOWER, IDs.I.WHEAT, IDs.I.CHERRY]) == 0
			and Brew.hits(r0, [IDs.I.FLOWER, IDs.I.EGG, IDs.I.CHERRY]) == 1
			and Brew.hits(r0, [IDs.I.COAL, IDs.I.EGG, IDs.I.CHERRY]) == 2
			and Brew.is_recipe(r0, [IDs.I.COAL, IDs.I.APPLE, IDs.I.EGG])
			and not Brew.is_recipe(r0, [IDs.I.COAL, IDs.I.APPLE]) and Brew.hits(r0, [IDs.I.EGG, IDs.I.EGG]) == 1)
	var own: Array = Brew.larder("meadow", ["palm"])
	ok("свой мир сервера, где растут одни пальмы: кокос и уголь, а до пяти даров кладовая добрана тем, что в земле",
			own.has(IDs.I.COCONUT) and own.has(IDs.I.COAL) and not own.has(IDs.I.FLOWER) and own.size() == Brew.LARDER_MIN,
			str(own))
	ok("рецепт этого мира — из его кладовой", Cauldron.world_recipe().size() == Brew.PARTS
			and Brew.hits(Cauldron.larder(), Cauldron.world_recipe()) == Brew.PARTS, Cauldron.names(Cauldron.world_recipe()))


# ------------------------------------------------------------------ ПРЕДМЕТЫ

func _items() -> void:
	var pot_recipe: Dictionary = {}
	var potion_made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.CAULDRON:
			pot_recipe = r
		if int(r["out"]) == IDs.I.MOUSE_POTION:
			potion_made = true
	ok("котёл — постройка с рецептом лапками: медь и камень", DB.item_place(IDs.I.CAULDRON) == "machine:Cauldron"
			and not pot_recipe.is_empty() and (pot_recipe["in"] as Dictionary).has(IDs.I.COPPER_INGOT)
			and MachineBase.machine_item_id("Cauldron") == IDs.I.CAULDRON, str(pot_recipe.get("in", {})))
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.MOUSE_POTION:
			sold = true
	ok("халявы нет: зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not potion_made and CityShop.deal_of(IDs.I.MOUSE_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.MOUSE_POTION) <= 0.0 and DB.item_place(IDs.I.MOUSE_POTION) == "wave:mouse")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.MOUSE_POTION)
	ok("у зелья есть описание про щели, строка «где взять» про котёл и шаги с числом секунд", ItemNotes.about(IDs.I.MOUSE_POTION).contains("щели")
			and ItemNotes.how_to_get(IDs.I.MOUSE_POTION).contains("котле") and steps.size() >= 3
			and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)), ItemNotes.how_to_get(IDs.I.MOUSE_POTION))
	ok("у котла есть описание и шаги: сколько варит и что значат искорки", ItemNotes.about(IDs.I.CAULDRON) != ""
			and " ".join(ItemNotes.howto(IDs.I.CAULDRON)).contains("%d секунд" % int(Balance.BREW_TIME))
			and " ".join(ItemNotes.howto(IDs.I.CAULDRON)).contains("искорки"))
	ok("мышка быстрее шага котика и медленнее его бега", Player.SPEED * Balance.POTION_SPEED_K > Player.SPEED
			and Player.SPEED * Balance.POTION_SPEED_K < Player.SPRINT_SPEED)


# ------------------------------------------------------------------ ДАРЫ В КОТЁЛ

func _gifts() -> void:
	_take_all()
	_pot_cell = Vector2i(_x0 + 8, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен", _pot != null)
	if _pot == null:
		return
	await _stand(6)
	aim(World.cell_to_world(_pot_cell))
	select_empty_slot()
	await wait(0.3)
	ok("плашка у пустого котла зовёт положить дар", UI.hud.hint_text.contains("Котёл пуст"), UI.hud.hint_text)
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой у пустого котла: из чего он варит и что рецепт — секрет мира",
			note_has("Котёл варит из трёх разных даров") and note_has("секрет этого мира")
			and note_has(Cauldron.names(Cauldron.larder())), _notes())
	# Чужая вещь: доски в котёл не кладут.
	_hand(IDs.I.PLANKS, 2)
	UI.hud.clear_notes()
	await _tap_e()
	ok("чужую вещь котёл не берёт и называет дары края", _pot.pot.is_empty() and player.inv.count_of(IDs.I.PLANKS) == 2
			and note_has("Это в котёл не кладут") and note_has(Cauldron.names(Cauldron.larder())), _notes())
	player.inv.remove_id(IDs.I.PLANKS, 2)
	var wrong: Array = _wrong()
	var first: int = int(wrong[0])
	_hand(first, 3)
	UI.hud.clear_notes()
	await _tap_e()
	ok("E с даром в лапе: один дар ушёл в котёл", _pot.pot == [first] and player.inv.count_of(first) == 2
			and note_has("В котле: %s" % Cauldron.names([first])), "%s | %s" % [str(_pot.pot), _notes()])
	UI.hud.clear_notes()
	await _tap_e()
	ok("тот же дар второй раз котёл не берёт", _pot.pot == [first] and player.inv.count_of(first) == 2
			and note_has("уже есть"), _notes())
	await wait(0.2)
	ok("плашка называет, что в котле", UI.hud.hint_text.contains("В котле: %s" % Cauldron.names([first])), UI.hud.hint_text)
	# Пустой лапой — забрать обратно.
	player.inv.remove_id(first, 2)
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой — последний дар снова в рюкзаке", _pot.pot.is_empty() and player.inv.count_of(first) == 1
			and note_has("снова в рюкзаке"), "%s | %s" % [str(_pot.pot), _notes()])
	ok("работники и раздатчики в котёл не носят", not _pot.input_accepts(first) and _pot.receive_item(first, 1) == 1)
	player.inv.remove_id(first, 1)


# ------------------------------------------------------------------ НЕ ТОТ НАБОР

func _miss() -> void:
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	var wrong: Array = _wrong()
	# Ни одного верного: полная варка, по часам.
	UI.hud.clear_notes()
	await _put_all(wrong)
	ok("третий дар — котёл закипел", _pot.brewing and _pot.pot.size() == Brew.PARTS and note_has("Котёл закипел"), _notes())
	await wait(0.3)
	ok("плашка считает проценты варки", UI.hud.hint_text.contains("Котёл варит"), UI.hud.hint_text)
	UI.hud.clear_notes()
	select_empty_slot()
	await _tap_e()
	ok("пока варит, дар не забрать: котёл говорит, сколько ждать", _pot.pot.size() == Brew.PARTS
			and note_has("Котёл варит. Ещё"), _notes())
	var t0: float = now()
	UI.hud.clear_notes()
	var done: bool = await wait_until(func() -> bool: return not _pot.brewing, Balance.BREW_TIME + 3.0)
	var took: float = now() - t0 + 0.7
	ok("варит столько, сколько в балансе", done and absf(took - Balance.BREW_TIME) < 1.2, "%.1f с" % took)
	ok("не тот набор: зелья нет, дары пропали, сказано — ни одного верного", player.inv.count_of(IDs.I.MOUSE_POTION) == 0
			and _pot.pot.is_empty() and _pot.last_hits == 0 and note_has("ни одного верного")
			and (Game.brew_state & Game.BREW_KNOWN) == 0, "верных %d | %s" % [_pot.last_hits, _notes()])
	for id in wrong:
		ok("дар из неудачной варки не вернулся: %s" % DB.item_name(int(id)), player.inv.count_of(int(id)) == 0)
	await wait(0.3)
	ok("плашка помнит прошлую варку и счёт верных", UI.hud.hint_text.contains("верных 0 из 3"), UI.hud.hint_text)
	# Один верный и два верных — без ожидания.
	UI.hud.clear_notes()
	await _brew_fast([recipe[0], wrong[0], wrong[1]])
	ok("один верный дар из трёх — так и сказано", _pot.last_hits == 1 and note_has("верный один"), _notes())
	UI.hud.clear_notes()
	await _brew_fast([recipe[1], wrong[0], recipe[0]])
	ok("два верных дара из трёх — «почти»", _pot.last_hits == 2 and note_has("верных два")
			and _pot.last == [recipe[1], wrong[0], recipe[0]], _notes())
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл помнит прошлую варку", note_has("Прошлая варка") and note_has("2 из трёх"), _notes())
	ok("котёл варил трижды, зелья не было", _pot.brews == 3 and _pot.potions == 0)


# ------------------------------------------------------------------ САДОВНИЦА

func _gardener() -> void:
	if World.village_npcs.size() <= Village.GARDENER:
		ok("в этом мире есть садовница", false)
		return
	Game.brew_state = 0
	var fresh: Inventory = Inventory.new()
	var plain: String = Game._brew_talk({"inv": fresh})
	ok("кто котла в лапах не держал, тому садовница про зелье не говорит", plain == "" and Game.brew_state == 0)
	player.inv.add(IDs.I.CAULDRON, 1)
	player.inv.remove_id(IDs.I.CAULDRON, 1)
	var say: String = Tr.shown(Game.village_talk(player, Village.GARDENER))
	var first: String = Cauldron.names([Cauldron.world_recipe()[0]])
	ok("садовница называет один дар рецепта этого края", say.contains(first) and say.contains("зелье")
			and (Game.brew_state & Game.BREW_HINT) != 0, say)
	ok("и говорит, в чьём доме старая книжка с рецептом", Cauldron.book_keeper() != ""
			and say.contains("книжке") and say.contains(Cauldron.book_keeper()), say)
	var again: String = Tr.shown(Game.village_talk(player, Village.GARDENER))
	ok("второй раз — обычный разговор: подсказка одна", not again.contains("зелье"), again)
	select_empty_slot()
	UI.hud.clear_notes()
	await _stand(6)
	aim(World.cell_to_world(_pot_cell))
	await wait(0.2)
	await _tap_e()
	ok("подсказку садовницы помнит котёл — и где книжка", note_has("Садовница назвала") and note_has(first)
			and note_has(Cauldron.book_keeper()), _notes())


# ------------------------------------------------------------------ КНИЖКА С РЕЦЕПТОМ (К4)

## Полка в доме жителя owner: [карта дома, вещь «полка»] (полки нет — пустая вещь).
func _shelf_of(owner: int) -> Array:
	var h: VillageHouse = World.house_of(owner)
	if h == null:
		return [null, {}]
	var it: HouseInterior = h.open_interior()
	for x in it.items:
		if String(x["kind"]) == "shelf":
			return [it, x]
	return [it, {}]


func _recipe_book() -> void:
	var owner: int = Brew.book_owner(int(World.world_seed), World.biome)
	var house: VillageHouse = Cauldron.book_house()
	ok("книжка с рецептом — у жителя, а не у садовницы; тот же мир — тот же житель", house != null
			and owner != Village.GARDENER and Brew.BOOK_OWNERS.has(owner)
			and Brew.book_owner(int(World.world_seed), World.biome) == owner, "житель %d" % owner)
	var picked: Dictionary = {}
	for s in range(1, 41):
		picked[Brew.book_owner(s, "meadow")] = true
	ok("в разных мирах книжка у разных жителей: на сорока сидах — у всех пяти", picked.size() == Brew.BOOK_OWNERS.size(),
			str(picked.keys()))
	# Полка есть у каждого, кто может хранить книжку.
	var no_shelf: Array = []
	for o in Brew.BOOK_OWNERS:
		var got: Array = _shelf_of(int(o))
		if got[0] != null and (got[1] as Dictionary).is_empty():
			no_shelf.append(int(o))
		if World.house_of(int(o)) != null:
			World.house_of(int(o)).close_interior()
	ok("полка есть в доме каждого, кто может хранить книжку", no_shelf.is_empty(), str(no_shelf))
	if house == null:
		return
	var second: String = Cauldron.names([Cauldron.world_recipe()[1]])
	var got: Array = _shelf_of(owner)
	var it: HouseInterior = got[0]
	var shelf: Dictionary = got[1]
	var before: String = it.interact(shelf, {"inv": Inventory.new()}) if not shelf.is_empty() else ""
	var read: String = it.interact(shelf, player) if not shelf.is_empty() else ""
	ok("на полке старая книжка: второй дар рецепта — тому, у кого котёл был в лапах; без котла — обычная книжка",
			read.contains(second) and read.contains("Мышиное зелье") and not before.contains("Мышиное зелье")
			and before.begins_with("Книжка"), "%s | %s" % [read, before])
	house.close_interior()
	var other: Array = []
	for o in Brew.BOOK_OWNERS:
		if int(o) == owner:
			continue
		var other_got: Array = _shelf_of(int(o))
		if other_got[0] != null and not (other_got[1] as Dictionary).is_empty() \
				and (other_got[0] as HouseInterior).interact(other_got[1], player).contains("Мышиное зелье"):
			other.append(int(o))
		if World.house_of(int(o)) != null:
			World.house_of(int(o)).close_interior()
	ok("у других жителей на полках обычные книжки", other.is_empty(), str(other))


# ------------------------------------------------------------------ РЕЦЕПТ НАЙДЕН

func _found() -> void:
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	UI.hud.clear_notes()
	# В другом порядке, чем в рецепте: порядок не важен.
	await _brew_fast([recipe[2], recipe[0], recipe[1]])
	ok("три дара рецепта — «Мышиное зелье» в рюкзаке того, кто варил", player.inv.count_of(IDs.I.MOUSE_POTION) == 1
			and _pot.potions == 1 and _pot.last_hits == Brew.PARTS, "зелий %d" % player.inv.count_of(IDs.I.MOUSE_POTION))
	ok("мир запомнил рецепт, и герою сказано, из чего он", (Game.brew_state & Game.BREW_KNOWN) != 0 and _pot.known()
			and note_has("Секретный рецепт края найден"), _notes())
	_book_line = _notes()
	await wait(0.3)
	ok("плашка котла показывает рецепт края", UI.hud.hint_text.contains("Рецепт: %s" % Cauldron.names(recipe)), UI.hud.hint_text)
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("и E пустой лапой — тоже", note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту варится ещё: второе зелье, без слов про находку", player.inv.count_of(IDs.I.MOUSE_POTION) == 2
			and note_has("Готово: «Мышиное зелье»") and not note_has("найден"), _notes())
	_book_again = note_has("В книге рецептов")
	_book()
	var hinted: String = Tr.shown(Game.village_talk(player, Village.GARDENER)) if World.village_npcs.size() > Village.GARDENER else ""
	ok("рецепт найден — садовница про зелье больше не говорит", not hinted.contains("зелье"), hinted)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ КОТЛА

func _kept() -> void:
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	var wrong: Array = _wrong()
	await _put_all([recipe[0], wrong[0]])
	var copy: Cauldron = Cauldron.new()
	copy.load_state(_pot.save_state())
	ok("сохранение котла: дары в нём, прошлая варка и её счёт", copy.pot == _pot.pot and copy.pot.size() == 2
			and copy.last == _pot.last and copy.last_hits == _pot.last_hits and not copy.brewing)
	var net: Cauldron = Cauldron.new()
	var read: int = net.apply_net_state(_pot.net_state())
	ok("сеть котла: дары, прошлая варка, «рецепт найден» и «садовница подсказала» доходят",
			read == MachineBase.NET_BASE_BYTES + Cauldron.NET_TAIL and net.pot == _pot.pot and net.last == _pot.last
			and net.last_hits == _pot.last_hits and net._net_known and net._net_hinted and not net.brewing,
			"прочитано %d, в котле %s" % [read, str(net.pot)])
	var junk: Cauldron = Cauldron.new()
	junk.load_state({"pot": [IDs.I.RAINBOW_CORE, recipe[0], recipe[0], IDs.I.ELYTRA], "brewing": true, "job": 3.0})
	ok("из файла котёл берёт только дары, без повторов; неполный котёл не варит", junk.pot == [recipe[0]] and not junk.brewing)
	copy.free()
	net.free()
	junk.free()
	# Сняли котёл — дары падают рядом.
	var before: int = _lying(int(recipe[0])) + _lying(int(wrong[0]))
	_pot.dismantle()
	await wait(0.3)
	ok("сняли котёл — дары, что в нём лежали, упали рядом", _lying(int(recipe[0])) + _lying(int(wrong[0])) == before + 2
			or player.inv.count_of(int(recipe[0])) + player.inv.count_of(int(wrong[0])) == 2,
			"на земле %d, было %d" % [_lying(int(recipe[0])) + _lying(int(wrong[0])), before])
	_pot = null
	_sweep()
	# Запись мира помнит, что рецепт найден.
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	Game.brew_state = 0
	Save.apply(data)
	await wait(0.3)
	ok("запись мира помнит: рецепт края найден, садовница подсказала",
			Game.brew_state == (Game.BREW_KNOWN | Game.BREW_HINT), "состояние %d" % Game.brew_state)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)


# ------------------------------------------------------------------ ЗЕЛЬЕ

func _drink() -> void:
	_take_all()
	await _stand(6)
	# Шаг котика — для сравнения.
	var cat_speed: float = await _walk_speed()
	await _stand(6)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.MOUSE_POTION, 3)
	player.inv.selected = slot
	await wait(0.2)
	ok("плашка с зельем в лапе: правая кнопка — выпить", UI.hud.hint_text.contains("выпить зелье"), UI.hud.hint_text)
	UI.hud.clear_notes()
	var turns: int = player.mouse_turns
	aim(player.global_position + Vector2(260.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_mouse(), 1.0)
	ok("правая кнопка мыши — и герой мышка, куда бы ни смотрел курсор", became and player.mouse_turns == turns + 1
			and player.is_shaped() and player.unseen() and not player.is_bird())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.MOUSE_POTION) == 2
			and player.mouse_t > Balance.POTION_TIME - 1.0 and player.mouse_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.MOUSE_POTION), player.mouse_t])
	ok("герою сказано, что он мышка", note_has("Ты мышка"), _notes())
	await wait(0.6)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("мышка второе зелье не пьёт: оно цело, срок не начался заново", player.inv.count_of(IDs.I.MOUSE_POTION) == 2
			and player.mouse_t < Balance.POTION_TIME - 0.5, "осталось %.1f с" % player.mouse_t)
	select_empty_slot()
	await wait(0.6)
	ok("плашка считает секунды мышки", UI.hud.hint_text.contains("Ты мышка")
			and UI.hud.hint_text.contains("%d" % ceili(player.mouse_t)), UI.hud.hint_text)
	var mouse_speed: float = await _walk_speed()
	ok("мышка бежит быстрее котика — во столько раз, сколько в балансе",
			absf(mouse_speed / maxf(cat_speed, 1.0) - Balance.POTION_SPEED_K) < 0.06,
			"%.0f против %.0f px/с" % [mouse_speed, cat_speed])
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «мышка» — и в строке состояния, и владельцу; пакеты его доносят",
			int(row["form"]) == Player.FORM_MOUSE and int(own["form"]) == Player.FORM_MOUSE
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_MOUSE
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_MOUSE)
	# Сохранение: записался мышкой — мышкой и загрузился.
	player.mouse_t = 12.0
	var saved: Dictionary = player.save_state()
	player.mouse_over()
	ok("зелье кончилось — котик", not player.is_mouse() and not player.is_shaped())
	player.load_state(saved)
	ok("сохранение: записался мышкой — мышкой и загрузился, с тем же остатком", player.is_mouse()
			and absf(player.mouse_t - 12.0) < 0.1, "осталось %.1f с" % player.mouse_t)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_mouse())


# ------------------------------------------------------------------ ЛАПКИ МАЛЫ

func _paws() -> void:
	await _mouse_at(HALL_W - 2)
	var wall: Vector2i = Vector2i(_x0 + HALL_W, _floor - 1)
	aim(World.cell_to_world(wall))
	select_empty_slot()
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(1.0)
	var dug: float = player.mining_progress
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("мышка не копает: стена цела, полоска копки пуста", World.get_tile_v(wall) == IDs.T.STONE and dug <= 0.0,
			"копка %.2f" % dug)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.PLANKS, 4)
	player.inv.selected = slot
	var free: Vector2i = Vector2i(_x0 + HALL_W - 4, _floor - 1)
	aim(World.cell_to_world(free))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.4)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("мышка не строит: клетка пуста, доски целы", World.get_tile_v(free) == IDs.T.AIR
			and player.inv.count_of(IDs.I.PLANKS) == 4)
	player.inv.slots[slot] = ItemStack.new()
	var chest_cell: Vector2i = Vector2i(_x0 + HALL_W - 6, _floor - 1)
	put_machine("Chest", chest_cell, 0)
	await _mouse_at(HALL_W - 7)
	aim(World.cell_to_world(chest_cell))
	await wait(0.3)
	hold(KEY_E)
	await wait(0.4)
	release(KEY_E)
	ok("мышка сундук не открывает", not UI.blocking() and player.is_mouse())
	remove_machine(chest_cell)
	# Крылья и лыжи мышке не по лапам.
	slot = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.SKIS, 1)
	player.inv.selected = slot
	ok("мышке ни крылья, ни лыжи: планировать и ехать она не может", not player._can_glide() and player.ski_gear() == 0)
	player.inv.slots[slot] = ItemStack.new()
	player.invuln = 0.0
	var hp0: float = player.hp
	player.damage(10.0, Vector2.ZERO, "test")
	ok("урон мышке идёт как котику", is_equal_approx(player.hp, hp0 - 10.0) and player.is_mouse(), "%.1f → %.1f" % [hp0, player.hp])
	player.hp = Player.MAX_HP


# ------------------------------------------------------------------ ТЕНИ НЕ ЗАМЕЧАЮТ

func _unseen() -> void:
	# Контроль: котика двойник за спиной бьёт.
	await _stand(14)
	await _face_right(14)
	player.invuln = 0.0
	var hp0: float = player.hp
	var foe: Phantom = _doppel_behind()
	var hit: bool = await wait_until(func() -> bool: return player.hp < hp0, 5.0)
	ok("котика тень замечает и бьёт (контроль)", foe != null and hit, "hp %.0f → %.0f" % [hp0, player.hp])
	_dismiss(foe)
	ok("ниндзя котика видит", CatMob.nearest_hero(player.global_position, 300.0, true) == player)
	# Мышка: та же тень рядом — ни погони, ни удара.
	await _mouse_at(14)
	await _face_right(14)
	player.mouse_t = Balance.POTION_TIME
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	hp0 = player.hp
	var strikes0: int = Phantom.strikes
	foe = _doppel_behind()
	var chased: bool = false
	var t0: float = now()
	while now() - t0 < 4.0:
		if foe != null and is_instance_valid(foe) and foe.state == Phantom.St.CHASE:
			chased = true
		await wait(0.05)
	ok("мышку тень не замечает: не гонится и не бьёт", foe != null and not chased and is_equal_approx(player.hp, hp0)
			and Phantom.strikes == strikes0, "hp %.0f → %.0f, замахов %d" % [hp0, player.hp, Phantom.strikes - strikes0])
	ok("ниндзя мышку не видит, а кто ищет ближнего героя для слов — находит", CatMob.nearest_hero(player.global_position, 300.0, true) == null
			and CatMob.nearest_hero(player.global_position, 300.0) == player)
	ok("для мира мышка на месте: сигнал под присмотром считается", player.net_targetable())
	# Зелье кончилось — та же тень бьёт снова.
	player.mouse_over()
	hp0 = player.hp
	hit = await wait_until(func() -> bool: return player.hp < hp0, 6.0)
	ok("зелье кончилось — тень снова видит котика", hit, "hp %.0f → %.0f" % [hp0, player.hp])
	_dismiss(foe)
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9


# ------------------------------------------------------------------ ЗЕЛЬЕ КОНЧАЕТСЯ

func _fade() -> void:
	await _mouse_at(10)
	ok("пока до конца далеко, рисунок не мигает", not player.mouse_blinks())
	player.mouse_t = Balance.POTION_WARN + 0.2
	UI.hud.clear_notes()
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_mouse() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.mouse_t <= Balance.POTION_WARN:
			if player.mouse_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр мышка, кадр котик", blinked and steady)
	ok("срок вышел — герой снова котик, и ему об этом сказано", not player.is_mouse() and note_has("снова котик"), _notes())
	player.hp = Player.MAX_HP


# ------------------------------------------------------------------ КНИГА РЕЦЕПТОВ

func _book() -> void:
	var land: String = World.biome
	var n: int = Biomes.ORDER.size()
	ok("первое зелье в краю — запись в книге рецептов: строка со счётом и флажок в профиле", RecipeAlbum.has(land)
			and RecipeAlbum.count() == 1 and Profile.read_flag(RecipeAlbum.SECTION, land)
			and _book_line.contains("В книге рецептов новый край: %s. Собрано 1 из %d." % [RecipeAlbum.land_name(land), n]), _book_line)
	ok("второе зелье в том же краю — без новой строки", not _book_again)
	var journal: JournalPanel = UI.journal
	var lines: Array = journal.recipe_album_lines(IDs.I.MOUSE_POTION)
	# Рецепт своего края — три дара, как их называет котёл (#908): дома его не вспомнить без котла.
	var own: String = "%s — %s" % [RecipeAlbum.land_name(land), Cauldron.names(Cauldron.world_recipe())]
	ok("карточка зелья в журнале: счёт, полоска краёв, рецепт своего края и где зелье ещё не варил", lines.size() == 4
			and String(lines[0][0]) == "КНИГА РЕЦЕПТОВ: 1 ИЗ %d" % n and String(lines[1][3]) == JournalPanel.ROW_RECIPES
			and String(lines[2][0]) == own and String(lines[3][0]).contains("Снег") and String(lines[3][0]).contains("Адский край")
			and not String(lines[3][0]).contains(RecipeAlbum.land_name(land)), str(lines))
	ok("у котла книга тоже есть, у других вещей — нет", journal.recipe_album_lines(IDs.I.CAULDRON).size() == 4
			and journal.recipe_album_lines(IDs.I.STONE).is_empty())
	# Книга одна на все миры, а рецепт у каждого мира свой: край, сваренный в другом мире, свой рецепт
	# здесь не открывает — пока его не нашли, строки с дарами нет.
	var brew0: int = Game.brew_state
	Game.brew_state &= ~Game.BREW_KNOWN
	var hidden: Array = journal.recipe_album_lines(IDs.I.MOUSE_POTION)
	Game.brew_state = brew0
	ok("рецепт этого мира здесь не найден — в книге край отмечен, а его даров нет", hidden.size() == 3
			and not str(hidden).contains(own), str(hidden))
	# Мастерская профиль не трогает; чужой альбом и край не из списка — мимо.
	var snow: int = Biomes.ORDER.find(Biomes.SNOW)
	Game.creative = true
	player.album_granted(NetCodec.ALBUM_RECIPES, snow)
	Game.creative = false
	player.album_granted(NetCodec.ALBUM_RECIPES, 99)
	player.album_granted(77, snow)
	ok("в мастерской книга не пополняется; чужой альбом и несуществующий край — мимо", RecipeAlbum.count() == 1)
	# Остальные края: по зелью в каждом.
	UI.hud.clear_notes()
	for k in Biomes.ORDER.size():
		player.album_granted(NetCodec.ALBUM_RECIPES, k)
	ok("последний край — книга собрана, герою сказано", RecipeAlbum.full() and RecipeAlbum.count() == n
			and note_has("Книга рецептов собрана") and RecipeAlbum.missing() == "", _notes())
	lines = journal.recipe_album_lines(IDs.I.MOUSE_POTION)
	# Рецепты всех краёв по порядку котолёта: свой — по рецепту мира, другие — как их варит здешний
	# котёл из привезённых даров (Cauldron.land_recipe).
	var recipes: Array = []
	for b in RecipeAlbum.lands():
		var gifts: Array = Cauldron.world_recipe() if String(b) == land else Cauldron.land_recipe(String(b))
		recipes.append("%s — %s" % [RecipeAlbum.land_name(String(b)), Cauldron.names(gifts)])
	var shown: Array = []
	for k in range(2, lines.size() - 1):
		shown.append(String(lines[k][0]))
	ok("карточка полной книги: «%d из %d», три дара каждого края и строка о том, что она собрана" % [n, n],
			lines.size() == n + 3 and String(lines[0][0]) == "КНИГА РЕЦЕПТОВ: %d ИЗ %d" % [n, n] and shown == recipes
			and String(lines[lines.size() - 1][0]).contains("Все края"), str(shown))
	RecipeAlbum.forget()
	ok("книга читается из профиля заново", RecipeAlbum.count() == n)
	_clear_book()
	# Хроника мира: кто нашёл рецепт.
	var told: bool = false
	for rec in Chronicle.list:
		for e in (rec as Dictionary).get("ev", []):
			if String(e[0]) == "brew":
				told = " ".join(Chronicle.sentences(rec)).contains("Найден секретный рецепт края")
	ok("хроника мира помнит, что секретный рецепт края найден", told and Chronicle.KINDS.has("brew"))


## Стереть книгу рецептов в профиле этого прогона.
func _clear_book() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(RecipeAlbum.SECTION):
		cfg.erase_section(RecipeAlbum.SECTION)
		Profile.store(cfg, path)
	RecipeAlbum.forget()


# ------------------------------------------------------------------ ЖИТЕЛИ И МЫШКА

func _neighbors() -> void:
	if World.village_npcs.size() <= Village.GARDENER:
		ok("в этом мире есть садовница", false)
		return
	var cat: VillageCat = World.village_npcs[Village.GARDENER] as VillageCat
	# С какой стороны от садовницы ровная улица и есть где встать.
	var side: float = 0.0
	for s in [1.0, -1.0]:
		var at: Vector2 = cat.home + Vector2(float(s) * NEIGHBOR_GAP, -0.5)
		if cat.chaser._span_clear(cat.home.x, at.x) and not World.rect_solid_hero(Rect2(at - Player.SIZE * 0.5, Player.SIZE)):
			side = float(s)
			break
	ok("у садовницы есть ровная улица", side != 0.0)
	if side == 0.0:
		return
	clear_input()
	player.mouse_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = cat.home + Vector2(side * NEIGHBOR_GAP, -0.5)
	player.vel = Vector2.ZERO
	await wait(1.5)
	# Котика житель встречает стоя.
	var runs0: int = cat.mouse_runs
	var x0: float = cat.position.x
	await wait(1.2)
	ok("котика житель встречает стоя: к нему не бежит и про мышку не говорит", cat.mouse_runs == runs0
			and absf(cat.position.x - x0) < 1.0 and not Village.MOUSE_SEEN.has(cat.say_text))
	# Мышка: «Ой, мышка!» — и подбежал.
	var hp0: float = player.hp
	player.mouse_begin()
	var said: bool = await wait_until(func() -> bool: return Village.MOUSE_SEEN.has(cat.say_text), 2.0)
	ok("увидел мышку — говорит об этом и бежит к ней", said and cat.mouse_runs == runs0 + 1, cat.say_text)
	var caught: bool = await wait_until(func() -> bool: return cat.mouse_caught >= 1, 5.0)
	ok("догнал — узнал котика по бубенчику; со своей улицы не ушёл", caught
			and absf(cat.position.x - player.global_position.x) <= VillageCat.MOUSE_TOUCH + 1.0
			and Village.MOUSE_CAUGHT.has(cat.say_text)
			and cat.position.x >= cat.chaser.zone_lo - 1.0 and cat.position.x <= cat.chaser.zone_hi + 1.0,
			"до мышки %.0f px, «%s»" % [absf(cat.position.x - player.global_position.x), cat.say_text])
	ok("мышке от этого ничего не было", is_equal_approx(player.hp, hp0) and player.is_mouse())
	player.mouse_reset()
	await wait(0.4)
	x0 = cat.position.x
	await wait(0.8)
	ok("мышка снова котик — житель за ним не бегает", absf(cat.position.x - x0) < 1.0 and cat.mouse_runs == runs0 + 1)


# ------------------------------------------------------------------ ЛАЗ В ОДНУ КЛЕТКУ

func _hole() -> void:
	# Лаз: каменный потолок над клетками пола — проход высотой ровно в клетку.
	for x in range(_x0 + HOLE_FROM, _x0 + HOLE_TO + 1):
		World.set_tile(x, _floor - 2, IDs.T.STONE)
	var mouth: float = float((_x0 + HOLE_FROM) * World.TILE)
	var far: float = float((_x0 + HOLE_TO + 1) * World.TILE)
	var floor_y: float = float(_floor * World.TILE)
	# Котик упирается.
	await _stand(HOLE_FROM - 3)
	hold(KEY_D)
	await wait(1.2)
	release(KEY_D)
	await wait(0.2)
	ok("котик в лаз в одну клетку не проходит", player.global_position.x + Player.SIZE.x * 0.5 <= mouth + 1.0
			and player.global_position.x > mouth - 2.0 * float(World.TILE), "x %.0f, лаз с %.0f" % [player.global_position.x, mouth])
	# Мышка проходит насквозь.
	await _mouse_at(HOLE_FROM - 3)
	ok("коробка тела у мышки ниже клетки; ступни остались на полу", player.body == Player.MOUSE_SIZE
			and Player.MOUSE_SIZE.y < float(World.TILE) and player.is_small()
			and absf(player.global_position.y + player.body.y * 0.5 - floor_y) < 1.0,
			"ступни %.1f, пол %.1f" % [player.global_position.y + player.body.y * 0.5, floor_y])
	hold(KEY_D)
	var through: bool = await wait_until(func() -> bool: return player.global_position.x > far + 8.0, 4.0)
	release(KEY_D)
	ok("мышка проходит лаз насквозь", through and player.is_mouse(), "x %.0f, лаз до %.0f" % [player.global_position.x, far])
	ok("на просторе котику места хватает", player.cat_fits())
	# Срок вышел в лазе.
	await _mouse_at(HOLE_FROM - 1)
	hold(KEY_D)
	await wait_until(func() -> bool: return player.global_position.x > mouth + 28.0, 3.0)
	release(KEY_D)
	await wait(0.2)
	ok("в лазе котику тесно", not player.cat_fits() and player.global_position.x < far - 20.0, "x %.0f" % player.global_position.x)
	UI.hud.clear_notes()
	player.mouse_t = 0.2
	await wait(0.8)
	ok("срок вышел в лазе: герой остаётся мышкой и ждёт простора, и ему об этом сказано",
			player.is_mouse() and player.mouse_tight and player.mouse_t <= 0.0 and player.body == Player.MOUSE_SIZE
			and note_has("тесно") and not note_has("снова котик"), _notes())
	ok("тени такую мышку уже видят, а лапки по-прежнему не работают", not player.unseen() and player.is_shaped()
			and not player.mouse_blinks() and CatMob.nearest_hero(player.global_position, 300.0, true) == player)
	ok("по сети это своя форма — «мышка без срока», тело малое", player.net_form() == Player.FORM_TIGHT
			and int(player.net_state_row(0)["form"]) == Player.FORM_TIGHT and int(player.net_own(0, 0, false)["form"]) == Player.FORM_TIGHT
			and player.is_small())
	await wait(0.4)
	ok("плашка говорит, что делать", UI.hud.hint_text.contains("тесно"), UI.hud.hint_text)
	# Сохранение в лазе.
	var saved: Dictionary = player.save_state()
	var here: Vector2 = player.global_position
	player.mouse_reset()
	ok("сразу котик — только по слову игры: в записи до зелья мышек нет", not player.is_mouse() and player.body == Player.SIZE)
	player.load_state(saved)
	ok("сохранение: записался мышкой в лазе — там же мышкой и загрузился, не в камне", player.mouse_tight
			and player.body == Player.MOUSE_SIZE and player.global_position.distance_to(here) < 1.0
			and not World.rect_solid_hero(Player.box_of(player)), "сдвиг %.1f px" % player.global_position.distance_to(here))
	player.invuln = 1.0e9
	await wait(0.4)
	# Выбрался — вырос.
	UI.hud.clear_notes()
	hold(KEY_D)
	var grown: bool = await wait_until(func() -> bool: return not player.is_mouse(), 4.0)
	release(KEY_D)
	await wait(0.4)
	ok("выбрался на простор — снова котик, и ему сказано", grown and player.body == Player.SIZE and not player.is_small()
			and player.global_position.x > far - 8.0 and note_has("снова котик"), "x %.0f | %s" % [player.global_position.x, _notes()])
	ok("котик стоит на полу, не в камне", player.on_ground and not World.rect_solid_hero(Player.box_of(player))
			and absf(player.global_position.y + Player.SIZE.y * 0.5 - floor_y) < 1.0,
			"ступни %.1f, пол %.1f" % [player.global_position.y + Player.SIZE.y * 0.5, floor_y])
	for x in range(_x0 + HOLE_FROM, _x0 + HOLE_TO + 1):
		World.set_tile(x, _floor - 2, IDs.T.AIR)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Три дара кладовой этого мира, которых нет в рецепте (в кладовой луга их ровно три).
func _wrong() -> Array:
	var out: Array = []
	for id in Cauldron.larder():
		if not Cauldron.world_recipe().has(id):
			out.append(int(id))
	return out.slice(0, Brew.PARTS)


## Дар id в лапу: n штук в пустую ячейку хотбара.
func _hand(id: int, n: int) -> void:
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


## Короткое нажатие E.
func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


## Положить в котёл дары ids по одному — как игрок: дар в лапу, E.
func _put_all(ids: Array) -> void:
	await _stand(6)
	aim(World.cell_to_world(_pot_cell))
	for id in ids:
		_hand(int(id), 1)
		await wait(0.1)
		await _tap_e()


## Сварить ids, не дожидаясь часов: варка почти готова сразу.
func _brew_fast(ids: Array) -> void:
	await _put_all(ids)
	if _pot.brewing:
		_pot.job = Balance.BREW_TIME - 0.2
	await wait_until(func() -> bool: return not _pot.brewing, 3.0)
	await wait(0.2)


## Скорость шага вправо по полу зала, px/с.
func _walk_speed() -> float:
	hold(KEY_D)
	await wait(0.5)
	var x1: float = player.global_position.x
	var t1: float = now()
	await wait(0.8)
	var speed: float = (player.global_position.x - x1) / (now() - t1)
	release(KEY_D)
	await wait(0.2)
	return speed


## Поставить героя-котика на пол зала в k клетках от левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	clear_input()
	player.mouse_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = _stand_at(_x0 + k, _floor)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _stand_at(x: int, floor_row: int) -> Vector2:
	return Vector2(float(x * World.TILE) + 8.0, float(floor_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)


## Герой — мышка с полным сроком, стоит в k клетках от левой стены.
func _mouse_at(k: int) -> void:
	await _stand(k)
	player.mouse_begin()
	await wait(0.2)


## Шагнуть вправо и вернуться на место: герой смотрит вправо, тень за спиной не замирает.
func _face_right(k: int) -> void:
	hold(KEY_D)
	await wait(0.06)
	release(KEY_D)
	player.global_position = _stand_at(_x0 + k, _floor)
	player.vel = Vector2.ZERO
	await wait(0.3)


func _doppel_behind() -> Phantom:
	return spawn_phantom_at(player.global_position + Vector2(-26.0 * float(player.facing), 0.0), "doppel") as Phantom


func _dismiss(foe: Phantom) -> void:
	if foe != null and is_instance_valid(foe):
		foe.take_damage(100000.0, player.global_position)


## Сколько предмета id лежит на земле.
func _lying(id: int) -> int:
	var found: Array = []
	_collect(get_tree().root, found)
	var n: int = 0
	for e in found:
		if int(e.item_id) == id:
			n += int(e.count)
	return n


## Убрать с земли всё, что на ней лежит.
func _sweep() -> void:
	var found: Array = []
	_collect(get_tree().root, found)
	for e in found:
		e.queue_free()


func _collect(node: Node, out: Array) -> void:
	if node is ItemEntity:
		if not node.is_queued_for_deletion():
			out.append(node)
		return
	for c in node.get_children():
		_collect(c, out)


## Убрать из рюкзака всё, чем пользуется сценарий.
func _take_all() -> void:
	var ids: Array = [IDs.I.MOUSE_POTION, IDs.I.CAULDRON, IDs.I.PLANKS, IDs.I.SKIS]
	ids.append_array(Cauldron.larder())
	for id in ids:
		while player.inv.count_of(int(id)) > 0:
			player.inv.remove_id(int(id), 1)


## Пустой короб из воздуха [x0..x1] × [y0..y1) в каменной рамке, пол — y1.
func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
