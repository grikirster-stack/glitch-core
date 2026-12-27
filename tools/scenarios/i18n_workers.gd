extends ScenarioBase
## Язык игры, этап Л1ж (docs/adr/0013-localization.md): рабочие места «Хозяйства» по-английски.
##  * подсказка над хотбаром, строка по E, подпись над головой работника и строка для доски у
##    корзины, тележки, удочки, верстака, пенька, поста сторожа и продавца — во всех состояниях
##    места и работника по-английски, без кириллицы; подсказка влезает в плашку ПК вместе с
##    « · [X] — pick up»;
##  * «работник + что с ним» — шаблоном, связку ставит перевод: «Sooty is sleeping till dawn.»;
##  * клички работников — переводом при показе: разные, латиницей; в месте — прежний номер;
##  * копилка: подсказки, подпись зоны, строки казны; слова по числу — «5 fish», «4 days»;
##  * ответы мест и найма по-английски: котик-ниндзя остался работать, E у корзины, удочка без
##    воды, верстак без рецепта, тележка без сундука, «свободное место слишком далеко»;
##  * заглавная — только первая буква: «Fishing rod», а не «Fishing Rod»;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
## Рабочие места — виды построек с общей частью Workplace. Продавца строит не фабрика, а
## прилавок (Stall: WorkSeller.new()).
const PLACES: Array = ["Basket", "Cart", "Rod", "Bench", "Lumber", "Guard", "Seller"]
## Ширина плашки подсказки на ПК (её же меряет сценарий workers).
const PLATE_W: float = 584.0

var hud: HUD = null
var _bad: PackedStringArray = PackedStringArray()
var _bx: int = 0
var _row: int = 0


func run() -> void:
	hud = UI.hud
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	select_empty_slot()
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	Game.workers_waiting.clear()
	var ru: Dictionary = _lines()
	var sleeper: String = Workers.worker_name(_longest_name())
	ok("по-русски строки мест прежние: «%s», «%s»" % [ru.get("Rod/свободна/подсказка"), ru.get("Basket/SLEEP/строка")],
			String(ru.get("Rod/свободна/подсказка", "")) == "Удочке нужна вода рядом"
			and String(ru.get("Basket/SLEEP/строка", "")) == "%s спит до рассвета." % sleeper
			and String(ru.get("Guard/свободна/подсказка", "")) == "Пост ждёт котика-ниндзя"
			and String(ru.get("Basket/WORK/доска", "")) == "работает")
	Tr.set_language(EN, false)
	_check_lines(ru, _lines())
	_template_and_names()
	_pail()
	await _replies()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки мест те же", back == ru, _diff(ru, back))
	Game.workers_waiting.clear()
	finish()


## Номер самой длинной клички на языке игры: подсказки меряем с ней.
func _longest_name() -> int:
	var longest: int = 0
	for i in Workers.NAMES.size():
		if Workers.worker_name(i).length() > Workers.worker_name(longest).length():
			longest = i
	return longest


## Строки места w в его нынешнем состоянии.
func _take(out: Dictionary, key: String, w: Workplace) -> void:
	out[key + "/подсказка"] = w.logic_hint()
	out[key + "/строка"] = w.status_line()
	out[key + "/над головой"] = w.why_short()
	out[key + "/доска"] = w.state_text()


## Все строки мест: свободное место; работник (самая длинная кличка, счёт 9999) в каждом
## состоянии; стоящий — по каждой причине; удочка с водой и без, верстак с образцом, тележка с
## образцом груза. Ключ — «вид/состояние/что».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	var longest: int = _longest_name()
	for kind in PLACES:
		var w: Workplace = (WorkSeller.new() if kind == "Seller" else MachineBase.create(String(kind))) as Workplace
		out["%s/свободна/подсказка" % kind] = w.logic_hint()
		out["%s/свободна/строка" % kind] = w.status_line()
		w.worker = longest + 1
		w.moved = 9999
		for st in [Workplace.St.WORK, Workplace.St.REST, Workplace.St.SLEEP, Workplace.St.COME]:
			w.state = int(st)
			_take(out, "%s/%s" % [kind, Workplace.St.keys()[int(st)]], w)
		w.state = Workplace.St.IDLE
		for why in Workplace.Why.values():
			w.why = int(why)
			_take(out, "%s/%s" % [kind, Workplace.Why.keys()[int(why)]], w)
		w.free()
	var rod: WorkRod = MachineBase.create("Rod") as WorkRod
	rod.water = Vector2i(1, 0)
	for st in [[0, 0, WorkRod.Cast.IDLE], [12, 0, WorkRod.Cast.IDLE], [12, 1, WorkRod.Cast.IDLE],
			[12, 12, WorkRod.Cast.IDLE], [12, 12, WorkRod.Cast.CAST], [12, 12, WorkRod.Cast.BITE]]:
		rod.fish_cap = int(st[0])
		rod.fish_n = int(st[1])
		rod.cast = int(st[2])
		out["Rod/вода %d-%d-%d/подсказка" % st] = rod.logic_hint()
		out["Rod/вода %d-%d-%d/строка" % st] = rod.status_line()
	rod.free()
	var bench: WorkBench = MachineBase.create("Bench") as WorkBench
	bench.sample = IDs.I.GLASS
	bench.missing = IDs.I.SAND
	out["Bench/образец/подсказка"] = bench.logic_hint()
	out["Bench/образец/строка"] = bench.status_line()
	bench.worker = longest + 1
	bench.moved = 9999
	for st in [[Workplace.St.WORK, Workplace.Why.NONE], [Workplace.St.IDLE, Workplace.Why.NOTHING],
			[Workplace.St.IDLE, Workplace.Why.NO_TARGET]]:
		bench.state = int(st[0])
		bench.why = int(st[1])
		_take(out, "Bench/образец %d-%d" % st, bench)
	bench.free()
	var cart: WorkCart = MachineBase.create("Cart") as WorkCart
	cart.only = IDs.I.COAL
	out["Cart/образец/строка"] = cart.status_line()
	cart.free()
	return out


## По-английски каждая непустая строка — без кириллицы и не та, что по-русски; подсказки
## влезают в плашку ПК вместе с хвостом « · [X] — pick up».
func _check_lines(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	var wide: PackedStringArray = PackedStringArray()
	var tail: String = tr(HUD.HINT_PICKUP_TAIL)
	var hints: int = 0
	for key in en:
		var line: String = String(en[key])
		if line == "":
			if String(ru.get(key, "")) != "":
				_bad.append("%s: пусто" % key)
			continue
		if has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
		if String(key).ends_with("/подсказка"):
			hints += 1
			var full: String = line + tail
			if hud._fit_text(full, UI.FONT["body"], PLATE_W) != full:
				wide.append("«%s»" % full)
	ok("строки мест (%d) — по-английски, без кириллицы" % en.size(), _bad.is_empty() and en.size() >= 300,
			" | ".join(_bad.slice(0, 6)))
	ok("подсказки мест (%d) влезают в плашку ПК вместе с «%s»" % [hints, tail.strip_edges()],
			wide.is_empty() and hints >= 80, " | ".join(wide.slice(0, 4)))


func _template_and_names() -> void:
	var names: Dictionary = {}
	var odd: PackedStringArray = PackedStringArray()
	for i in Workers.NAMES.size():
		var shown: String = Workers.worker_name(i)
		if shown == "" or has_cyrillic(shown) or names.has(shown):
			odd.append("%s → «%s»" % [Workers.NAMES[i], shown])
		names[shown] = true
	ok("клички работников (%d) — по-английски и разные: «%s», «%s»; ключи прежние" % [names.size(),
			Workers.worker_name(0), Workers.worker_name(14)], odd.is_empty() and names.size() == Workers.NAMES.size()
			and Workers.NAMES[0] == "Уголёк" and Workers.worker_name(0) == "Sooty", " | ".join(odd))
	var basket: WorkBasket = MachineBase.create("Basket") as WorkBasket
	basket.worker = 1
	basket.state = Workplace.St.SLEEP
	var sleep: String = basket.status_line()
	basket.state = Workplace.St.IDLE
	basket.why = Workplace.Why.CHEST_FULL
	var full: String = basket.logic_hint()
	var board: String = basket.state_text()
	basket.free()
	ok("работник и что с ним — шаблоном: «%s», «%s», на доске «%s»" % [sleep, full, board],
			sleep == "Sooty is sleeping till dawn." and full == "[E] — Sooty is waiting: the chest is full"
			and board == "waiting: the chest is full")
	ok("заглавная — первая буква: «%s», по-русски «%s»" % [Tr.cap(tr("удочка")), Tr.cap("удочка")],
			Tr.cap(tr("удочка")) == "Fishing rod" and Tr.cap(tr("пост")) == "Guard post" and Tr.cap("удочка") == "Удочка"
			and Tr.cap("") == "")


## Строка без кириллицы — иначе в список провалов.
func _english(what: String, line: String) -> void:
	if line == "" or has_cyrillic(line):
		_bad.append("%s: «%s»" % [what, line])


func _pail() -> void:
	ok("слова по числу: «%s», «%s», «%s», «%s», «%s»" % [FishPail.fishes(1), FishPail.fishes(5), FishPail.shifts(4),
			FishPail.steps_text(12), Fishery.stock_text(8, 12)], FishPail.fishes(1) == "1 fish" and FishPail.fishes(5) == "5 fish"
			and FishPail.shifts(1) == "1 day" and FishPail.shifts(4) == "4 days" and FishPail.steps_text(12) == "12 steps"
			and Fishery.stock_text(8, 12) == "8 of 12 fish")
	_bad = PackedStringArray()
	var pail: FishPail = MachineBase.create("Pail") as FishPail
	pail.cell = Vector2i(2, 2)
	pail.owner_uid = WormPets.uid_of(player) + 7
	for n in [0, Balance.PAIL_CAP - 1, Balance.PAIL_CAP]:
		pail.fish = int(n)
		_english("копилка, рыбок %d" % n, pail.logic_hint())
	_english("подпись зоны", pail.zone_label())
	pail.level = 2
	_english("подпись зоны, уровень 2", pail.zone_label())
	_english("казна", pail.lasts_line(5))
	_english("копилка полна", FishPail.full_text(pail.owner_uid))
	_english("чужая копилка", Tr.shown(pail.pickup_denied_for(player)))
	pail.owner_uid = WormPets.uid_of(player)
	pail.level = 1
	var said: String = pail.grow(player)
	pail.free()
	ok("копилка: подсказки, подпись зоны, казна и «чужая копилка» — по-английски", _bad.is_empty(), " | ".join(_bad))
	ok("«как вырастить копилку» — ключ, показ переводит: «%s»" % tr(said), has_cyrillic(said) and tr(said) != said
			and not has_cyrillic(tr(said)))


# ------------------------------------------------------------------ ОТВЕТЫ

func _place(kind: String, dx: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, Vector2i(_bx + dx, _row), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	return m


## Что сказали в ленту в ответ на action: все строки — без кириллицы.
func _notes_after(what: String, action: Callable) -> void:
	hud.notes.clear()
	action.call()
	if hud.notes.is_empty():
		_bad.append("%s: ленте ничего" % what)
		return
	for n in hud.notes:
		_english(what, String(n.get("text", "")))


func _replies() -> void:
	_bad = PackedStringArray()
	var basket: WorkBasket = _place("Basket", 4) as WorkBasket
	var ninja: NinjaCat = NinjaCat.create(World.cell_to_world(Vector2i(_bx + 6, _row)), 5)
	World.add_world_node(ninja)
	_notes_after("котик-ниндзя расколдован", func() -> void: ninja._free_cat(player))
	# Строка найма целиком: длинную лента делит на части (HUD.note_parts), а рядом — новость о корзине.
	var hired: String = ""
	for n in hud.notes:
		var whole: String = String(n.get("from", ""))
		if basket.worker > 0 and whole.contains(basket.worker_name()):
			hired = whole
	ok("котик-ниндзя остался работать — по-английски: «%s»" % hired, basket.worker > 0
			and hired.begins_with("The ninja kitty remembered his name! %s stayed to work: he gathers fruit at the basket." % basket.worker_name())
			and not has_cyrillic(hired))
	await wait(0.2)
	_notes_after("E у корзины", func() -> void: basket.interact(player))
	var rod: WorkRod = _place("Rod", 8) as WorkRod
	_notes_after("удочка без воды", func() -> void: rod.interact(player))
	var bench: WorkBench = _place("Bench", 10) as WorkBench
	player.inv.add(IDs.I.COAL, 1)
	player.inv.selected = slot_of(IDs.I.COAL)
	_notes_after("верстак: не образец", func() -> void: bench.interact(player))
	select_empty_slot()
	var cart: WorkCart = _place("Cart", 12) as WorkCart
	_notes_after("тележка без сундука", func() -> void: cart.interact(player))
	var far: Vector2 = basket.global_position + Vector2(float((Balance.WORKER_HIRE_CELLS + 20) * World.TILE), 0.0)
	_english("найм: свободное место далеко", Tr.shown(String(Workers.hire(player, far)["text"])))
	ok("ответы мест и найма — по-английски", _bad.is_empty(), " | ".join(_bad.slice(0, 6)))
	for m in [basket, rod, bench, cart]:
		(m as Workplace).worker = 0
		remove_machine((m as Workplace).cell)
	if is_instance_valid(ninja):
		ninja.queue_free()
	Game.workers_waiting.clear()
	await wait(0.1)


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
