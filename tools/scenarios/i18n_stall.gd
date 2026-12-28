extends ScenarioBase
## Язык игры, этап Л1з (docs/adr/0013-localization.md): прилавок, покупатели и прокат по-английски.
##  * подсказка над хотбаром и строка по E у прилавка во всех его состояниях (открыт, ночью,
##    покупатели кончились, хозяин далеко, запасной, ничей; с сундуком и без, ждут хозяина, за
##    прилавком продавец, покупатель просит, товар в рюкзаке) — по-английски, без кириллицы;
##    подсказки влезают в плашку ПК вместе с « · [X] — pick up»;
##  * строка звёзд и серии («Stars 2 of 5, next one in 7 hearts…»), прогноз «Tomorrow they'll
##    want: …, … and …»; заказ — «Coal × 5»; «3 hearts» — форма по числу (раньше «3 heart»);
##  * клички покупателей — переводом, разные; в очереди — номер;
##  * что прилавок говорит хозяину: покупатель пришёл, ушёл без покупки, ждут у прилавка, E;
##  * прокат: подсказки ПК и телефона, вывеска «RENTAL»; отказы проката и предел — ключи, показ
##    переводит;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"
## Ширина плашки подсказки на ПК (её же меряют сценарии workers и stall).
const PLATE_W: float = 584.0

var hud: HUD = null
var _bad: PackedStringArray = PackedStringArray()
var _bx: int = 0
var _row: int = 0
var _uid: int = 0


func run() -> void:
	hud = UI.hud
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.2
	clear_input()
	select_empty_slot()
	_row = stand_in_corridor(1) - 1
	_bx = World.beacon_cell.x
	_uid = WormPets.uid_of(player)
	Game.farm.clear()
	var ru: Dictionary = _lines()
	ok("по-русски строки прилавка и проката прежние: «%s», «%s»" % [ru.get("Stall/NOBODY/подсказка"), ru.get("заказ")],
			String(ru.get("Stall/NOBODY/подсказка", "")) == "Прилавок ничей: сними и поставь заново"
			and String(ru.get("заказ", "")) == "Уголь × 5"
			and String(ru.get("Rental/ничей/подсказка", "")) == "[E] — занять прокат: он ничей")
	Tr.set_language(EN, false)
	_check(ru, _lines())
	_words()
	await _owner_notes()
	_rental_keys()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Game.farm.clear()
	Game.time_of_day = 0.3
	finish()


## Покупатель в очереди прилавка (как его ставит Stall._arrive).
func _customer(id: int, n: int) -> Dictionary:
	return {"st": Stall.Cs.WAIT, "who": 0, "id": id, "n": n, "price": 2, "left": 10.0, "full": 20.0, "t": 0.0,
			"pay": 0, "x": -1.0, "solo": false, "goods": false}


## Все строки прилавка и проката. Ключ — «что/состояние/где».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	out["заказ"] = Farm.order_text(IDs.I.COAL, 5)
	out["прогноз"] = Farm.names_text([IDs.I.APPLE, IDs.I.COAL, IDs.I.GLASS])
	for w in Stall.Why.values():
		var s: Stall = MachineBase.create("Stall") as Stall
		s.why = int(w)
		var key: String = "Stall/%s" % Stall.Why.keys()[int(w)]
		out[key + "/подсказка"] = s.logic_hint()
		out[key + "/строка"] = s.status_line()
		s.has_chest = true
		out[key + "/сундук/подсказка"] = s.logic_hint()
		out[key + "/сундук/строка"] = s.status_line()
		s.waits_owner = true
		out[key + "/ждут/подсказка"] = s.logic_hint()
		out[key + "/ждут/строка"] = s.status_line()
		s.free()
	var s2: Stall = MachineBase.create("Stall") as Stall
	s2.why = Stall.Why.OPEN
	s2.has_chest = true
	s2.forecast = [IDs.I.APPLE, IDs.I.COAL, IDs.I.GLASS]
	s2.hearts = 5
	s2.streak = int(Balance.STALL_STREAK[1])
	out["звёзды"] = s2.stars_line()
	out["прогноз/строка"] = s2.forecast_line()
	s2.streak = int(Balance.STALL_STREAK[0])
	out["звёзды, серия 3"] = s2.stars_line()
	s2.seller.worker = 1
	s2.seller.state = Workplace.St.IDLE
	s2.seller.why = Workplace.Why.NOTHING
	out["продавец/подсказка"] = s2.logic_hint()
	out["продавец/строка"] = s2.status_line()
	s2.queue.append(_customer(IDs.I.IRON_INGOT, 3))
	out["просят/подсказка"] = s2.logic_hint()
	out["просят/строка с продавцом"] = s2.status_line()
	s2.seller.worker = 0
	out["просят/строка"] = s2.status_line()
	player.inv.add(IDs.I.IRON_INGOT, 3)
	out["отдать/подсказка"] = s2.logic_hint()
	player.inv.remove_id(IDs.I.IRON_INGOT, 3)
	s2.free()
	var r: SkiRental = MachineBase.create("SkiRental") as SkiRental
	out["Rental/ничей/подсказка"] = r.hint()
	out["Rental/ничей/телефон"] = r.touch_hint()
	r.stamp(player)
	out["Rental/свой/подсказка"] = r.hint()
	out["Rental/свой/телефон"] = r.touch_hint()
	r.free()
	return out


## По-английски каждая непустая строка — без кириллицы и не та, что по-русски; подсказки
## влезают в плашку ПК вместе с хвостом « · [X] — pick up».
func _check(ru: Dictionary, en: Dictionary) -> void:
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
	ok("строки прилавка и проката (%d) — по-английски, без кириллицы" % en.size(), _bad.is_empty() and en.size() >= 45,
			" | ".join(_bad.slice(0, 6)))
	ok("подсказки (%d) влезают в плашку ПК вместе с «%s»" % [hints, tail.strip_edges()], wide.is_empty() and hints >= 20,
			" | ".join(wide.slice(0, 4)))
	ok("звёзды и прогноз: «%s» «%s»" % [en.get("звёзды"), en.get("прогноз/строка")],
			String(en.get("звёзды", "")).contains("7 hearts") and String(en.get("звёзды", "")).ends_with("Your sales ×2, shopkeeper sales ×1.5.")
			and String(en.get("звёзды, серия 3", "")).ends_with("1.5 times as many fish.")
			and String(en.get("прогноз/строка", "")).begins_with("Tomorrow they'll want: ")
			and String(en.get("прогноз", "")).contains(" and "))


func _words() -> void:
	var names: Dictionary = {}
	var odd: PackedStringArray = PackedStringArray()
	for i in Farm.NAMES.size():
		var shown: String = Farm.customer_name(i)
		if shown == "" or has_cyrillic(shown) or names.has(shown):
			odd.append("%s → «%s»" % [Farm.NAMES[i], shown])
		names[shown] = true
	ok("клички покупателей (%d) — по-английски и разные: «%s», «%s»; ключи прежние" % [names.size(), Farm.customer_name(0),
			Farm.customer_name(1)], odd.is_empty() and names.size() == Farm.NAMES.size() and Farm.NAMES[0] == "Сметанка"
			and Farm.customer_name(0) == "Creamy", " | ".join(odd))
	var gifts: PackedStringArray = PackedStringArray()
	for i in range(1, Farm.STAR_GIFTS.size()):
		var gift: String = tr(String(Farm.STAR_GIFTS[i]))
		if has_cyrillic(gift):
			gifts.append(gift)
	var hearts: Array = ["сердечко", "сердечка", "сердечек"]
	ok("слова по числу и заказ: «%s», «%s», «%s», «%s»" % [Tr.n(1, hearts), Tr.n(3, hearts), SkiRental.fish(2, true),
			Farm.order_text(IDs.I.COAL, 5)], Tr.n(1, hearts) == "heart" and Tr.n(3, hearts) == "hearts"
			and SkiRental.fish(1, true) == "1 fish" and SkiRental.fish(5) == "5 fish"
			and Farm.order_text(IDs.I.COAL, 5) == "%s × 5" % Tr.s(DB.item_name(IDs.I.COAL)) and not has_cyrillic(Farm.order_text(IDs.I.COAL, 5)))
	ok("подарки звёзд и вывеска проката — по-английски: «%s», «%s»" % [tr(String(Farm.STAR_GIFTS[1])), tr("ПРОКАТ")],
			gifts.is_empty() and tr("ПРОКАТ") == "RENTAL", " | ".join(gifts))


## Строка без кириллицы — иначе в список провалов.
func _english(what: String, line: String) -> void:
	if line == "" or has_cyrillic(line):
		_bad.append("%s: «%s»" % [what, line])


## Что сказали в ленту в ответ на action: все строки — без кириллицы.
func _notes_after(what: String, action: Callable) -> void:
	hud.notes.clear()
	action.call()
	if hud.notes.is_empty():
		_bad.append("%s: ленте ничего" % what)
		return
	for n in hud.notes:
		_english(what, String(n.get("text", "")))


func _owner_notes() -> void:
	_bad = PackedStringArray()
	var stall: Stall = put_machine("Stall", Vector2i(_bx + 6, _row), 0) as Stall
	stall.stamp(player)
	await wait(0.2)
	stall.queue.clear()
	_notes_after("покупатель пришёл без товара в сундуке", func() -> void: stall._arrive(IDs.I.COAL, 5, 1))
	var c: Dictionary = stall.queue[stall.queue.size() - 1] if not stall.queue.is_empty() else _customer(IDs.I.COAL, 5)
	_notes_after("E у прилавка: просят", func() -> void: stall.interact(player))
	_notes_after("покупатель ушёл без покупки", func() -> void: stall._walk_away(c))
	stall.queue.clear()
	_notes_after("покупатели ждут у прилавка", func() -> void: stall._tell_wait({"day": 9, "came": 1}))
	_notes_after("снова ждут — коротко", func() -> void: stall._tell_wait({"day": 9, "came": 2}))
	ok("что прилавок говорит хозяину — по-английски", _bad.is_empty(), " | ".join(_bad.slice(0, 6)))
	stall.queue.clear()
	remove_machine(stall.cell)
	Game.farm.clear()
	await wait(0.1)


## Отказы проката — ключи: их переводит тот, кто покажет (герой — _notify).
func _rental_keys() -> void:
	var keys: Array = []
	var cap0: int = Game.rentals_max
	Game.rentals_max = 0
	keys.append(SkiRental.limit_denial())
	var stands: Array[Vector2i] = [Vector2i(_bx + 6, _row), Vector2i(_bx + 9, _row)]
	for c in stands:
		put_machine("SkiRental", c, 0)
	Game.rentals_max = stands.size()
	var many: String = SkiRental.limit_denial()
	for c in stands:
		remove_machine(c)
	Game.rentals_max = cap0
	keys.append(SkiRental.hand_out(player, IDs.I.STONE))
	keys.append(SkiRental.CLAIMED)
	var r: SkiRental = MachineBase.create("SkiRental") as SkiRental
	keys.append(r.claim(null))
	r.free()
	var odd: PackedStringArray = PackedStringArray()
	for key in keys:
		if not has_cyrillic(String(key)) or has_cyrillic(tr(String(key))):
			odd.append("«%s» → «%s»" % [key, tr(String(key))])
	ok("отказы проката и «прокат твой» — русские ключи, показ переводит: «%s»" % tr(String(keys[0])), odd.is_empty(),
			" | ".join(odd))
	ok("предел с числом уходит упакованным, и переводит его тот, кто видит: «%s»" % Tr.shown(many),
			many.begins_with(Tr.PACKED) and not has_cyrillic(Tr.shown(many)))


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
