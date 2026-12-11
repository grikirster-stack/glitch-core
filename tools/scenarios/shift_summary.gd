extends ScenarioBase
## Итог смены (docs/adr/0016-come-back.md, этап В2): у четырёх минут смены есть конец.
##  * тихая смена — на рассвете только «Смена N»: одни рыбки рассвета итогом не считаются;
##  * успел что-то — строка «За смену: рыбок +8 · выкопано 7 · руды 2 · сделано 1 · теней 1.»;
##    счёт начинается заново, следующая тихая смена молчит;
##  * хозяйство: итог вчерашней смены больше прежнего лучшего — «Рекорд хозяйства: +7 рыбок за
##    смену!»; меньше — тишина; снова больше — рекорд с прошлым числом;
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
	_quiet()
	_busy()
	_record()
	_board_and_save()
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


func _quiet() -> void:
	var day0: int = Game.day_number
	_dawn()
	ok("тихая смена: на рассвете — «Смена N», итога нет (одни рыбки рассвета не в счёт)",
			Game.day_number == day0 + 1 and note_has("Смена %d" % Game.day_number) and not note_has("За смену"))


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
	var want: String = "За смену: рыбок +%d · выкопано 7 · руды 2 · сделано 1 · теней 1." % (5 + Game.FISH_DAWN)
	ok("успел за смену — на рассвете строка итога, рыбки рассвета в ней", note_has(want), _notes())
	ok("счёт начат заново", Game.shift_counts().is_empty(), str(Game.shift_counts()))
	_dawn()
	ok("следующая тихая смена молчит", not note_has("За смену"), _notes())


func _record() -> void:
	Farm.state(_uid)
	Farm.note(_uid, "stall", 9)
	Farm.note(_uid, "pay", 2)
	_dawn()
	ok("хозяйство: +9 рыбок и 2 на зарплату — первый рекорд, +7", Farm.best(_uid) == 7
			and note_has("Рекорд хозяйства: +7 рыбок за смену!") and not note_has("Прошлый"), _notes())
	Farm.note(_uid, "stall", 5)
	_dawn()
	ok("смена слабее рекорда — про рекорд тишина, рекорд прежний", Farm.best(_uid) == 7 and not note_has("Рекорд"), _notes())
	Farm.note(_uid, "mail", 8)
	Farm.note(_uid, "fish", 4)
	Farm.note(_uid, "lost", 1)
	_dawn()
	ok("смена сильнее: почта 8, рыбалка 4, тени унесли 1 — рекорд +11, прошлый назван", Farm.best(_uid) == 11
			and note_has("Рекорд хозяйства: +11 рыбок за смену!") and note_has("Прошлый — +7."), _notes())
	_dawn()
	ok("пустая смена рекорд не трогает", Farm.best(_uid) == 11 and not note_has("Рекорд"))


func _board_and_save() -> void:
	var cell: Vector2i = World.beacon_cell + Vector2i(8, 0)
	var pail: MachineBase = put_machine("Pail", cell, 0)
	if pail != null and pail.has_method("stamp"):
		pail.call("stamp", player)
	var text: String = ""
	for row in FarmBoard.build(player)["summary"]:
		text += String(row[0]) + " | "
	ok("рекорд стоит на доске хозяйства", pail != null and text.contains("Рекорд смены: +11 рыбок"), text)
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
	ok("мастерская итог не считает", not note_has("За смену"), _notes())
	Game.shift_reset()


func _notes() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		parts.append(String(n.get("text", "")))
	return " | ".join(parts)
