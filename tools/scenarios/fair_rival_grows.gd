extends ScenarioBase
## Соперник растёт (#1516): боты достраивают двор, когда их обгоняют. Прогон ярмарки: Снежок
## держался на 15–18 очках за смену, Ириска — около 11, и двор игрока с удочкой и прилавком
## обгонял обоих навсегда.
##  * в начале у Снежка пруд на двенадцать рыб и одна яблоня, у Ириски — три яблони;
##  * игрок впереди одну смену — боты не растут; отстал от Снежка — его счёт сбрасывается;
##  * Ириска позади две смены, но на месте её дерева камень — не сажает и камень не трогает;
##    камень убрали — сажает у корзины дерево и цветочный куст, всем строка, в журнале — «сад
##    больше»; сборщик носит их плоды в её сундук; второй рост — заводная пекарня (fair_rival_bakery);
##  * две закрытые смены подряд впереди — Снежок углубляет пруд (шестнадцать мест) и сажает
##    вторую яблоню; всем участникам строка, в журнале — «пруд больше»;
##  * под чашей что-то лежит — не строит и чужого не трогает, пробует на следующем рассвете;
##  * подкармливает пруд, когда рыбы меньше трёх четвертей; пруд растёт один раз, после загрузки
##    мира — тоже; сад Ириски — тоже один раз;
##  * Снежок растёт и второй раз: ещё две смены впереди — почта и сундук у края настила (на месте
##    почты камень — не строит и камень не трогает); урожай яблонь он сам носит в сундук, уголь
##    покупает из копилки, на пустых яблонях кормит пруд яблоком из сундука; в журнале — «почта»;
##    после загрузки мира — так же; третий рост — световая схема (подробно — fair_rival_scheme), дальше
##    не растёт;
##  * строки о росте влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const GROWN: String = "Снежок не сдаётся: углубил пруд и посадил вторую яблоню — теперь его рыбак ловит больше."

var _uid: int = 0
var _lake: Vector2i = Vector2i.ZERO
var _market: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	if Game.fair.sites.lots.is_empty():
		finish()
		return
	_lake = Game.fair.sites.lots[Fair.ANGLER]
	_market = Game.fair.sites.lots[Fair.MERCHANT]
	ok("у Снежка пруд на двенадцать рыб и одна яблоня", _cap() == 12 and not Game.fair.sites.pond_deep() and _trees() == 1,
			"пруд %d, яблонь %d" % [_cap(), _trees()])
	ok("у Ириски три яблони, сада ещё нет", _trees(Fair.MERCHANT) == 3 and not Game.fair.sites.shop_grown())
	_dawn()
	_shift(true)
	ok("одна смена впереди — боты не растут", not Game.fair.sites.pond_deep() and _behind() == 1
			and not Game.fair.sites.shop_grown(), "подряд %d" % _behind())
	# Ириска приносит 0 очков: по среднему игрок впереди неё и в смену, где сам ни с чем.
	var shelf := _market + Vector2i(int(Fair.Sites.TRADER_GARDEN[0][0]), 0)
	World.set_tile(shelf.x, shelf.y, IDs.T.STONE)
	_shift(false)
	ok("отстал — счёт сбрасывается", not Game.fair.sites.pond_deep() and _behind() == 0, "подряд %d" % _behind())
	ok("Ириска позади две смены, но на месте её дерева камень — не сажает и камень не трогает",
			not Game.fair.sites.shop_grown() and World.get_tile_v(shelf) == IDs.T.STONE and not note_has("Ириска не сдаётся")
			and _behind(Fair.MERCHANT) >= Fair.GROW_AFTER, "подряд %d" % _behind(Fair.MERCHANT))
	World.set_tile(shelf.x, shelf.y, IDs.T.AIR)
	UI.hud.clear_notes()
	_shift(true)
	ok("камень убрали — Ириска посадила у корзины дерево и цветочный куст, это её сад", Game.fair.sites.shop_grown()
			and _trees(Fair.MERCHANT) == 5 and _garden_plant(1) != null and _garden_plant(1).kind == "bush"
			and _behind(Fair.MERCHANT) == 0, "растений %d" % _trees(Fair.MERCHANT))
	ok("участнику сказано, в журнале — «сад больше»", note_has("Ириска не сдаётся") and _board_name_has("сад больше"))
	ok("сборщик носит в сундук Ириски цветы и плоды её нового дерева", await _garden_harvest(), _store_text())
	var block := _lake + Vector2i(6, Fair.Sites.FLOOR + 1)
	World.set_tile(block.x, block.y, IDs.T.STONE)
	UI.hud.clear_notes()
	_shift(true)
	ok("под чашей камень — Снежок не строит и камень не трогает", not Game.fair.sites.pond_deep()
			and World.get_tile_v(block) == IDs.T.STONE and _cap() == 12 and not note_has("Снежок не сдаётся"),
			"подряд %d" % _behind())
	World.set_tile(block.x, block.y, IDs.T.AIR)
	_shift(true)
	ok("две смены подряд впереди — Снежок углубил пруд и посадил вторую яблоню", Game.fair.sites.pond_deep()
			and _cap() == 16 and _trees() == 2 and World.fluid_level(_lake + Vector2i(6, Fair.Sites.FLOOR)) > 0
			and World.get_tile_v(_lake + Vector2i(6, Fair.Sites.FLOOR + 1)) == IDs.T.PLANKS, "пруд %d, яблонь %d" % [_cap(), _trees()])
	ok("участнику сказано, в журнале — «пруд больше»", note_has("Снежок не сдаётся") and _board_name_has("пруд больше"))
	ok("новое дно и вторая яблоня — двор Снежка: копать и рубить их нельзя",
			World.is_protected(_lake + Vector2i(6, Fair.Sites.FLOOR + 1)) and _second_tree_guarded())
	var water: Dictionary = Fishery.body_at(_lake + Fair.Sites.POND)
	water["fish"] = 11.0
	water["fed"] = 0.0
	Game.fair.sites.upkeep()
	ok("подкармливает выросший пруд, когда рыбы меньше двенадцати из шестнадцати", float(water["fed"]) > 0.0)
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("мир с выросшим Снежком загрузился", Save.apply(saved) and Game.fair.sites.pond_deep() and _cap() == 16)
	await _grows_further()
	ok("пруд растёт один раз: дно не опускается дальше", World.get_tile_v(_lake + Vector2i(6, Fair.Sites.FLOOR + 1)) == IDs.T.PLANKS
			and World.get_tile_v(_lake + Vector2i(6, Fair.Sites.FLOOR + 2)) == IDs.T.AIR and _trees() == 2)
	ok("сад Ириски — тоже один раз и после загрузки мира; второй её рост — пекарня", Game.fair.sites.shop_level() == 2
			and _trees(Fair.MERCHANT) == 5, "шаг %d, растений %d" % [Game.fair.sites.shop_level(), _trees(Fair.MERCHANT)])
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in Fair.TRADER_GROWS + Fair.FISHER_GROWS:
			var shown: String = Tr.shown(Tr.word(line))
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строки о росте влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))
	Game.fair.depart(player)
	player.invuln = 0.0
	finish()


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


## Снежок растёт второй раз (#1516): почта с урожаем, который он носит сам.
func _grows_further() -> void:
	var sites = Game.fair.sites
	var pad_cell: Vector2i = _lake + Fair.Sites.FISHER_PAD
	var store_cell: Vector2i = _lake + Fair.Sites.FISHER_STORE
	UI.hud.clear_notes()
	World.set_tile(pad_cell.x, pad_cell.y, IDs.T.STONE)
	_shift(true)
	_shift(true)
	ok("ещё две смены впереди, но на месте почты камень — Снежок не строит и камень не трогает",
			sites.fisher_level() == 1 and World.get_tile_v(pad_cell) == IDs.T.STONE and not note_has("поставил почту")
			and not World.machines.has(store_cell), "шаг %d" % sites.fisher_level())
	World.set_tile(pad_cell.x, pad_cell.y, IDs.T.AIR)
	_shift(true)
	var pad = World.machines.get(pad_cell)
	var store = World.machines.get(store_cell)
	ok("камень убрали — Снежок поставил почту и сундук у края настила", sites.fisher_level() == 2 and pad is MailPad
			and store is Chest and int(pad.owner_uid) == Fair.Sites.FISHER_UID and bool(store.permanent) and bool(pad.permanent)
			and _behind() == 0, "шаг %d" % sites.fisher_level())
	ok("участнику сказано, в журнале — «почта»", note_has("поставил почту") and _board_name_has("почта"))
	ok("почта и сундук — двор Снежка: забрать их нельзя", World.is_protected(pad_cell) and World.is_protected(store_cell))
	if not store is Chest:
		return
	# Урожай: на яблонях Снежка зреют плоды — на рассвете они в сундуке у почты; уголь — из копилки.
	var fruit: int = _fisher_fruit()
	var bank: FishPail = World.machines.get(_lake)
	_ripen(true)
	Stall.chest_take(store, IDs.I.COAL, Stall.chest_count(store, IDs.I.COAL))
	bank.fish = 10
	var fruit_before: int = Stall.chest_count(store, fruit)
	sites.upkeep()
	ok("на рассвете Снежок сам носит урожай яблонь в сундук у почты", Stall.chest_count(store, fruit) > fruit_before
			and _fruit_left() == 0, "в сундуке %d (было %d), на яблонях %d" % [Stall.chest_count(store, fruit), fruit_before, _fruit_left()])
	ok("уголь на старт ракеты покупает из своей копилки", Stall.chest_count(store, IDs.I.COAL) >= Balance.MAIL_FUEL
			and bank.fish == 9, "угля %d, в копилке %d" % [Stall.chest_count(store, IDs.I.COAL), bank.fish])
	var water: Dictionary = Fishery.body_at(_lake + Fair.Sites.POND)
	water["fish"] = 9.0
	water["fed"] = 0.0
	_ripen(false)
	var apples: int = Stall.chest_count(store, fruit)
	sites.upkeep()
	ok("на яблонях пусто — пруд кормится яблоком из сундука", float(water["fed"]) > 0.0
			and Stall.chest_count(store, fruit) == apples - 1, "в сундуке %d (было %d)" % [Stall.chest_count(store, fruit), apples])
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("мир со Снежком с почтой загрузился", Save.apply(saved) and sites.fisher_level() == 2
			and World.machines.get(pad_cell) is MailPad and World.machines.get(store_cell) is Chest)
	_shift(true)
	_shift(true)
	ok("ещё две смены впереди — вторая удочка под световой схемой", sites.fisher_level() == 3)
	var count: int = World.machines.size()
	for i in 3:
		_shift(true)
	ok("дальше Снежок не растёт: новых построек нет", World.machines.size() == count and sites.fisher_level() == 3,
			"построек %d, было %d" % [World.machines.size(), count])


## Плод яблонь Снежка (в другом краю на их месте растёт местное дерево).
func _fisher_fruit() -> int:
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and Game.fair.sites.orchard_at(tree) == Fair.ANGLER:
			return int(Plant.info(tree.kind)["item"])
	return Biomes.local_item(World.biome, IDs.I.APPLE)


## Плоды на яблонях Снежка: full — дозрели все, иначе — ни одного.
func _ripen(full: bool) -> void:
	for i in World.plants.size():
		if is_instance_valid(World.plants[i]) and Game.fair.sites.orchard_at(World.plants[i]) == Fair.ANGLER:
			Game.flora[i] = int(Plant.info(World.plants[i].kind)["max"]) if full else 0


func _fruit_left() -> int:
	var n: int = 0
	for i in World.plants.size():
		if is_instance_valid(World.plants[i]) and Game.fair.sites.orchard_at(World.plants[i]) == Fair.ANGLER:
			n += int(Game.flora[i])
	return n


## Смена: у Снежка пять рыбок и зарплата (18 очков); игрок либо впереди (30 очков), либо ни с чем.
func _shift(ahead: bool) -> void:
	Game.fair.record(Fair.Sites.FISHER_UID, "fish", 5)
	Game.fair.record(Fair.Sites.FISHER_UID, "pay", 1)
	if ahead:
		Game.fair.record(_uid, "fish", 6)
		Game.fair.record(_uid, "stall", 3)
		Game.fair.record(_uid, "pay", 1)
	_dawn()


func _behind(id: int = Fair.ANGLER) -> int:
	for yard in Game.fair.save_state().get("yards", []):
		if int(yard["id"]) == id:
			return int(yard.get("behind", 0))
	return -1


func _cap() -> int:
	return int(Fishery.body_at(_lake + Fair.Sites.POND).get("cap", 0))


func _trees(id: int = Fair.ANGLER) -> int:
	var n: int = 0
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and Game.fair.sites.orchard_at(tree) == id:
			n += 1
	return n


## Растение сада Ириски: k — номер в FairYards.TRADER_GARDEN (0 — дерево, 1 — куст); null — нет.
func _garden_plant(k: int) -> Plant:
	var spot: Vector2i = _market + Vector2i(int(Fair.Sites.TRADER_GARDEN[k][0]), 1)
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and World.world_to_cell(tree.global_position) == spot:
			return tree
	return null


## Сборщик Ириски ходит к растениям — ближние первыми, — пока не потрясёт и новое дерево, и куст, а
## цветы не окажутся в её сундуке (минуты игры за секунды: шаг в секунду, как в neighbor_economy).
func _garden_harvest() -> bool:
	var basket: WorkBasket = World.machines.get(_market + Fair.Sites.BASKET)
	var box: Chest = World.machines.get(_market + Fair.Sites.STORE)
	var tree: Plant = _garden_plant(0)
	var bush: Plant = _garden_plant(1)
	if basket == null or box == null or tree == null or bush == null:
		return false
	var tree_i: int = World.plants.find(tree)
	var bush_i: int = World.plants.find(bush)
	# Плод нового дерева: вишни — или местный плод, если сакура здесь не растёт (тогда он тот же,
	# что у яблонь сада, и о нём скажет только потрясённое дерево).
	var fruit: int = int(Plant.info(tree.kind)["item"])
	var own: bool = fruit != Biomes.local_item(World.biome, IDs.I.APPLE)
	var shook: Dictionary = {}
	for second in 600:
		Game.game_time += 1.0
		Game._tick_flora(1.0)
		basket._process(1.0)
		for i in [tree_i, bush_i]:
			if int(Game.flora[i]) < int(Plant.info(World.plants[i].kind)["max"]):
				shook[i] = true
		if shook.size() == 2 and Stall.chest_count(box, IDs.I.FLOWER) > 0 and (not own or Stall.chest_count(box, fruit) > 0):
			return true
		if second % 30 == 29:
			await wait(0.0)
	return false


func _store_text() -> String:
	var box: Chest = World.machines.get(_market + Fair.Sites.STORE)
	if box == null:
		return "сундука нет"
	var tree: Plant = _garden_plant(0)
	return "дерево %s, цветов %d, вишен %d, яблок %d" % [tree.kind if tree != null else "—", Stall.chest_count(box, IDs.I.FLOWER),
			Stall.chest_count(box, IDs.I.CHERRY), Stall.chest_count(box, Biomes.local_item(World.biome, IDs.I.APPLE))]


func _second_tree_guarded() -> bool:
	for tree in World.plants:
		if is_instance_valid(tree) and tree.alive and World.world_to_cell(tree.global_position) == _lake + Vector2i(Fair.Sites.FISHER_TREES[1], 1):
			return Game.fair.sites.orchard_at(tree) == Fair.ANGLER
	return false


func _board_name_has(part: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["name"]).contains(part):
				return true
	return false
