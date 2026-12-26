extends ScenarioBase
## Карточка утра говорит о вражде и ярмарке (DayRecap, FarmBoard.recap_line). На рассвете в ленту
## приходит пять строк подряд, и про раунд — одна из них: на телефоне она живёт пять секунд.
##  * двора на ярмарке нет — строки нет; мирное время — место двора и очки за смену;
##  * вражда началась, раунд сыгран, вражда кончилась, сосед зовёт сам — каждое своей строкой;
##  * назавтра после вражды — снова место, а не вчерашний итог;
##  * гостю таблицу шлёт хост: пришла позже рассвета — строка на открытой карточке меняется;
##  * телефон лёжа, все семь итогов дня и строка вражды: карточка выше героя, слова на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
## Выручка смены по очкам: удочка, прилавок, почта, зарплаты (Fair.points, дело — пруд).
const PAY: Dictionary = {15: [4, 0, 0, 1], 18: [5, 0, 0, 1], 30: [6, 3, 0, 1]}
const FULL_DAY: Dictionary = {"fish": 35, "mined": 371, "ore": 32, "explored": 987, "placed": 18, "crafted": 6, "kills": 14}

var _uid: int = 0
var _own: int = 0
var _recap = null


func run() -> void:
	Game.rivalry_pilot = false
	Game.shift_in_scenario = true
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	_recap = UI.hud.day_recap
	await wait(0.2)
	_dawn()
	ok("двора на ярмарке нет — карточка о ней молчит", _recap.visible and not _recap.rival.visible, _shown())
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	if Game.fair.view(player).is_empty():
		_done()
		return
	_own = Game.fair.view(player)["id"]
	_peace()
	_feud()
	_called()
	_guest()
	await _phone()
	_done()


func _done() -> void:
	Workers.local_crew = []
	Game.fair.depart(player)
	Game.shift_in_scenario = false
	Game.shift_reset()
	UI.hud.clear_notes()
	player.invuln = 0.0
	finish()


func _peace() -> void:
	_book([18, 18, 18])
	_shift(18, 15)
	ok("мирное время — место двора и очки за смену", _shown() == "Ярмарка: место 1 из 3 · за смену 18 очк.", _shown())


func _feud() -> void:
	_book([18, 18, 18])
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(18, 18)
	ok("вражда началась на этом рассвете — с кем и что сегодня первый раунд",
			_shown() == "Вражда началась · Снежок. Сегодня первый раунд", _shown())
	_shift(30, 18)
	ok("раунд сыгран — очки обоих и победы", _shown() == "Вражда · Снежок: очки 30–18, победы 1–0", _shown())
	_shift(30, 18)
	ok("вражда кончилась — итог", _shown() == "Вражда выиграна! Победы 2–0", _shown())
	_shift(30, 18)
	ok("назавтра — снова место, а не вчерашний итог", _shown().begins_with("Ярмарка: место 1 из 3"), _shown())
	_book([18, 18, 18])
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(18, 18)
	_shift(15, 18)
	_shift(15, 18)
	ok("проиграл — так и сказано", _shown() == "Вражда проиграна: победы 0–2", _shown())


func _called() -> void:
	_book([18, 18, 18], true)
	_shift(18, 18)
	ok("сосед зовёт сам — кто и где ответить", _shown() == "Снежок вызывает тебя на вражду — ответь в журнале", _shown())
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)


## Гость видит таблицу хоста. Рассвет пришёл раньше неё — на карточке вчерашнее, но только пока не придёт новая.
func _guest() -> void:
	_book([18, 18, 18])
	_shift(18, 18)
	var table: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(Game.fair.view(player)))
	var fresh: Dictionary = table.duplicate(true)
	for row in fresh["rows"]:
		if int(row["id"]) == _own:
			row["history"] = [18, 18, 30]
	fresh["history"] = [18, 18, 30]
	var role0: int = Net.role
	Net.role = Net.Role.CLIENT
	Game.fair.apply_view(table)
	_recap.sync_rival(UI.hud)
	var before: String = _shown()
	Game.fair.apply_view(fresh)
	_recap.sync_rival(UI.hud)
	var after: String = _shown()
	Net.role = role0
	ok("гостю таблица пришла позже рассвета — строка обновилась", before.contains("за смену 18 очк.")
			and after.contains("за смену 30 очк."), "%s → %s" % [before, after])


func _phone() -> void:
	_book([18, 18, 18])
	Game.fair.command(player, Fair.Act.INVITE, Fair.MERCHANT)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.MERCHANT)
	_shift(18, 18)
	_shift(30, 18)
	var language: String = Tr.language()
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	var bad: PackedStringArray = []
	UI.touch_on = true
	UI.force_canvas = Vector2(1280, 720)
	UI.set_ui_scale(2.0, false)
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		Game.day_report = {"day": Game.day_number - 1, "bonus": 3, "counts": FULL_DAY}
		await wait(0.1)
		var rect: Rect2 = _recap.get_rect()
		print("  %s: %s на %s · %s" % [lang, rect, UI.hud.size, _shown()])
		if not _recap.visible or not _recap.rival.visible or rect.end.y > UI.hud.size.y * 0.5 - 20.0 \
				or not Rect2(Vector2.ZERO, UI.hud.size).encloses(rect) or (lang != "ru" and has_cyrillic(_shown())):
			bad.append("%s: %s · %s" % [lang, rect, _shown()])
	Tr.set_language(language, false)
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	UI.set_ui_scale(scale0, false)
	ok("телефон лёжа: семь итогов дня и вражда помещаются над героем на шести языках", bad.is_empty(), " | ".join(bad))


## Книга ярмарки: у героя и обоих соседей сыграно по три смены. free — сосед может позвать сам.
func _book(history: Array, free: bool = false) -> void:
	var state: Dictionary = Game.fair.save_state()
	state["day"] = Game.day_number
	state["invited"] = []
	for yard in state["yards"]:
		yard["history"] = history.duplicate() if int(yard["id"]) != Fair.MERCHANT else [15, 15, 15]
		yard["cash"] = [0, 0, 0, 0]
		yard["ready"] = true
		yard["phase"] = Fair.Phase.FREE
		yard["target"] = 0
		yard["rounds"] = 0
		yard["wins"] = 0
		yard["losses"] = 0
		yard["result"] = Fair.Result.NONE
		for key in ["best", "called", "beat", "drill", "sum", "behind", "beaten"]:
			yard.erase(key)
		yard["calm"] = -Fair.BOT_CALL_EVERY if free else Game.day_number + 1000
	Game.fair.restore(state)


## Смена с выручкой на mine и snow очков — и настоящий рассвет.
func _shift(mine: int, snow: int) -> void:
	for pair in [[_uid, mine], [Fair.Sites.FISHER_UID, snow]]:
		var cash: Array = PAY[pair[1]]
		for lane in 4:
			if int(cash[lane]) > 0:
				Game.fair.record(pair[0], Fair.LANES[lane], int(cash[lane]))
	_dawn()


func _dawn() -> void:
	UI.hud.clear_notes()
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)
	_recap.refresh(UI.hud, 0.0)


func _shown() -> String:
	return _recap.rival.text if _recap.rival.visible else ""
