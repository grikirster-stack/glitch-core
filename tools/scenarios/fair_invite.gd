extends ScenarioBase
## Ярмарку видно новичку (#1516, ADR-034 «Если хочется просто строить»): раньше о ярмарке говорила
## только кнопка «Включить ярмарку» в журнале, без слова, что это, — и на наших серверах ярмарку
## не нашёл никто.
##  * смена без выручки и смена с двумя рыбками — строки о ярмарке нет;
##  * первая смена, когда двор сам принёс три рыбки, — на рассвете строка о ярмарке, один раз:
##    в следующую смену и после загрузки мира её нет, отметка — в состоянии хозяйства;
##  * участнику ярмарки и в мастерской строки нет;
##  * в журнале до записи у «Включить ярмарку» подпись, что это; после записи её нет; подпись
##    целиком видна и не заходит на кнопку — на компьютере и на телефоне при 150 %, лёжа и стоя,
##    на шести языках;
##  * строка влезает в ленту на шести языках; на телефоне вместо «J» — кнопка «журнал».

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const LINE: String = "Твой двор зарабатывает сам! Посоревнуйся с соседями (J → «Хозяйство» → «Включить ярмарку»)."

var _uid: int = 0


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	Game.shift_in_scenario = true
	Game.farm[_uid] = Farm.fresh()
	ok("в новом хозяйстве строки о ярмарке ещё не было", not Farm.state(_uid)["fair_told"])
	ok("смена без выручки — строки нет", not _shift_has_invite([]))
	ok("две рыбки за смену — ещё не повод", not _shift_has_invite([["fish", 2], ["pay", 1]]))
	ok("двор сам принёс три рыбки — на рассвете строка о ярмарке", _shift_has_invite([["fish", 3], ["pay", 1]]))
	ok("отметка — в состоянии хозяйства", Farm.state(_uid)["fair_told"])
	ok("в следующую смену строки уже нет", not _shift_has_invite([["stall", 5], ["pay", 2]]))
	var saved: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("после загрузки мира строка не повторяется", Save.apply(saved) and Farm.state(_uid)["fair_told"]
			and not _shift_has_invite([["mail", 4]]))
	ok("отметка из файла — только «да»; в старом файле её нет", not Farm.clean({})["fair_told"]
			and Farm.clean({"fair_told": true})["fair_told"] and not Farm.clean({"fair_told": "да"})["fair_told"])
	Farm.state(_uid)["fair_told"] = false
	Game.creative = true
	ok("в мастерской строки нет", Game.fair.invite_line(player, {"was": [0, 0, 5, 1, 0]}) == "")
	Game.creative = false

	var journal: JournalPanel = UI.journal
	var missing: PackedStringArray = _invite_fits(journal)
	Game.fair_rule = Fair.Rule.FAIR   # другая подпись: «войдёт в ярмарку сам»
	missing.append_array(_invite_fits(journal))
	Game.fair_rule = Fair.Rule.OPEN
	ok("до записи у «Включить ярмарку» подпись, что это: целиком и не на кнопке — компьютер и телефон при 150 %, шесть языков",
			missing.is_empty(), ", ".join(missing))

	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	ok("участнику ярмарки строки нет", not _shift_has_invite([["fish", 4], ["pay", 1]]) and not Farm.state(_uid)["fair_told"])
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	journal.refresh_board()
	ok("после записи нет ни кнопки, ни подписи: выйти с ярмарки нельзя", not journal._block("rivalry_toggle").has_area()
			and not journal._block("rivalry_invite").has_area())
	journal.close()
	Game.fair.depart(player)

	var wide: PackedStringArray = []
	var language: String = Tr.language()
	var touch: bool = UI.touch_on
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var shown: String = Tr.shown(Tr.word(LINE))
		UI.touch_on = true
		var phone: String = HUD.device_words(shown)
		UI.touch_on = false
		if not fits_feed(shown) or not fits_feed(phone) or phone.contains("(J → ") or not shown.contains("(J → ") \
				or (lang != "ru" and has_cyrillic(shown + phone)):
			wide.append("%s: %s | %s" % [lang, shown, phone])
	UI.touch_on = touch
	Tr.set_language(language, false)
	ok("строка влезает в ленту на шести языках, на телефоне вместо «J» — кнопка «журнал»", wide.is_empty(), " | ".join(wide))
	Game.shift_in_scenario = false
	player.invuln = 0.0
	finish()


## Смена с такими записями книги рыбок (Farm.note) — и рассвет: есть ли в итоге смены строка о
## ярмарке (Game._farm_shifts).
func _shift_has_invite(notes: Array) -> bool:
	for n in notes:
		Farm.note(_uid, String(n[0]), int(n[1]))
	Game.day_number += 1
	for said in Game._farm_shifts():
		if said[0] == player and Tr.shown(String(said[1])) == LINE:
			return true
	return false


## Подпись к «Включить ярмарку» — в своей полосе левее кнопки, не больше двух строк и по высоте
## кнопки: компьютер (1280 × 720) и телефон при 150 % (1600 × 720 и 720 × 1600), шесть языков.
func _invite_fits(journal: JournalPanel) -> PackedStringArray:
	var previous_language: String = Tr.language()
	var previous_touch: bool = UI.touch_on
	var previous_canvas: Vector2 = UI.force_canvas
	var previous_scale: float = UI.ui_scale
	var failures: PackedStringArray = []
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for setup in [[false, Vector2(1280, 720), 1.0], [true, Vector2(1600, 720), 1.5], [true, Vector2(720, 1600), 1.5]]:
		UI.touch_on = setup[0]
		UI.force_canvas = setup[1]
		UI.ui_scale = setup[2]
		for language in Tr.languages():
			Tr.set_language(language, false)
			journal.refresh_board()
			var invite: Rect2 = journal._block("rivalry_invite")
			var toggle: Rect2 = journal._block("rivalry_toggle")
			var lines: int = journal._wrap_lines(JournalPanel.fair_invite(), invite.size.x)
			if not invite.has_area() or invite.end.x > toggle.position.x or lines > 2 \
					or float(lines) * journal._line_h() > invite.size.y + 2.0:
				failures.append("%s %s: %d стр., %s" % [str(setup[1]), language, lines, str(invite)])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.close()
	return failures
