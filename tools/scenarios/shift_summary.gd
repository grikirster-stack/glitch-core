extends ScenarioBase
## Итог смены (docs/adr/0016-come-back.md, этап В2): шесть минут, три фазы, цель нового дня.
##  * тихий день — награда и цель видны на карточке даже без строки в ленте;
##  * успел что-то — строка «За день: рыбок +8 · выкопано 7 · руды 2 · сделано 1 · теней 1.»;
##    счёт начинается заново, следующая тихая смена молчит;
##  * хозяйство: хозяину — итог смены по книге рыбок «Хозяйство за день 3: +7 рыбок — прилавок 9,
##    работникам −2. Новый рекорд!»; слабее рекорда — «Рекорд — +7.»; сильнее — новый рекорд и
##    прошлый; минус — со знаком; пустая смена молчит;
##  * одна причина недобора — что стоило больше рыбок: заказам почты не хватило товара в
##    сундуках («Краям не хватило: Бревно × 12, Фонарь × 7.») или покупатели ушли без покупки
##    («Ушли без покупки: 3 покупателя — ждали …»); без угля на старт про почту молчит — скажет
##    площадка; «ушли» переживают сохранение;
##  * рекорд стоит на доске хозяйства и переживает сохранение; файл до рекорда — без рекорда;
##  * мастерская итог не считает.

var _uid: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.shift_in_scenario = true
	Game.fish_in_scenario = true
	_uid = WormPets.uid_of(player)
	await wait(0.2)
	Game.shift_reset()
	_clock()
	_quiet()
	_busy()
	_record()
	_raid_ledger()
	_gone()
	await _mail_short()
	_english()
	_board_and_save()
	await _recap()
	_creative()
	Game.shift_in_scenario = false
	Game.fish_in_scenario = false
	Game.farm.erase(_uid)
	clear_input()
	finish()


## Рассвет: часы сценария стоят — переводим их сами, как идёт Game._process.
func _dawn() -> void:
	UI.hud.clear_notes()
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


func _clock() -> void:
	var t: float = Balance.START_TIME
	var phases: Array = []
	var roundtrip: bool = true
	for phase in [0.0, 0.02, 0.04, 0.15, 0.6, 0.62, 0.66, 0.87, 0.999]:
		roundtrip = roundtrip and is_equal_approx(Game.play_phase(Game.play_elapsed(phase)), phase)
	ok("фаза из сохранения восстанавливается во всех частях суток", roundtrip)
	for seconds in [240.0, 30.0, 90.0]:
		t = fposmod(t + Game.clock_step(t, seconds), 1.0)
		phases.append(t)
	ok("сутки 6 минут: четыре на дела, полминуты сумерек и полторы минуты ночи",
			is_equal_approx(Game.cycle_seconds(), 360.0)
			and is_equal_approx(phases[0], Balance.DUSK_START)
			and is_equal_approx(phases[1], Balance.NIGHT_START)
			and is_equal_approx(phases[2], Balance.NIGHT_END), str(phases))


func _recap() -> void:
	Game.shift_reset()
	Game.day_placed = 2
	Game.stats_ore += 3
	_dawn()
	var recap = UI.hud.day_recap
	await wait(0.1)
	recap.refresh(UI.hud, 0.0)
	ok("на рассвете видны вчерашние дела, награда и цель наступившего дня",
			recap.visible and recap.title.text == "День %d завершён" % (Game.day_number - 1)
			and recap.facts.text.contains("поставлено 2") and recap.facts.text.contains("руды 3")
			and recap.reward.text.contains("+3") and recap.goal.visible and UI.hud.card_text != ""
			and recap.goal.text.contains(UI.hud.card_text),
			"%s | %s | %s | %s" % [recap.title.text, recap.reward.text, recap.facts.text, recap.goal.text])
	ok("карточка внутри экрана, тап по ней не копает", Rect2(Vector2.ZERO, UI.hud.size).encloses(recap.get_rect())
			and recap.get_rect().end.y < UI.hud.size.y * 0.5
			and UI.hud.covers_screen(recap.get_rect().get_center() * UI.ui_scale), str(recap.get_rect()))
	var now: Rect2 = UI.hud.layout_rect("card")
	ok("карточка «Сейчас» рядом видна целиком", now.has_area() and not now.intersects(recap.get_rect())
			and not UI.hud.layout_rect("guide_help").intersects(recap.get_rect())
			and not UI.hud.layout_rect("map").intersects(recap.get_rect()), "%s и %s" % [now, recap.get_rect()])
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	UI.force_canvas = Vector2(1280, 720)
	UI.set_ui_scale(2.0, false)
	await wait(0.1)
	ok("телефон лёжа: текст выше героя, крестик в границах экрана",
			recap.visible and recap.get_rect().end.y < UI.hud.size.y * 0.5
			and Rect2(Vector2.ZERO, UI.hud.size).encloses(recap.get_rect()),
			"%s на %s" % [recap.get_rect(), UI.hud.size])
	Game.day_report = {"day": Game.day_number - 1, "bonus": 3, "counts": {"fish": 35, "mined": 371,
			"ore": 32, "explored": 987, "placed": 18, "crafted": 6, "kills": 14}}
	await wait(0.1)
	ok("телефон лёжа: все семь итогов помещаются над героем",
			recap.get_rect().end.y <= UI.hud.size.y * 0.5 - 20.0 and recap.facts.text.contains("теней 14")
			and recap.facts.text.contains("открыто клеток 987"), str(recap.get_rect()))
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI.set_ui_scale(scale0, false)
	var opened: bool = UI.pause.show_gift(true)
	recap.refresh(UI.hud, recap.SHOW_TIME)
	var covered: bool = not recap.visible
	UI.pause.back()
	recap.refresh(UI.hud, 0.0)
	ok("страница подарка скрывает итог и сохраняет время чтения", opened and covered and recap.visible)
	recap.close.pressed.emit()
	recap.refresh(UI.hud, 0.0)
	ok("крестик убирает итог до следующего рассвета", not recap.visible)
	_dawn()
	recap.refresh(UI.hud, 0.0)
	ok("тихий день: без повторов вчерашних дел, награда и цель на месте",
			recap.visible and not recap.facts.visible and recap.reward.visible and recap.goal.visible)
	recap.refresh(UI.hud, recap.SHOW_TIME)
	ok("итог уходит сам через 12 секунд", not recap.visible)
	Game.shift_reset()
	ok("при загрузке итога нет", Game.day_report.is_empty())


func _quiet() -> void:
	var day0: int = Game.day_number
	_dawn()
	ok("тихий день: в ленте только «День N», награда на карточке",
			Game.day_number == day0 + 1 and note_has("День %d" % Game.day_number) and not note_has("За день")
			and Game.day_report.get("bonus") == Game.FISH_DAWN)


func _busy() -> void:
	Game.stats_mined += 7
	Game.stats_ore += 2
	Game.stats_crafted += 1
	Game.stats_kills += 1
	Game.fish_local(5)
	var got: Dictionary = Game.shift_counts()
	ok("счёт смены: рыбки свои, выкопанное, руда, сделанное и тени — с прошлого рассвета",
			int(got.get("fish", 0)) == 5 and int(got.get("mined", 0)) == 7 and int(got.get("ore", 0)) == 2
			and int(got.get("crafted", 0)) == 1 and int(got.get("kills", 0)) == 1, str(got))
	_dawn()
	var want: String = "За день: рыбок +%d · выкопано 7 · руды 2 · сделано 1 · теней 1." % (5 + Game.FISH_DAWN)
	ok("успел за смену — на рассвете строка итога, рыбки рассвета в ней", note_has(want), _notes())
	ok("счёт начат заново", Game.shift_counts().is_empty(), str(Game.shift_counts()))
	_dawn()
	ok("следующая тихая смена молчит", not note_has("За день"), _notes())


## Строка итога хозяйства за смену, что закрыл этот рассвет.
func _farm_line(rest: String) -> String:
	return "Хозяйство за день %d: %s" % [Game.day_number - 1, rest]


func _record() -> void:
	Farm.state(_uid)
	Farm.note(_uid, "stall", 9)
	Farm.note(_uid, "pay", 2)
	_dawn()
	ok("хозяйство: прилавок 9 и 2 работникам — итог смены +7, первый рекорд", Farm.best(_uid) == 7
			and note_has(_farm_line("+7 рыбок — прилавок 9, работникам −2. Новый рекорд!")) and not note_has("Прошлый"), _notes())
	Farm.note(_uid, "stall", 5)
	_dawn()
	ok("смена слабее рекорда — итог и рекорд, который побить; рекорд прежний", Farm.best(_uid) == 7
			and note_has(_farm_line("+5 рыбок — прилавок 5. Рекорд — +7.")) and not note_has("Новый рекорд"), _notes())
	Farm.note(_uid, "mail", 8)
	Farm.note(_uid, "fish", 4)
	Farm.note(_uid, "lost", 1)
	_dawn()
	ok("смена сильнее: почта 8, рыбалка 4, тени унесли 1 — новый рекорд +11, прошлый назван", Farm.best(_uid) == 11
			and note_has(_farm_line("+11 рыбок — почта 8, рыбалка 4, тени унесли 1. Новый рекорд! Прошлый — +7.")), _notes())
	Farm.note(_uid, "pay", 3)
	_dawn()
	ok("заплатил больше, чем пришло, — итог со знаком минус", Farm.best(_uid) == 11
			and note_has(_farm_line("−3 рыбки — работникам −3. Рекорд — +11.")), _notes())
	_dawn()
	ok("пустая смена молчит и рекорд не трогает", Farm.best(_uid) == 11 and not note_has("Хозяйство")
			and not note_has("екорд"), _notes())


func _raid_ledger() -> void:
	Farm.note(_uid, "stall", 10)
	Farm.note(_uid, "pay", 2)
	Farm.note(_uid, "lost", 2)
	Farm.note_raid(_uid, 3)
	Farm.note(_uid, "lost", -1)
	var led: Dictionary = Farm.ledger(_uid, Game.day_number)
	ok("возврат от тени не отменяет потерю от налёта",
			int(led["now"][Farm.LED_LOST]) == 1 and int(led["raid_now"]) == 3 and Farm.led_net(led, "now") == 4)
	var packed: PackedByteArray = Farm.led_bytes(led)
	var remote: Dictionary = Farm.led_from(packed)
	ok("книга по сети прежней длины; в ней сумма потерь, без двойного списания", packed.size() == 22
			and int(remote["now"][Farm.LED_LOST]) == 4 and Farm.led_net(remote, "now") == 4
			and FarmBoard.led_line(remote, "now") == FarmBoard.led_line(led, "now")
			and FarmBoard.led_line(remote, "now").contains("потери в копилках −4"))
	var saved: Dictionary = Farm.clean(Farm.state(_uid).duplicate(true))
	var legacy: Dictionary = led.duplicate(true)
	legacy.erase("raid_now")
	legacy.erase("raid_was")
	var old: Dictionary = Farm.clean({"led": legacy})["led"]
	ok("обе причины остаются в сейве, старая книга читается без новых граф",
			saved["led"] == led and int(old["raid_now"]) == 0 and int(old["raid_was"]) == 0
			and old["now"] == legacy["now"])
	_dawn()
	led = Farm.ledger(_uid, Game.day_number)
	remote = Farm.led_from(Farm.led_bytes(led))
	ok("на рассвете причины раздельны, общий итог +4, вчерашняя запись не теряется",
			note_has(_farm_line("+4 рыбки — прилавок 10, работникам −2, тени унесли 1, налёт −3."))
			and int(led["raid_now"]) == 0 and int(led["raid_was"]) == 3 and Farm.led_net(remote, "was") == 4, _notes())
	var raid_only: String = Tr.shown(Farm.shift_line(42, {"was": Farm.led_fresh()["was"], "net": -3, "raid": 3}))
	ok("даже без работы видно, куда делись рыбки", raid_only == "Хозяйство за день 42: −3 рыбки — налёт −3.", raid_only)


## Покупатели ушли без покупки — причина недобора: сколько их и чего ждали, дороже первым.
func _gone() -> void:
	Farm.roll_day(_uid, Game.day_number)   # прилавок начал день: «ушли» считаются заново
	Farm.note(_uid, "stall", 4)
	Farm.walked_away(_uid, IDs.I.GLASS, 5, 2)
	Farm.walked_away(_uid, IDs.I.LOG, 8, 1)
	Farm.walked_away(_uid, IDs.I.GLASS, 5, 2)
	var kept: Array = Farm.clean(Game.farm[_uid])["gone"]
	ok("«ушли без покупки» переживают сохранение; файл до итога смены — никто не уходил",
			kept == [[IDs.I.GLASS, 10, 4, 2], [IDs.I.LOG, 8, 1, 1]] and (Farm.clean({})["gone"] as Array).is_empty(), str(kept))
	_dawn()
	ok("ушли без покупки — причина недобора: трое, ждали стекло и брёвна", note_has(_farm_line("+4 рыбки — прилавок 4. Рекорд — +11."))
			and note_has("Ушли без покупки: 3 покупателя — ждали Стекло × 10, Бревно × 8."), _notes())
	Farm.note(_uid, "stall", 4)
	_dawn()
	ok("прилавок вчера не открывался — про ушедших позавчера молчит", note_has(_farm_line("+4 рыбки"))
			and not note_has("Ушли без покупки"), _notes())


## Заказам почты не хватило товара — причина недобора: чего и сколько, дороже первым. Площадка
## улетает в своём такте после рассвета, а недобор считается раньше — по тем же сундукам.
func _mail_short() -> void:
	var pad_cell: Vector2i = World.beacon_cell + Vector2i(11, 0)
	var pad: MailPad = put_machine("Mail", pad_cell, 0) as MailPad
	var chest: Chest = put_machine("Chest", pad_cell + Vector2i(1, 0), 0) as Chest
	if pad == null or chest == null:
		return
	pad.stamp(player)
	await wait(0.8)
	var mail: Dictionary = Mail.state(_uid)
	mail["orders"] = [[Biomes.SNOW, IDs.I.LOG, 30, 6], [Biomes.HELL, IDs.I.LAMP, 7, 4], [Biomes.MOUNTAINS, IDs.I.COAL, 20, 2]]
	chest.receive_item(IDs.I.LOG, 18)
	chest.receive_item(IDs.I.COAL, Balance.MAIL_FUEL)
	ok("недобор почты: брёвен 18 из 30, фонарей нет, уголь в сундуке — на старт", MailPad.short_of(_uid) == [
			[Biomes.SNOW, IDs.I.LOG, 12, 6], [Biomes.HELL, IDs.I.LAMP, 7, 4], [Biomes.MOUNTAINS, IDs.I.COAL, 20, 2]],
			str(MailPad.short_of(_uid)))
	Farm.roll_day(_uid, Game.day_number)
	Farm.note(_uid, "stall", 3)
	Farm.walked_away(_uid, IDs.I.GLASS, 5, 2)
	_dawn()
	ok("почте не хватило на 12 рыбок, ушедший унёс 2 — причина одна, почта: брёвна и фонари",
			note_has(_farm_line("+3 рыбки — прилавок 3.")) and note_has("Краям не хватило: Бревно × 12, Фонарь × 7.")
			and not note_has("Ушли без покупки"), _notes())
	await wait(0.8)
	ok("ракета ничего не взяла: брёвна целы, на доске — новые заказы", chest_count(chest, IDs.I.LOG) == 18
			and int(mail["day"]) == Game.day_number and not bool(mail["away"]), str(mail["orders"]))
	mail["orders"] = [[Biomes.SNOW, IDs.I.LOG, 18, 6]]
	_empty(chest)
	chest.receive_item(IDs.I.LOG, 18)
	ok("товар есть, угля на старт нет — про недобор почты молчит: про уголь скажет площадка",
			MailPad.short_of(_uid).is_empty() and Mail.ready(mail["orders"], chest) == [true] and not Mail.fuel_ok(chest))
	remove_machine(pad_cell + Vector2i(1, 0))
	remove_machine(pad_cell)


## Строка итога — Tr.pack: хозяина-клиента она доходит шаблоном, переводит он сам.
func _english() -> void:
	var r: Dictionary = {"net": 27, "record": false, "prev": 37, "was": [14, 15, 6, 8, 0], "gone": [[IDs.I.GLASS, 10, 4, 2]]}
	var short: Array = [[Biomes.SNOW, IDs.I.LOG, 12, 6]]
	var ru: String = Tr.shown(Farm.shift_line(12, r, short))
	var r2: Dictionary = {"net": 5, "record": true, "prev": 0, "was": [5, 0, 0, 0, 0], "gone": [[IDs.I.GLASS, 10, 4, 2]]}
	Tr.set_language("en", false)
	var en: String = Tr.shown(Farm.shift_line(12, r, short))
	var en2: String = Tr.shown(Farm.shift_line(3, r2, []))
	Tr.set_language(Tr.SOURCE, false)
	ok("по-русски — как в плейтесте: «%s»" % ru, ru == "Хозяйство за день 12: +27 рыбок — прилавок 14, почта 15, рыбалка 6, "
			+ "работникам −8. Рекорд — +37. Краям не хватило: Бревно × 12.")
	ok("по-английски — без кириллицы: «%s» | «%s»" % [en, en2], not has_cyrillic(en) and not has_cyrillic(en2)
			and en == "Farm, day 12: +27 fish — stall 14, mail 15, fishing 6, wages −8. Best: +37. Not enough for other lands: Log × 12."
			and en2 == "Farm, day 3: +5 fish — stall 5. New record! Left without buying: 2 shoppers — they wanted Glass × 10.")


func _empty(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


func _board_and_save() -> void:
	var cell: Vector2i = World.beacon_cell + Vector2i(8, 0)
	var pail: MachineBase = put_machine("Pail", cell, 0)
	if pail != null and pail.has_method("stamp"):
		pail.call("stamp", player)
	var text: String = ""
	for row in FarmBoard.build(player)["summary"]:
		text += String(row[0]) + " | "
	ok("рекорд стоит на доске хозяйства", pail != null and text.contains("Рекорд дня: +11 рыбок"), text)
	var kept: Dictionary = Farm.clean(Game.farm[_uid])
	var old: Dictionary = (Game.farm[_uid] as Dictionary).duplicate(true)
	old.erase("best")
	ok("рекорд переживает сохранение; файл до рекорда — без рекорда", int(kept["best"]) == 11
			and int(Farm.clean(old)["best"]) == 0)
	if pail != null:
		remove_machine(cell)


func _creative() -> void:
	Game.creative = true
	Game.stats_mined += 30
	_dawn()
	Game.creative = false
	ok("мастерская итог не считает", not note_has("За день"), _notes())
	Game.shift_reset()


func _notes() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		parts.append(String(n.get("text", "")))
	return " | ".join(parts)
