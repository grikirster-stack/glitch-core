extends ScenarioBase
## Язык игры, этап Л1к (docs/adr/0013-localization.md): доска «Хозяйства» по-английски.
##  * пустая доска: заголовки и подсказки пяти разделов, строка итога — по-английски;
##  * хозяйство: работник у корзины без сундука, свободная корзина, верстак с образцом без
##    припасов, удочка без воды, копилка, прилавок с покупателем и прогнозом, ящик заказа, нора
##    с червём — заголовки, пометки, строки, счёт и итог доски без кириллицы;
##  * зовы («?») — по-английски, и где зовущий: «nearby», «← 14 steps»;
##  * снова по-русски — та же доска, что в начале. Три сборки идут подряд в одном кадре:
##    хозяйство между ними не меняется.

const EN: String = "en"
## Разделы хозяйства по-английски (почта — с подсказкой: площадки нет).
const TITLES: Array = ["WORKERS", "ORDERS", "FISH BANKS", "STALL", "MAIL", "FISH", "WORMS"]

var _bx: int = 0
var _row: int = 0
var _placed: Array = []


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	clear_input()
	select_empty_slot()
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	Game.farm.clear()
	Game.workers_waiting.clear()
	_empty()
	await _farm()
	var ru: Array = _texts(FarmBoard.build(player))
	Tr.set_language(EN, false)
	var board: Dictionary = FarmBoard.build(player)
	Tr.set_language(Tr.SOURCE, false)
	var back: Array = _texts(FarmBoard.build(player))
	ok("по-русски доска прежняя: разделы «%s»" % ", ".join(_titles(ru)), _titles(ru).has("РАБОТНИКИ") and _titles(ru).has("ЧЕРВИ"))
	_check(board)
	ok("снова по-русски — та же доска", back == ru, "%d → %d строк" % [ru.size(), back.size()])
	_cleanup()
	finish()


## Все строки доски по порядку: [что, текст] — заголовки, пометки, строки, итог, зовы.
func _texts(board: Dictionary) -> Array:
	var out: Array = []
	for s in board["sections"]:
		out.append(["title", String(s["title"])])
		out.append(["note", String(s["note"])])
		for r in s["rows"]:
			out.append(["name", String(r["name"])])
			out.append(["text", FarmBoard.row_text(r)])
			out.append(["num", String(r["num"])])
	for line in board["summary"]:
		out.append(["summary", String(line[0])])
	for c in board["calls"]:
		out.append(["call", "%s: %s · %s" % [String(c["name"]), String(c["text"]), String(c["where"])]])
	return out


func _titles(texts: Array) -> Array:
	var out: Array = []
	for t in texts:
		if String(t[0]) == "title":
			out.append(String(t[1]))
	return out


## Строки с кириллицей ([что, текст]).
func _russian(texts: Array) -> PackedStringArray:
	var bad: PackedStringArray = PackedStringArray()
	for t in texts:
		if has_cyrillic(String(t[1])):
			bad.append("%s: «%s»" % [t[0], t[1]])
	return bad


func _empty() -> void:
	var ru: Dictionary = FarmBoard.build(player)
	Tr.set_language(EN, false)
	var en: Dictionary = FarmBoard.build(player)
	Tr.set_language(Tr.SOURCE, false)
	var texts: Array = _texts(en)
	var bad: PackedStringArray = _russian(texts)
	var hints: int = 0
	for s in en["sections"]:
		if (s["rows"] as Array).size() == 1 and bool(s["rows"][0]["hint"]):
			hints += 1
	ok("пустая доска по-английски: «%s»" % String(en["summary"][0][0]), bool(en["empty"]) and hints == 5 and bad.is_empty()
			and String(en["summary"][0][0]).begins_with("No farm yet.") and _titles(texts) == ["WORKERS", "STALL", "MAIL", "FISH", "WORMS"]
			and String(ru["summary"][0][0]) == FarmBoard.HINT_START, " | ".join(bad))


func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	_placed.append(m)
	return m


## Хозяйство на все разделы доски, кроме почты.
func _farm() -> void:
	var basket: WorkBasket = _place("Basket", 2) as WorkBasket
	basket.hire(player, 0)
	_place("Basket", 12)
	var pail: FishPail = _place("Pail", 4) as FishPail
	pail.fish = 1
	var stall: Stall = _place("Stall", 6) as Stall
	_place("OrderBox", 8)
	var burrow: WormBurrow = _place("WormBurrow", 10) as WormBurrow
	burrow.adopt(player, 2)
	var bench: WorkBench = _place("Bench", 14) as WorkBench
	bench.sample = IDs.I.GLASS
	bench.missing = IDs.I.SAND
	_place("Rod", 16)
	await wait(0.6)
	stall.queue.clear()
	stall._arrive(IDs.I.COAL, 5, 1)
	stall.forecast = [IDs.I.APPLE, IDs.I.COAL]


func _check(board: Dictionary) -> void:
	var texts: Array = _texts(board)
	var bad: PackedStringArray = _russian(texts)
	var titles: Array = _titles(texts)
	var missing: Array = []
	for t in TITLES:
		if not titles.has(t):
			missing.append(t)
	ok("доска хозяйства по-английски: разделы %s, строк %d" % [", ".join(titles), texts.size()], bad.is_empty()
			and missing.is_empty() and texts.size() >= 40, " | ".join(bad.slice(0, 6)) + (" нет разделов %s" % str(missing) if not missing.is_empty() else ""))
	var summary: PackedStringArray = PackedStringArray()
	for line in board["summary"]:
		summary.append(String(line[0]))
	var asks: String = "Your paw is needed: %d" % int(board["asks"])
	ok("итог доски: «%s»" % " / ".join(summary), summary.has(asks) and String(" ".join(summary)).contains("Today: ")
			and String(" ".join(summary)).contains("Yesterday: ") and int(board["asks"]) >= 3)
	var where_bad: PackedStringArray = PackedStringArray()
	var steps: RegEx = RegEx.create_from_string("^[←→↑↓] \\d+ steps?$")
	for c in board["calls"]:
		var where: String = String(c["where"])
		if has_cyrillic(String(c["text"])) or has_cyrillic(String(c["name"])) or (where != "nearby" and steps.search(where) == null):
			where_bad.append("%s: %s · %s" % [c["name"], c["text"], where])
	ok("зовы (%d) — по-английски, где зовущий — «nearby» или «← N steps»" % (board["calls"] as Array).size(),
			where_bad.is_empty() and not (board["calls"] as Array).is_empty(), " | ".join(where_bad.slice(0, 4)))


func _cleanup() -> void:
	for m in _placed:
		if m == null or not is_instance_valid(m):
			continue
		if m is Workplace:
			(m as Workplace).worker = 0
		if m is WormBurrow:
			(m as WormBurrow).has_worm = false
		if m is Stall:
			(m as Stall).queue.clear()
		remove_machine((m as MachineBase).cell)
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.time_of_day = 0.3
