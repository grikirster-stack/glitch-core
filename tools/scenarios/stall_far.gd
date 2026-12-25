extends ScenarioBase
## Прилавок не видит урожая: корзины складывают плоды в ящик, до которого он не достаёт
## (Stall.far_harvest; docs/workers.md). Игра ребёнка 25.12.2026: пятьсот плодов лежали в ящиках за девять
## клеток и дальше, прилавок просил камень, и выручка дня упала с восьми рыбок до трёх.
##  * плодов много и все далеко — прилавок (подсказка и E), корзина (E и журнал) и карточка «Сейчас» говорят об этом;
##  * мало плодов, свои плоды под боком, рядом почта, нужны котолёту, чужая корзина, корзина без работника — молчат;
##  * карточка ведёт снять прилавок и поставить у ящика; поставил — прилавок видит урожай, карточка гаснет;
##  * слова на шести языках влезают.

const SHOP_DX: int = 3
const NEAR_DX: int = 2
const BOX_DX: int = 12
const BASKET_DX: int = 13
const MOVED_DX: int = 8
const FAR: String = "урожай"

var _row: int = 0
var _bx: int = 0
var _uid: int = 0
var _shop: Stall = null
var _near: Chest = null
var _box: Chest = null
var _basket: WorkBasket = null
var _crop: int = IDs.I.NONE


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	var time0: float = Game.game_time
	var day0: int = Game.day_number
	var farm0: Dictionary = Game.farm.duplicate(true)
	var need0: Dictionary = Game.voyage.cargo_need
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.workers_waiting.clear()
	Game.farm.clear()
	_shop = _place("Stall", SHOP_DX) as Stall
	_near = _place("Chest", NEAR_DX) as Chest
	_box = _place("OrderBox", BOX_DX) as Chest
	_basket = _place("Basket", BASKET_DX) as WorkBasket
	await wait(0.6)
	if _shop == null or _near == null or _box == null or _basket == null:
		ok("постройки встали", false)
		finish()
		return
	for g in Farm.goods(World.biome, 1):
		if Stall._is_harvest(int(g[0])):
			_crop = int(g[0])
			break
	ok("прилавок продаёт плоды этого края", _crop != IDs.I.NONE)
	_basket.worker = 6
	Game.voyage.cargo_need = {}   # счёт груза идёт раз в секунды, а дальше кадров нет
	_seen()
	_quiet()
	_words()
	_card()
	_double()
	for dx in [SHOP_DX, NEAR_DX, BOX_DX, BASKET_DX, MOVED_DX]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m is Workplace:
			(m as Workplace).worker = 0
		if m != null:
			remove_machine(Vector2i(_bx + dx, _row))
	Game.farm = farm0
	Game.voyage.cargo_need = need0
	Game.day_number = day0
	Game.game_time = time0
	FarmGoal.reset()
	UI.hud._compute_tracker()
	player.invuln = 0.0
	finish()


func _seen() -> void:
	_fill(_box, _crop, Stall.FAR_HARVEST - 1)
	ok("плодов меньше %d — молчит" % Stall.FAR_HARVEST, _far() == null)
	_fill(_box, _crop, Stall.FAR_HARVEST)
	ok("урожай в ящике за %d клеток — прилавок это знает" % (BOX_DX - SHOP_DX), _far() == _box)
	ok("подсказка у прилавка — сколько клеток до урожая", _shop.logic_hint().contains(FAR)
			and _shop.logic_hint().contains(str(BOX_DX - SHOP_DX)), _shop.logic_hint())
	ok("E у прилавка — что сделать", _said(_shop), " | ".join(PackedStringArray(note_texts())))
	ok("E у корзины — то же", _said(_basket), " | ".join(PackedStringArray(note_texts())))
	var row: Dictionary = _board_row()
	ok("и строка корзины в журнале, без «?»", String(row.get("text", "")).to_lower().contains(FAR)
			and int(row.get("mark", FarmBoard.Mark.ASK)) != FarmBoard.Mark.ASK, str(row))


func _quiet() -> void:
	_fill(_near, _crop, Stall.FAR_NEAR)
	ok("свои плоды под боком — молчит", _far() == null)
	_fill(_near, IDs.I.STONE, 40)
	ok("новичку камня на полке хватает на день — молчит", _far() == null)
	var hearts: int = _shop.hearts
	_shop.hearts = int(Farm.STAR_HEARTS[Stall.FAR_STARS - 1])
	ok("с третьей звезды берут двойную порцию урожая — говорит", _far() == _box)
	_shop.hearts = hearts
	_fill(_near, IDs.I.STONE, 0)
	_basket.worker = 0
	ok("корзина без работника — молчит", _far() == null)
	_basket.worker = 6
	_basket.owner_uid = _uid + 1
	ok("чужая корзина — не его урожай", _far() == null)
	_basket.owner_uid = _uid
	Game.voyage.cargo_need = {_crop: 50}
	ok("плоды ждёт котолёт — это груз, а не товар", _far() == null)
	Game.voyage.cargo_need = {}
	_box.stash = true
	ok("ящик с замочком — запас хозяина", _far() == null)
	_box.stash = false
	var pad: MachineBase = _place("Mail", MOVED_DX)
	ok("рядом почта — это её товар", pad != null and _far() == null)
	remove_machine(Vector2i(_bx + MOVED_DX, _row))
	ok("условия вернулись — снова говорит", _far() == _box)


func _words() -> void:
	var bad: PackedStringArray = []
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var step: Dictionary = FarmGoal._first_step(player, FarmGoal.MOVE_SHOP)
		var advice: String = Tr.shown(Tr.pack("Совет: %s.", [_shop.far_word()]))
		for line: String in [Tr.s(String(step["text"])), Tr.s(String(step["title"])), String(step["detail"]), _shop.logic_hint(), advice]:
			if (lang != "ru" and has_cyrillic(line)) or line.contains("%"):
				bad.append("%s: %s" % [lang, line])
		if not fits_feed(advice):
			bad.append("%s не влезла: %s" % [lang, advice])
	Tr.set_language(Tr.SOURCE, false)
	ok("слова на шести языках, совет влезает в ленту", bad.is_empty(), " | ".join(bad))


func _card() -> void:
	var here: Vector2 = player.global_position
	player.global_position = World.cell_to_world(Vector2i(_bx, World.surface[_bx] - 1))
	FarmGoal.reset()
	ok("сразу карточка не отвлекает", FarmGoal.early(player).is_empty())
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	var step: Dictionary = FarmGoal.early(player)
	ok("через минуту — «Сними прилавок», стрелка на нём", String(step.get("text", "")) == "Сними прилавок"
			and step.get("at") == _shop.global_position, str(step))
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	remove_machine(Vector2i(_bx + SHOP_DX, _row))
	var had: int = player.inv.count_of(IDs.I.STALL)
	if had == 0:
		player.inv.add(IDs.I.STALL, 1)
	step = FarmGoal.early(player)
	ok("снял — «Поставь прилавок у урожая», стрелка на ящике", String(step.get("text", "")) == "Поставь прилавок у урожая"
			and step.get("at") == _box.global_position, str(step))
	Game.game_time += FarmGoal.EARLY_SEC - 5.0
	ok("минута началась заново", not FarmGoal.early(player).is_empty())
	_shop = _place("Stall", MOVED_DX) as Stall
	if had == 0:
		player.inv.remove_id(IDs.I.STALL, 1)
	ok("поставил у ящика — прилавок урожай видит", _shop != null and _shop.goods(_crop) >= Stall.FAR_HARVEST and _far() == null)
	ok("карточка погасла, корзина не советует", FarmGoal.early(player).is_empty() and _basket.advice() == "")
	remove_machine(Vector2i(_bx + MOVED_DX, _row))
	_shop = _place("Stall", SHOP_DX) as Stall
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	FarmGoal.early(player)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	ok("в тот же день больше не зовёт", FarmGoal.early(player).get("title", "") != "Прилавок не видит урожай")
	player.global_position = here


## Кошелёк на две рыбки, а товара мастера нет: берут двойную порцию урожая, цена плода та же.
func _double() -> void:
	var n: int = 0
	for g in Farm.goods(World.biome, 1):
		if int(g[0]) == _crop:
			n = int(g[1])
	var days: int = 40
	var was: int = 0
	var now: int = 0
	var honest: bool = true
	var one: int = 0
	var made: int = 0
	for s in days:
		for o in Farm.make_plan(700 + s, 4, World.biome, {_crop: n * 6}):
			if int(o[0]) == _crop:
				now += int(o[2])
				honest = honest and int(o[1]) == n * int(o[2])
		for o in Farm.make_plan(700 + s, 4, World.biome, {IDs.I.STONE: 80}):
			if int(o[0]) == IDs.I.STONE:
				was += int(o[2])
		for o in Farm.make_plan(700 + s, 4, World.biome, {_crop: n * 3 - 1}):
			one += 1 if int(o[0]) == _crop and int(o[2]) > 1 else 0
		for o in Farm.make_plan(700 + s, 4, World.biome, {_crop: n * 6, IDs.I.MIRROR: 9}):
			made += int(o[2]) if int(o[0]) == IDs.I.MIRROR else 0
	ok("урожай с четвёртой звезды — не меньше трёх рыбок в день, камень — две", now >= days * 3 and was == days * 2, "%d и %d за %d дней" % [now, was, days])
	ok("за плод — та же цена", honest)
	ok("на двойную порцию не хватает — берут одну", one == 0, str(one))
	ok("есть товар мастера — берут его", made >= days * 2, str(made))
	var plain: Array = Farm.make_plan(700, 1, World.biome, {_crop: n * 6})
	ok("новичку — по рыбке, как раньше", plain.all(func(o) -> bool: return int(o[2]) == 1), str(plain))


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _far() -> Chest:
	_shop._far_at = -1.0
	return _shop.far_harvest()


func _fill(chest: Chest, id: int, n: int) -> void:
	for s in chest.slots:
		s.id = IDs.I.NONE
		s.count = 0
		s.garden_crop = 0
	for s in chest.slots:
		if n <= 0:
			return
		var part: int = mini(n, DB.item_max_stack(id))
		s.id = id
		s.count = part
		n -= part


## E у постройки: в ленте есть совет про урожай, и он влезает целиком.
func _said(m: MachineBase) -> bool:
	UI.hud.clear_notes()
	m.interact(player)
	for t in note_texts():
		if String(t).contains(FAR):
			return fits_feed(String(t))
	return false


func _board_row() -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if r.get("cell") == _basket.cell and String(r["name"]).ends_with("· " + _basket.place_name()):
				return r
	return {}


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = _uid
	return m
