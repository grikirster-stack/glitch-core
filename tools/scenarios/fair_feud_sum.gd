extends ScenarioBase
## Ничья по победам решается суммой очков за вражду (#1516, ADR-034 «Вражда и мир»). Замер
## fair_yard_balance: между равными дворами вражда чаще кончалась ничьей — у пруда с прилавком три из
## четырёх, у трёх дел три-четыре из четырёх.
##  * 1–1 по победам, у героя больше очков за все раунды — победа, флажок, «…по сумме очков: 63–54…»;
##    у Снежка больше — поражение, флажок Снежку; три ровных раунда — ничья, флажков нет;
##  * во вражде при равных победах журнал пишет сумму; при 0–1 перед последним раундом — что победа в
##    раунде сравняет победы, а решит сумма; после вражды — «Победа · победы 1–1 · сумма очков 63–54»;
##  * у пары игроков сумма зеркальная, оба получают свою строку;
##  * вражда из старого файла, начатая без суммы, при равных победах кончается ничьей, как раньше;
##  * сумма — в личной таблице клиента и в файле мира, кривую не берём; строки влезают в ленту и в
##    журнал телефона на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const WON_FEED: String = "Вражда выиграна по сумме очков: %d–%d при победах %d–%d. Флажок — тебе."
const LOST_FEED: String = "Вражда проиграна по сумме очков: %d–%d при победах %d–%d. Флажок — сопернику."
const EVEN_BOARD: String = "При равных победах вражду решит сумма очков: сейчас %d–%d."
const LAST_BOARD: String = "Решающая смена: победа в раунде сравняет победы, а вражду решит сумма очков — сейчас %d–%d."
const RESULT_BOARD: String = "%s · победы %d–%d · сумма очков %d–%d"
## Выручка смены по очкам: удочка, прилавок, почта, зарплаты (Fair.points, дело — пруд).
const PAY: Dictionary = {0: [0, 0, 0, 0], 15: [4, 0, 0, 1], 18: [5, 0, 0, 1], 21: [6, 0, 0, 1], 30: [6, 3, 0, 1]}


class Guest:
	extends Node2D
	var net_uid: int
	var nick: String
	var dead := false
	var server_ghost := false
	var net_role := 0
	var told: Array = []

	func _init(uid: int, label: String) -> void:
		net_uid = uid
		nick = label

	func tell(message: String, _color: Color) -> void:
		told.append(message)


var _uid: int = 0
var _own: int = 0
var _saved: Dictionary = {}


func run() -> void:
	Game.rivalry_pilot = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	ok("записался на ярмарку", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	if Game.fair.view(player).is_empty():
		finish()
		return
	_own = Game.fair.view(player)["id"]
	_saved = Game.fair.save_state()
	ok("очки смен в замере: 0, 15, 18, 21, 30", Fair.points(PAY[0], 0) == 0 and Fair.points(PAY[15], 0) == 15
			and Fair.points(PAY[18], 0) == 18 and Fair.points(PAY[21], 0) == 21 and Fair.points(PAY[30], 0) == 30)
	_check_won()
	_check_lost()
	_check_last_round()
	_check_draw()
	_check_old_save()
	_check_book()
	_check_fit()
	Workers.local_crew = []
	Game.fair.command(player, Fair.Act.LEAVE)
	_check_pair()
	UI.hud.clear_notes()
	player.invuln = 0.0
	finish()


## 30–18, 15–18, 18–18: победы 1–1, сумма 63–54 — победа и флажок.
func _check_won() -> void:
	_start()
	_shift(30, 18)
	_shift(15, 18)
	ok("после двух раундов 1–1 — журнал пишет сумму: «…сейчас 45–36»", _wins() == [1, 1] and _board_has(EVEN_BOARD % [45, 36]),
			str(_wins()))
	UI.hud.clear_notes()
	_shift(18, 18)
	var view: Dictionary = Game.fair.view(player)
	ok("третий раунд вничью: победы 1–1, по сумме 63–54 — победа и флажок", int(view["result"]) == Fair.Result.WON
			and int(view["flags"]) == 1 and _snow_flags() == 0 and note_has(WON_FEED % [63, 54, 1, 1])
			and not note_has("Вражда вничью"), " | ".join(note_texts()))
	ok("в журнале после вражды — «Победа · победы 1–1 · сумма очков 63–54»", _board_has(RESULT_BOARD % ["Победа", 1, 1, 63, 54]))


## 21–18, 0–18, 18–18: победы 1–1, сумма 39–54 — поражение, флажок Снежку.
func _check_lost() -> void:
	_start()
	_shift(21, 18)
	_shift(0, 18)
	UI.hud.clear_notes()
	_shift(18, 18)
	var view: Dictionary = Game.fair.view(player)
	ok("победы 1–1, по сумме 39–54 — поражение, флажок Снежку", int(view["result"]) == Fair.Result.LOST
			and int(view["flags"]) == 0 and _snow_flags() == 1 and note_has(LOST_FEED % [39, 54, 1, 1]), " | ".join(note_texts()))


## 15–18, 18–18: перед последним раундом 0–1 — журнал говорит, что решит сумма; 30–18 — победа по сумме.
func _check_last_round() -> void:
	_start()
	_shift(15, 18)
	_shift(18, 18)
	ok("при 0–1 перед последним раундом: победа в раунде сравняет победы, решит сумма — сейчас 33–36",
			_wins() == [0, 1] and _board_has(LAST_BOARD % [33, 36]) and not _board_has("даст ничью во вражде"))
	_shift(30, 18)
	ok("выиграл последний раунд 30–18: победы 1–1, сумма 63–54 — победа", int(Game.fair.view(player)["result"]) == Fair.Result.WON)


## Три ровных раунда: победы 0–0, сумма 54–54 — ничья, флажков нет.
func _check_draw() -> void:
	_start()
	_shift(18, 18)
	_shift(18, 18)
	UI.hud.clear_notes()
	_shift(18, 18)
	ok("три ровных раунда, сумма 54–54 — ничья, флажков нет", int(Game.fair.view(player)["result"]) == Fair.Result.DRAW
			and int(Game.fair.view(player)["flags"]) == 0 and _snow_flags() == 0 and note_has("Вражда вничью"), " | ".join(note_texts()))
	ok("после ничьей строки о сумме в журнале нет", not _board_has("сумма очков"))


## Вражда из старого файла: два раунда сыграны, суммы нет — при равных победах ничья, как раньше.
func _check_old_save() -> void:
	_start()
	_shift(30, 18)
	_shift(15, 18)
	var state: Dictionary = Game.fair.save_state()
	for yard in state["yards"]:
		yard.erase("sum")
	Game.fair.restore(state)
	ok("старый файл: суммы нет — строки о ней в журнале нет", not Game.fair.view(player).has("sum")
			and not _board_has("сумма очков"))
	_shift(18, 18)
	ok("и при равных победах ничья, как раньше", int(Game.fair.view(player)["result"]) == Fair.Result.DRAW)


func _check_book() -> void:
	_start()
	_shift(30, 18)
	var snapshot: Dictionary = NetCodec.decode_fair(NetCodec.encode_fair(Game.fair.view(player)))
	ok("личная таблица клиента несёт сумму и проходит проверку", snapshot.get("sum") == [30, 18] and Fair._valid(snapshot))
	var world: Dictionary = Save.decode(Save.encode(Save.gather()))
	ok("сумма — в файле мира: после загрузки та же", Save.apply(world) and Game.fair.view(player).get("sum") == [30, 18])
	var book: Dictionary = Game.fair._yards[_own].duplicate(true)
	var broken: Array = []
	for bad in [[30], [30, 18, 5], [-1, 18], ["30", 18], 30]:
		var copy: Dictionary = book.duplicate(true)
		copy["sum"] = bad
		broken.append(copy)
	ok("кривую сумму из файла не берём", Fair._valid(book) and broken.all(func(y: Dictionary) -> bool: return not Fair._valid(y)))
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)


## Пара игроков: Аня выиграла по сумме у Веры — у Веры зеркальная сумма и строка о поражении.
func _check_pair() -> void:
	var initial_role: int = Net.role
	var initial_uid: int = player.net_uid
	var initial_players: Array = Game.players
	var anya := Guest.new(7501, "Аня")
	var vera := Guest.new(7502, "Вера")
	Net.role = Net.Role.HOST
	Game.players = [player, anya, vera]
	player.net_uid = 7500
	Game.fair = Fair.new()
	var joined: bool = Game.fair.command(player, Fair.Act.JOIN)["ok"] and Game.fair.command(anya, Fair.Act.JOIN)["ok"] \
			and Game.fair.command(vera, Fair.Act.JOIN)["ok"]
	ok("три двора записались", joined)
	if joined:
		var a: int = Game.fair.view(anya)["id"]
		var v: int = Game.fair.view(vera)["id"]
		_pair_dawn()
		Game.fair.command(anya, Fair.Act.INVITE, v)
		Game.fair.command(vera, Fair.Act.ACCEPT, a)
		_pair_dawn()
		for round in [[30, 18], [15, 18], [18, 18]]:
			_pay(anya.net_uid, round[0])
			_pay(vera.net_uid, round[1])
			if round[0] == 18:
				anya.told.clear()
				vera.told.clear()
			_pair_dawn()
		var anya_view: Dictionary = Game.fair.view(anya)
		var vera_view: Dictionary = Game.fair.view(vera)
		ok("Аня выиграла по сумме 63–54, у Веры зеркально 54–63", int(anya_view["result"]) == Fair.Result.WON
				and int(vera_view["result"]) == Fair.Result.LOST and anya_view.get("sum") == [63, 54]
				and vera_view.get("sum") == [54, 63] and int(anya_view["flags"]) == 1 and int(vera_view["flags"]) == 0)
		ok("обе получили свою строку", _told(anya, WON_FEED % [63, 54, 1, 1]) and _told(vera, LOST_FEED % [54, 63, 1, 1]),
				"%s || %s" % [str(anya.told), str(vera.told)])
	Net.role = initial_role
	player.net_uid = initial_uid
	Game.players = initial_players
	Game.fair = Fair.new()
	anya.free()
	vera.free()


func _check_fit() -> void:
	_start()
	_shift(30, 18)
	_shift(15, 18)
	_phone_fit(Tr.s(EVEN_BOARD) % [45, 36], "строка «При равных победах…»")
	Game.fair.command(player, Fair.Act.PEACE, Fair.ANGLER)
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for line in [WON_FEED, LOST_FEED]:
			var shown: String = Tr.shown(Tr.pack(line, [99, 99, 1, 1]))
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				wide.append("%s: %s" % [lang, shown])
		for line in [EVEN_BOARD, LAST_BOARD]:
			if lang != "ru" and has_cyrillic(Tr.s(line)):
				wide.append("%s: %s" % [lang, Tr.s(line)])
	Tr.set_language(language, false)
	ok("итоги по сумме влезают в ленту, строки журнала переведены на шести языках", wide.is_empty(), " | ".join(wide))


## Новая вражда со Снежком: у героя и Снежка по три смены по 18, вызов, согласие, рассвет.
func _start() -> void:
	var fixture: Dictionary = _saved.duplicate(true)
	fixture["invited"] = []
	fixture["day"] = Game.day_number
	for yard in fixture["yards"]:
		var id: int = yard["id"]
		yard["history"] = [] if id == Fair.MERCHANT else [18, 18, 18]
		yard["cash"] = [0, 0, 0, 0]
		yard["ready"] = true
		yard["phase"] = Fair.Phase.FREE
		yard["target"] = 0
		yard["rounds"] = 0
		yard["wins"] = 0
		yard["losses"] = 0
		yard["result"] = Fair.Result.NONE
		yard["flags"] = 0
		for key in ["best", "called", "beat", "drill", "sum", "behind", "beaten"]:
			yard.erase(key)
		yard["calm"] = Game.day_number + 1000
	Game.fair.restore(fixture)
	Game.fair.command(player, Fair.Act.INVITE, Fair.ANGLER)
	Game.fair.command(player, Fair.Act.ACCEPT, Fair.ANGLER)
	_shift(18, 18, false)


## Смена с выручкой на mine и snow очков — и рассвет; round — смена вражды (иначе рассвет её начинает).
func _shift(mine: int, snow: int, _round: bool = true) -> void:
	_pay(_uid, mine)
	_pay(Fair.Sites.FISHER_UID, snow)
	Game.fair._yards[_own]["calm"] = Game.day_number + 1000
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _pay(uid: int, score: int) -> void:
	var cash: Array = PAY[score]
	for lane in 4:
		if int(cash[lane]) > 0:
			Game.fair.record(uid, Fair.LANES[lane], int(cash[lane]))


func _pair_dawn() -> void:
	for id in Game.fair._members.values():
		Game.fair._yards[id]["calm"] = Game.day_number + 1000
	Game.day_number += 1
	Game.fair.dawn(Game.day_number)


func _told(guest: Guest, text: String) -> bool:
	for message in guest.told:
		if Tr.shown(String(message)) == text:
			return true
	return false


func _wins() -> Array:
	var view: Dictionary = Game.fair.view(player)
	return [int(view["wins"]), int(view["losses"])]


func _snow_flags() -> int:
	return int(Game.fair._yards[Fair.ANGLER]["flags"])


func _board_has(phrase: String) -> bool:
	for section in FarmBoard.build(player)["sections"]:
		for row in section["rows"]:
			if String(row["text"]).contains(phrase):
				return true
	return false


## Строка журнала целиком видна на телефоне при 150 %: шесть языков, лёжа и стоя. Сумма в строке —
## числа, поэтому переведённую строку ищем по шаблону на каждом языке.
func _phone_fit(_russian: String, what: String) -> void:
	var journal: JournalPanel = UI.journal
	var previous_language: String = Tr.language()
	var previous_touch: bool = UI.touch_on
	var previous_canvas: Vector2 = UI.force_canvas
	var previous_scale: float = UI.ui_scale
	var missing: PackedStringArray = []
	UI.touch_on = true
	journal.open()
	journal.show_page(JournalPanel.PAGE_FARM)
	for screen in [Vector2(1600, 720), Vector2(720, 1600)]:
		UI.force_canvas = screen
		UI.ui_scale = 1.5
		for language in Tr.languages():
			Tr.set_language(language, false)
			journal.refresh_board()
			if not _hint_fits(journal, Tr.s(EVEN_BOARD) % [45, 36]):
				missing.append("%s, %s" % [str(screen), language])
	Tr.set_language(previous_language, false)
	UI.touch_on = previous_touch
	UI.force_canvas = previous_canvas
	UI.ui_scale = previous_scale
	journal.close()
	ok("%s целиком видна в журнале телефона при 150 %% на шести языках" % what, missing.is_empty(), ", ".join(missing))


func _hint_fits(journal: JournalPanel, phrase: String) -> bool:
	journal.farm_scroll = 0
	journal.farm_placed()
	for scroll in range(journal.farm_max_scroll() + 1):
		journal.farm_scroll = scroll
		for placed in journal.farm_placed():
			var line: Dictionary = journal._farm_lines[placed["i"]]
			if line["kind"] == "hint" and String(line["row"]["text"]).contains(phrase):
				return journal._block("rows").grow(0.5).encloses(placed["rect"])
	return false
