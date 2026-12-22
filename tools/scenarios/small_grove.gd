extends ScenarioBase
## Работник трудится, а толку мало — место само говорит, почему (docs/workers.md § 3; docs/economy.md § 7).
##  * с одного-двух деревьев лесоруб не окупает рыбку за смену: строка журнала и E у пенька советуют,
##    сколько деревьев посадить; это не «?»; посадили — совета нет;
##  * сколько деревьев нужно — из вида дерева: ёлочек две, яблонь три, грибов четыре (то же число
##    считает tools/economy_audit.py);
##  * бревно заказано в ящике рядом — рубят не на продажу, совета нет; чужому и свободному месту — тоже;
##  * пенёк достаёт до деревьев корзины — корзина советует отнести его дальше; кустов больше
##    половины, лесоруба нет или пенёк далеко — совета нет;
##  * советы на шести языках влезают в ленту.

const STUMP_DX: int = 6
const CHEST_DX: int = 5
const BASKET_DX: int = 4
const BOX_DX: int = 3
const GROVE: String = "роща мала"
const ORCHARD: String = "рубит лесоруб"

var _base: int = 0
var _row: int = 0
var _bx: int = 0
var _hidden: Array = []
var _planted: Array = []


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_base = stand_in_corridor(1)
	_row = _base - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	Game.farm.clear()
	_hide_wild()
	await wait(0.3)
	_place("Chest", CHEST_DX)
	var stump: WorkLumber = _place("Lumber", STUMP_DX) as WorkLumber
	if stump == null:
		_cleanup()
		finish()
		return
	_grove(stump)
	_kinds(stump)
	_order(stump)
	_orchard(stump)
	_words(stump)
	_cleanup()
	finish()


# ------------------------------------------------------------------ РОЩА

func _grove(stump: WorkLumber) -> void:
	ok("деревьев нет — не «роща мала», а «рядом нет деревьев»", stump.advice() == "" and stump.setup_problem() == "рядом нет деревьев")
	_plant("apple", 9)
	ok("пенёк без работника ничего не советует", not _row_text(stump).to_lower().contains(GROVE) and not _said(stump, GROVE),
			_row_text(stump))
	stump.worker = 4
	stump.moved = 3
	var row: Dictionary = _board_row(stump)
	ok("одна яблоня: журнал советует посадить ещё две", String(row.get("text", "")).to_lower().contains(GROVE)
			and String(row.get("text", "")).ends_with("деревьев: 2"), str(row))
	ok("совет — не затор: значка «?» нет", int(row.get("mark", FarmBoard.Mark.ASK)) != FarmBoard.Mark.ASK, str(row))
	ok("E у пенька говорит то же, строка влезает в ленту", _said(stump, GROVE), " | ".join(PackedStringArray(note_texts())))
	var owner: int = stump.owner_uid
	stump.owner_uid = owner + 1
	ok("чужой пенёк советов не раздаёт", not _said(stump, GROVE), " | ".join(PackedStringArray(note_texts())))
	stump.owner_uid = owner
	_plant("apple", 12)
	ok("две яблони — ещё одну", stump.trees_short() == 1, str(stump.trees_short()))
	# Росток — тоже дерево рощи: посадил — совет сразу гаснет, ждать смену не надо.
	_plant("apple", 0, false)
	ok("посадили третью (ещё росток) — совета нет", stump.advice() == "" and not _row_text(stump).to_lower().contains(GROVE)
			and not _said(stump, GROVE), _row_text(stump))
	_clear()


## Сколько деревьев одного вида окупают рыбку: первое число посаженных, на котором совет гаснет.
func _kinds(stump: WorkLumber) -> void:
	for pair in [["spruce", 2], ["apple", 3], ["sakura", 3], ["palm", 3], ["rubber", 3], ["mushroom", 4]]:
		var n: int = 0
		while n < 9:
			_plant(String(pair[0]), n)
			n += 1
			if stump.trees_short() == 0:
				break
		_clear()
		ok("%s: лесоруба окупают %d" % [Plant.info(String(pair[0]))["name"], int(pair[1])], n == int(pair[1]), "вышло %d" % n)


func _order(stump: WorkLumber) -> void:
	_plant("apple", 9)
	var box: OrderBox = _place("OrderBox", BOX_DX) as OrderBox
	var before: bool = stump.advice() != ""
	box.want_id[0] = IDs.I.LOG
	box.want_n[0] = 20
	ok("бревно заказано в ящике рядом — рубят не на продажу, совета нет", before and stump.advice() == "",
			"пустой ящик: %s, заказ: «%s»" % [str(before), Tr.shown(stump.advice())])
	box.want_id[0] = IDs.I.NONE
	box.want_n[0] = 0
	remove_machine(Vector2i(_bx + BOX_DX, _row))
	_clear()


# ------------------------------------------------------------------ САД КОРЗИНЫ

func _orchard(stump: WorkLumber) -> void:
	var basket: WorkBasket = _place("Basket", BASKET_DX) as WorkBasket
	basket.worker = 6
	_plant("apple", 9)
	_plant("sakura", 11)
	var row: Dictionary = _board_row(basket)
	ok("лесоруб рубит сад корзины — журнал советует отнести пенёк", String(row.get("text", "")).contains(ORCHARD)
			and String(row.get("text", "")).contains("дальше %d клеток" % Balance.LUMBER_REACH)
			and int(row.get("mark", FarmBoard.Mark.ASK)) != FarmBoard.Mark.ASK, str(row))
	ok("E у корзины говорит то же, строка влезает в ленту", _said(basket, ORCHARD), " | ".join(PackedStringArray(note_texts())))
	_plant("bush", 1)
	ok("два дерева и куст — совет остаётся", basket.advice() != "")
	_plant("bush", 2)
	_plant("bush", 3)
	ok("кустов больше половины — корзине есть что собирать, совета нет", basket.advice() == "", Tr.shown(basket.advice()))
	_clear()
	_plant("apple", 9)
	stump.worker = 0
	ok("лесоруба нет — сад никто не рубит", basket.advice() == "", Tr.shown(basket.advice()))
	stump.worker = 4
	# Дерево у корзины с той стороны, куда пенёк не достаёт.
	_clear()
	_plant("apple", STUMP_DX - Balance.LUMBER_REACH - 1)
	ok("пенёк дальше %d клеток от дерева — сад цел" % Balance.LUMBER_REACH, basket.advice() == "", Tr.shown(basket.advice()))
	_clear()


# ------------------------------------------------------------------ СЛОВА

func _words(stump: WorkLumber) -> void:
	var basket: WorkBasket = World.machines.get(Vector2i(_bx + BASKET_DX, _row)) as WorkBasket
	_plant("mushroom", 9)
	var bad: PackedStringArray = PackedStringArray()
	for lang in ["ru", "en", "es", "pt", "id", "tr"]:
		Tr.set_language(lang, false)
		for w in [stump, basket]:
			var line: String = Tr.shown(Tr.pack("Совет: %s.", [(w as Workplace).advice()]))
			if not fits_feed(line) or (lang != "ru" and has_cyrillic(line)) or line.contains("%"):
				bad.append("%s: %s" % [lang, line])
	Tr.set_language(Tr.SOURCE, false)
	ok("советы на шести языках переведены и влезают в ленту", bad.is_empty() and stump.advice() != "" and basket.advice() != "",
			" | ".join(bad))


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _board_row(w: Workplace) -> Dictionary:
	for s in FarmBoard.build(player)["sections"]:
		for r in s["rows"]:
			if r.get("cell") == w.cell and (String(r["name"]).ends_with("· " + w.place_name()) or w.worker == 0):
				return r
	return {}


func _row_text(w: Workplace) -> String:
	return String(_board_row(w).get("text", ""))


## E у места: в ленте есть строка с part, и она влезает целиком.
func _said(w: Workplace, part: String) -> bool:
	UI.hud.clear_notes()
	w.interact(player)
	for t in note_texts():
		if String(t).contains(part):
			return fits_feed(String(t))
	return false


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


## Дикие растения у площадки базы в счёт не идут: рощу сценарий сажает сам.
func _hide_wild() -> void:
	Game._ensure_flora()
	for pl in World.plants:
		if is_instance_valid(pl) and bool(pl.alive) and absi(World.world_to_cell(pl.global_position).x - _bx) <= 40:
			pl.alive = false
			_hidden.append(pl)


func _plant(kind: String, dx: int, grown: bool = true) -> void:
	var p: Plant = World.add_planted(kind, _bx + dx, _base, -1.0 if grown else Game.game_time)
	Game._ensure_flora()
	Game.flora[p.index] = 0
	_planted.append(p)


func _clear() -> void:
	for p in _planted:
		if is_instance_valid(p):
			p.alive = false
	_planted.clear()


func _cleanup() -> void:
	_clear()
	for dx in [STUMP_DX, BASKET_DX, BOX_DX, CHEST_DX]:
		var m = World.machines.get(Vector2i(_bx + dx, _row))
		if m is Workplace:
			(m as Workplace).worker = 0
		if m != null:
			remove_machine(Vector2i(_bx + dx, _row))
	for pl in _hidden:
		if is_instance_valid(pl):
			pl.alive = true
	UI.hud.clear_notes()
	Game.workers_waiting.clear()
	Game.farm.clear()
	player.invuln = 0.0
