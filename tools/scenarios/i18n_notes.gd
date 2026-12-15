extends ScenarioBase
## Язык игры, этап Л2б (docs/adr/0013-localization.md): заметки о предметах по-английски.
##  * заметки (ItemNotes) — русские ключи каталога: таблицы прежние, переводит функция, которая
##    заметку отдаёт; по-русски всё как было;
##  * у каждой заметки — «что это», «где взять», жилы руды, шаги «как пользоваться» — английский
##    текст есть, кириллицы в нём нет, длина — в тех же пределах, что у русского; в шагах не
##    осталось подстановок {…}, шагов столько же;
##  * строка первой находки «Name — text» английская целиком: «E …» остаётся клавишей, остальное
##    после тире — со строчной; на телефоне она встаёт в оповещение везде, где встаёт русская;
##  * числа с дробью — с точкой: «1.25», по-русски — «1,25»;
##  * «где взять», «как добыть» и «нужен для» собраны по-английски: «make by paw: copper ore ×2»,
##    «Dig: stone», «… and 3 more»; «как добыть» под входом рецепта не длиннее, чем по-русски;
##  * карточка «Находок» и подсказки ячейки и рецепта: строки о вещи — без кириллицы; карточка
##    каждой вещи читается целиком на телефоне лёжа и стоя;
##  * в конце язык снова русский, заметки — те же, что в начале.

const EN: String = "en"
## Ширина экрана телефона в точках интерфейса, лёжа и стоя: по ней HUD кладёт оповещения в
## верхнюю полосу (HUD._layout_touch_top).
const PHONE_W: Array = [640.0, 288.0]
## Значок у оповещения первой находки, px.
const NOTE_ICON: float = 22.0
## Экраны для карточки «Находок»: [px холста, палец, размер интерфейса (0 — как был), подпись].
const CARD_SCREENS: Array = [[Vector2(1600, 720), true, 2.0, "телефон лёжа, интерфейс ×2"],
		[Vector2(1280, 2844), true, 0.0, "экран стоя"]]

var _font: Font = null


func run() -> void:
	await wait(0.3)
	player.invuln = 1.0e9
	_font = ThemeDB.fallback_font
	var items: Array = ItemNotes.collection()
	var ru: Dictionary = _russian(items)
	Tr.set_language(EN, false)
	_tables()
	_steps()
	_first_lines(items, ru)
	_numbers()
	_where(items)
	await _journal(items)
	_tooltips(items)
	Tr.set_language(Tr.SOURCE, false)
	_back_to_russian(ru)
	clear_input()
	finish()


func _name(id) -> String:
	return DB.item_name(int(id))


# ------------------------------------------------------------------ ПО-РУССКИ

## По-русски — как было. Итог — строки первой находки всех вещей: с ними сверим конец.
func _russian(items: Array) -> Dictionary:
	var lines: Dictionary = {}
	for id in items:
		lines[int(id)] = ItemNotes.first_line(int(id))
	var ingot: String = ItemNotes.how_to_get(IDs.I.COPPER_INGOT)
	ok("по-русски заметки — как в таблицах: «что это», «где взять», «как добыть», множитель «1,25»",
			Tr.language() == Tr.SOURCE and ItemNotes.about(IDs.I.SCRAP) == String(ItemNotes.ABOUT[IDs.I.SCRAP])
			and ItemNotes.source(IDs.I.LOG) == "сруби любое дерево" and ingot.begins_with("сделай лапками: медная руда")
			and ItemNotes.times(1.25) == "1,25" and ItemNotes.first_line(IDs.I.SCRAP).begins_with("Хлам — чинит"),
			"%s | %s" % [ingot, ItemNotes.first_line(IDs.I.SCRAP)])
	ok("строка первой находки: «E …» остаётся клавишей, слово из одной буквы после тире — со строчной",
			ItemNotes.first_line(IDs.I.CAT_BED).begins_with("Лежанка — E — ")
			and ItemNotes.first_line(IDs.I.FIREWORK).begins_with("Фейерверк — в полёте"),
			"%s | %s" % [ItemNotes.first_line(IDs.I.CAT_BED), ItemNotes.first_line(IDs.I.FIREWORK)])
	return lines


# ------------------------------------------------------------------ ТАБЛИЦЫ

## Заметка по-английски: перевод есть, кириллицы нет, не длиннее limit, без точки в конце.
func _note_ok(bad: PackedStringArray, what: String, id, source: String, shown: String, limit: int) -> void:
	if shown == "" or shown == source or has_cyrillic(shown) or shown.length() > limit or shown.ends_with("."):
		bad.append("%s «%s» (%d знаков): %s" % [what, _name(id), shown.length(), shown])


func _tables() -> void:
	var bad: PackedStringArray = PackedStringArray()
	var count: int = 0
	for id in ItemNotes.ABOUT:
		count += 1
		_note_ok(bad, "что это", id, String(ItemNotes.ABOUT[id]), ItemNotes.about(int(id)), ItemNotes.ABOUT_MAX)
	for id in ItemNotes.SOURCE:
		count += 1
		_note_ok(bad, "где взять", id, String(ItemNotes.SOURCE[id]), ItemNotes.source(int(id)), ItemNotes.SOURCE_MAX)
	for id in ItemNotes.VEINS:
		count += 1
		_note_ok(bad, "жила", id, String(ItemNotes.VEINS[id]), ItemNotes.how_to_get(int(id)), ItemNotes.SOURCE_MAX)
	ok("по-английски у каждой заметки «что это», «где взять» и у жил (%d) текст есть, без кириллицы, не длиннее %d и %d знаков" % [
			count, ItemNotes.ABOUT_MAX, ItemNotes.SOURCE_MAX], bad.is_empty() and count > 180,
			"%d: %s" % [bad.size(), " | ".join(bad.slice(0, 6))])


## Шаги «как пользоваться»: столько же, сколько по-русски, без кириллицы и подстановок.
func _steps() -> void:
	Tr.set_language(Tr.SOURCE, false)
	var ru_steps: Dictionary = {}
	for id in ItemNotes.HOWTO:
		ru_steps[id] = ItemNotes.howto(int(id))
	Tr.set_language(EN, false)
	var bad: PackedStringArray = PackedStringArray()
	var count: int = 0
	var longest: int = 0
	for id in ItemNotes.HOWTO:
		var en: PackedStringArray = ItemNotes.howto(int(id))
		var ru: PackedStringArray = ru_steps[id]
		if en.size() != ru.size() or en.size() > ItemNotes.HOWTO_STEPS:
			bad.append("%s: шагов %d, по-русски %d" % [_name(id), en.size(), ru.size()])
			continue
		for k in en.size():
			count += 1
			var step: String = en[k]
			longest = maxi(longest, step.length())
			if step == ru[k] or has_cyrillic(step) or step.contains("{") or step.length() > ItemNotes.HOWTO_MAX \
					or step.ends_with("."):
				bad.append("%s, шаг %d (%d знаков): %s" % [_name(id), k + 1, step.length(), step])
	ok("шаги «как пользоваться» (%d) по-английски: без кириллицы и подстановок, не длиннее %d знаков, шагов — как по-русски" % [
			count, ItemNotes.HOWTO_MAX], bad.is_empty() and count > 150, "длиннее всех — %d; %d: %s" % [longest, bad.size(),
			" | ".join(bad.slice(0, 5))])


# ------------------------------------------------------------------ ПЕРВАЯ НАХОДКА

## Встаёт ли оповещение целиком в верхнюю полосу телефона шириной w: две строки основным
## кеглем или три — мелким, в блоке шире (HUD._layout_touch_top).
func _fits_note(text: String, w: float) -> bool:
	var body_w: float = minf(w * 0.42, 320.0) - NOTE_ICON
	if text_lines(_font, text, body_w, int(UI.FONT["body"])) <= 2:
		return true
	var small_w: float = minf(w * HUD.TOP_NOTE_WIDE, HUD.TOP_NOTE_WIDE_MAX) - NOTE_ICON
	return text_lines(_font, text, small_w, int(UI.FONT["small"])) <= 3


func _first_lines(items: Array, ru: Dictionary) -> void:
	var bad: PackedStringArray = PackedStringArray()
	var tall: PackedStringArray = PackedStringArray()
	var fit: Array = [0, 0]
	for id in items:
		var line: String = ItemNotes.first_line(int(id))
		var name: String = Tr.s(_name(id))
		if line == "" or has_cyrillic(line) or not line.begins_with(name + " — "):
			bad.append(line if line != "" else _name(id))
			continue
		for k in PHONE_W.size():
			var en_fits: bool = _fits_note(line, float(PHONE_W[k]))
			if en_fits:
				fit[k] += 1
			if _fits_note(String(ru[id]), float(PHONE_W[k])) and not en_fits:
				tall.append("%s (%.0f): %s" % [name, float(PHONE_W[k]), line])
	ok("строка первой находки по-английски целиком: «Name — text», без кириллицы (%d вещей)" % items.size(),
			bad.is_empty() and items.size() > 120, "%d: %s" % [bad.size(), " | ".join(bad.slice(0, 5))])
	ok("на телефоне она встаёт в оповещение везде, где встаёт русская: лёжа и стоя", tall.is_empty(),
			"встаёт лёжа %d, стоя %d; %d: %s" % [fit[0], fit[1], tall.size(), " | ".join(tall.slice(0, 4))])
	var bed: String = ItemNotes.first_line(IDs.I.CAT_BED)
	var boost: String = ItemNotes.first_line(IDs.I.FIREWORK)
	ok("«E …» остаётся клавишей, остальное после тире — со строчной", bed == "Cat bed — " + ItemNotes.about(IDs.I.CAT_BED)
			and bed.contains("— E ") and boost.begins_with("Firework — boosts") and ItemNotes.first_line(IDs.I.CHEST).begins_with("Chest — holds 24"),
			"%s | %s" % [bed, boost])


# ------------------------------------------------------------------ ЧИСЛА

func _numbers() -> void:
	var steps: String = " ".join(ItemNotes.howto(IDs.I.CLAW_PICK))
	var k: Array = [ItemNotes.times(Balance.pick_k(1)), ItemNotes.times(Balance.pick_k(2)), ItemNotes.times(Balance.pick_k(3))]
	var commas: bool = false
	for s in k:
		commas = commas or String(s).contains(",")
	ok("числа с дробью — с точкой: «1.25», и в шагах кирки тоже", ItemNotes.times(1.25) == "1.25" and ItemNotes.times(2.0) == "2"
			and not commas and steps.contains(String(k[0]) + " times") and steps.contains(String(k[2])), steps)


# ------------------------------------------------------------------ ГДЕ ВЗЯТЬ

func _where(items: Array) -> void:
	var bad: PackedStringArray = PackedStringArray()
	for id in items:
		for line in ItemNotes.where_lines(int(id), player):
			if has_cyrillic(String(line)):
				bad.append("%s: %s" % [_name(id), line])
		for said in [ItemNotes.used_for(int(id)), ItemNotes.how_to_get(int(id))]:
			if has_cyrillic(String(said)):
				bad.append("%s: %s" % [_name(id), said])
	ok("«где взять», «как добыть» и «нужен для» у всех вещей — по-английски", bad.is_empty(),
			"%d: %s" % [bad.size(), " | ".join(bad.slice(0, 5))])
	# Строка «как добыть» встаёт под входом рецепта: по-английски не длиннее, чем по-русски.
	var long: PackedStringArray = PackedStringArray()
	for r in DB.recipes:
		for k in r["in"].keys():
			var how: String = ItemNotes.how_to_get(int(k))
			if how.length() > ItemNotes.SOURCE_MAX and not long.has(how):
				long.append(how)
	ok("«как добыть» у каждого входа рецепта по-английски не длиннее %d знаков" % ItemNotes.SOURCE_MAX, long.is_empty(),
			" | ".join(long.slice(0, 5)))
	var ingot: String = ItemNotes.how_to_get(IDs.I.COPPER_INGOT)
	var stone: String = "\n".join(PackedStringArray(ItemNotes.where_lines(IDs.I.STONE, player)))
	var uses: String = ItemNotes.used_for(IDs.I.STONE)
	ok("собрано по-английски: «make by paw: copper ore ×2», «Dig: stone», «… and N more»",
			ingot.begins_with("make by paw: copper ore") and stone.contains("Dig: stone") and uses.contains(" and ")
			and uses.ends_with(" more"), "%s | %s | %s" % [ingot, stone, uses])


# ------------------------------------------------------------------ ЖУРНАЛ

## Строки карточки о самой вещи: имя, что это, шаги, где взять, нужен для. Дальше в карточке
## бывают задачки пульта, гербарий и альбомы — у них свой перевод.
func _card_core(journal: JournalPanel, id: int) -> Array:
	var lines: Array = journal.find_lines(id)
	var seen: bool = journal.find_seen(id)
	var n: int = 2
	var steps: int = ItemNotes.howto(id).size() if seen else 0
	if steps > 0:
		n += 1 + steps
	var where: int = ItemNotes.where_lines(id, UI.player).size()
	if where > 0:
		n += 1 + where
	if seen and ItemNotes.used_for(id) != "":
		n += 2
	return lines.slice(0, mini(n, lines.size()))


func _journal(items: Array) -> void:
	var journal: JournalPanel = UI.journal
	var seen_keep: Dictionary = player.inv.seen_items.duplicate()
	var bad: PackedStringArray = PackedStringArray()
	var heads: Array = []
	for pass_seen in [false, true]:
		player.inv.seen_items = {}
		if pass_seen:
			for id in items:
				player.inv.seen_items[int(id)] = true
		for id in items:
			for line in _card_core(journal, int(id)):
				if has_cyrillic(String(line[0])):
					bad.append("%s: %s" % [_name(id), line[0]])
				if bool(line[2]) and not heads.has(String(line[0])):
					heads.append(String(line[0]))
	# Подпись под именем: как вещь ставится.
	var places: PackedStringArray = PackedStringArray()
	for id in items:
		var place: String = journal._find_place(int(id))
		if has_cyrillic(place):
			bad.append("%s: %s" % [_name(id), place])
		elif place != "" and not places.has(place):
			places.append(place)
	ok("карточка «Находок» по-английски: имя, как ставится, что это, шаги, где взять, нужен для — у найденного и ненайденного без кириллицы",
			bad.is_empty() and heads.has("HOW TO USE IT") and heads.has("WHERE TO GET IT") and heads.has("USED FOR") and heads.has("???")
			and places.has("placed as a building") and places.has("food"),
			"заголовки %s, подписи %s; %d: %s" % [str(heads.slice(0, 6)), str(places), bad.size(), " | ".join(bad.slice(0, 4))])
	# Карточка каждой вещи читается целиком: влезает или листается до конца.
	var touch0: bool = UI.touch_on
	var scale0: float = UI.ui_scale
	var fails: PackedStringArray = PackedStringArray()
	for screen in CARD_SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		UI.set_ui_scale(float(screen[2]) if float(screen[2]) > 0.0 else scale0, false)
		journal.open()
		journal.show_page(JournalPanel.PAGE_FINDS)
		journal._lay_key = []
		for id in items:
			journal.finds_sel = int(id)
			if not bool(journal.find_card(int(id))["fits"]):
				fails.append("%s: %s" % [screen[3], _name(id)])
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI.set_ui_scale(scale0, false)
	journal.close()
	player.inv.seen_items = seen_keep
	await wait(0.1)
	ok("английская карточка каждой вещи читается целиком: на телефоне лёжа и стоя — влезает или листается до конца",
			fails.is_empty(), "%d: %s" % [fails.size(), " | ".join(fails.slice(0, 5))])


# ------------------------------------------------------------------ ПОДСКАЗКИ РЮКЗАКА

func _tooltips(items: Array) -> void:
	var panel: InventoryPanel = UI.panel
	panel._count_inventory()
	panel._scan_stations()
	var bad: PackedStringArray = PackedStringArray()
	for id in items:
		for l in panel._about_lines(int(id)):
			if has_cyrillic(String(l["t"])):
				bad.append("%s: %s" % [_name(id), l["t"]])
	player.inv.add(IDs.I.FLOWER, 2)
	var tip: Array = panel._tooltip_for({"kind": "inv", "i": slot_of(IDs.I.FLOWER)})
	var head: String = String(tip[0]["t"]) if not tip.is_empty() else ""
	var where: String = String(tip[2]["t"]) if tip.size() > 2 else ""
	ok("подсказка ячейки: имя, что это и где взять — по-английски у всех вещей", bad.is_empty() and head.begins_with("Flower ×")
			and String(tip[1]["t"]) == ItemNotes.about(IDs.I.FLOWER) and where == "Where to get it: shake a flower bush",
			"%s | %s; %d: %s" % [head, where, bad.size(), " | ".join(bad.slice(0, 4))])
	# Подсказка рецепта: что выйдет, из чего, как добыть. Строка «клик — сделать» зовёт кнопки
	# окна — она переводится вместе с окном.
	panel._count_inventory()
	var rec_bad: PackedStringArray = PackedStringArray()
	var missing: int = 0
	for r in DB.recipes:
		if String(r["station"]) != "hand":
			continue
		for l in panel._recipe_tooltip(r):
			var t: String = String(l["t"])
			if has_cyrillic(t) and not (t.begins_with("Клик") or t.begins_with("Тап без")):
				rec_bad.append("%s: %s" % [_name(r["out"]), t])
		var status: Dictionary = panel._recipe_status(r)
		if String(status["code"]) == "missing":
			missing += 1
			for said in [String(status["reason"]), panel._lack_how(r)]:
				if has_cyrillic(said):
					rec_bad.append("%s: %s" % [_name(r["out"]), said])
	ok("подсказка рецепта и «не хватает» — по-английски: что выйдет, из чего, как добыть (%d рецептов без входов)" % missing,
			rec_bad.is_empty() and missing > 10, "%d: %s" % [rec_bad.size(), " | ".join(rec_bad.slice(0, 4))])


# ------------------------------------------------------------------ КОНЕЦ

func _back_to_russian(ru: Dictionary) -> void:
	var changed: PackedStringArray = PackedStringArray()
	for id in ru:
		if ItemNotes.first_line(int(id)) != String(ru[id]):
			changed.append(_name(id))
	var stone: String = "\n".join(PackedStringArray(ItemNotes.where_lines(IDs.I.STONE, player)))
	ok("в конце язык снова русский: строки первой находки те же, что в начале, «Копай: камень», «1,25»",
			Tr.language() == Tr.SOURCE and changed.is_empty() and stone.contains("Копай: камень") and ItemNotes.times(1.25) == "1,25",
			"%s | %s" % [", ".join(changed.slice(0, 5)), stone])
