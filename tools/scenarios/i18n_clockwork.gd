extends ScenarioBase
## Язык игры, этап Л1б (docs/adr/0013-localization.md): заводной котик по-английски — окно
## пульта, перфокарты и плашка у пульта.
##  * по-русски ответы пульта прежние; число в «Лента полна…» — Balance.CLOCKWORK_TAPE; ответ
##    на «пуск» ленты, которую котик не понял (RUN_NO), — слово в слово то, что говорит котик,
##    и строка «как починить»: и по-русски, и по-английски;
##  * слова команд и причин отказа переведены все и не совпадают; объяснение команды начинается
##    со слова, которое написано на её кнопке;
##  * лента в файле мира, в коде карты и в журнале пишется прежними русскими словами — окно
##    показывает их перевод;
##  * плашка у пульта — пустая лента, лента, «идёт», «готово», каждый отказ и «не понимаю» —
##    по-английски и влезает в плашку ПК вместе с хвостом « · [X] — забрать»;
##  * облачко котика: «Can't: wall», «Don't understand: no “end”»;
##  * строка состояния окна во всех состояниях — целыми английскими фразами и не длиннее
##    своего места на ПК, на телефоне лёжа и стоя;
##  * пульт отвечает окну русским ключом, а окно показывает перевод: пустая и полная лента,
##    «иначе» вне «если», третий блок внутрь, блоку нет места, неудачный пуск, образец груза;
##    герою клиента хост отвечает не на своём языке;
##  * перфокарты: пустой список, запись, строка о карте, код, вставка, «в мир», «взять себе»,
##    «на ленту», «стереть» — по-английски; на карте лента по-прежнему русскими словами;
##  * подписи кнопок окна, списка карт и выбора образца влезают в кнопки на ПК, на телефоне
##    лёжа и стоя; заголовки и подвал — в своё место;
##  * ответ окна читается целиком на обоих языках: лёжа он — одна строка, в узком окне стоя —
##    до двух, и верхняя не ложится на строку состояния; заголовок выбора образца — одной
##    строкой или двумя мелким кеглем;
##  * в конце язык снова русский, и окно — русское.

const EN: String = "en"
const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const REPEAT: int = ClockworkConsole.Cmd.REPEAT
const IF: int = ClockworkConsole.Cmd.IF
const ELSE: int = ClockworkConsole.Cmd.ELSE
const END: int = ClockworkConsole.Cmd.END
const PLACE: int = ClockworkConsole.Cmd.PLACE
const RUN: int = ClockworkConsole.St.RUN
const DONE: int = ClockworkConsole.St.DONE
const FAIL: int = ClockworkConsole.St.FAIL
const WALL: int = ClockworkConsole.Why.WALL
const OPEN: int = ClockworkConsole.Why.OPEN
const STRAY_END: int = ClockworkConsole.Why.STRAY_END
const STRAY_ELSE: int = ClockworkConsole.Why.STRAY_ELSE
const NESTED: int = ClockworkConsole.Why.NESTED
const ACT_RUN: int = ClockworkConsole.ACT_RUN
const ACT_WANT: int = ClockworkConsole.ACT_WANT
const ACT_INSERT: int = ClockworkConsole.ACT_INSERT
## Вещь с переведённым названием — образец груза: «Доски» — «Planks».
const PLANKS: int = IDs.I.PLANKS
## Ширина текста в плашке ПК (как в hint_fit): подсказке — 584 px.
const PLATE_W: float = 584.0
## Ленты, которые котик не понимает: причина и слова ленты.
const BROKEN: Array = [[OPEN, "повтори 3 шаг"], [STRAY_END, "шаг конец"], [STRAY_ELSE, "шаг иначе"],
		[NESTED, "повтори 2 пока если шаг конец конец конец"]]
## Заголовки выбора образца: вещи в рюкзаке есть — и рюкзак пуст.
const PICK_TITLES: Array = ["Что брать из сундука? Покажи котику вещь из рюкзака",
		"В рюкзаке пусто: показать нечего. Положи туда вещь — и покажи её котику"]
## Слова команд по-английски — по номерам команд (ClockworkConsole.Cmd).
const WORDS: Array = ["", "step", "turn", "wait", "up", "down", "take", "put", "repeat", "while", "if", "else", "end",
		"paint", "place", "dig", "kick", "delve"]


## Герой клиента сетевого мира: у него свой пир и рюкзак.
class Guest:
	extends Node
	var peer_id: int = 7
	var inv = null


var _o: Vector2i = Vector2i.ZERO
var _m: ClockworkConsole = null
var _w: ClockworkPanel = null
var _font: Font = null
var _small: int = 14
var _body: int = 18


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_font = ThemeDB.fallback_font
	_small = int(UI.FONT["small"])
	_body = int(UI.FONT["body"])
	_o = Vector2i(World.W / 2 - 70, 6)
	clear_box(_o - Vector2i(4, 4), 30, 12)
	for x in range(_o.x - 2, _o.x + 10):
		World.set_tile(x, _o.y + 1, IDs.T.STONE)
	ClockworkCards.save_mine([])
	Game.set_world_cards([])
	_m = put_machine("Clockwork", _o, 0) as ClockworkConsole
	ok("пульт стоит, язык — русский", _m != null and Tr.language() == Tr.SOURCE)
	if _m == null:
		finish()
		return
	stand_at_cell(_m.cell)
	await wait(0.2)
	UI.open_clockwork(_m)
	_w = UI.clockwork
	var planks_was: int = player.inv.count_of(PLANKS)
	_russian()
	Tr.set_language(EN, false)
	_words()
	_file_words()
	_plate()
	_status()
	_answers()
	_want()
	_cards()
	_labels()
	_read_whole()
	# --- Назад, на русский: то же окно показывает русские слова.
	Tr.set_language(Tr.SOURCE, false)
	_m.clear_tape()
	UI.open_clockwork(_m)
	_w.set_caret(0)
	_w.press("run")
	ok("в конце язык снова исходный, и окно — русское", Tr.language() == Tr.SOURCE and _w.note == ClockworkConsole.SAY_EMPTY
			and _w.want_label() == "БЕРЁТ: ЛЮБОЕ" and _m.logic_hint() == "Пульт: лента пуста · [E] — собрать"
			and ClockworkConsole.cmd_word(STEP) == "шаг", "%s | %s | %s" % [_w.note, _w.want_label(), _m.logic_hint()])
	_w.press("close")
	player.inv.remove_id(PLANKS, maxi(0, player.inv.count_of(PLANKS) - planks_was))
	ClockworkCards.save_mine([])
	Game.set_world_cards([])
	clear_input()
	finish()


# ------------------------------------------------------------------ ПО-РУССКИ

func _russian() -> void:
	ok("«Лента полна»: число в строке — предел ленты; строка без подстановки — ключ и для окна клиента",
			ClockworkConsole.SAY_FULL == "Лента полна: на ней %d команд." % Balance.CLOCKWORK_TAPE, ClockworkConsole.SAY_FULL)
	var off: PackedStringArray = _run_no_off()
	ok("по-русски: ответ на «пуск» ленты, которую котик не понял, — что он сказал и как её починить; причин четыре",
			off.is_empty() and ClockworkConsole.RUN_NO.size() == BROKEN.size()
			and ClockworkConsole.RUN_NO.keys() == ClockworkConsole.WHY_FIX.keys(), " | ".join(off))
	off = _words_off()
	ok("по-русски: слова команд и причин отказа не совпадают, объяснение команды начинается с её слова", off.is_empty(),
			" | ".join(off))
	off = _notes_off() + _titles_off()
	ok("по-русски: ответы окна (%d) и заголовок выбора образца читаются целиком — и в узком окне стоя" % _notes().size(),
			off.is_empty(), "%d: %s" % [off.size(), " | ".join(off.slice(0, 4))])


## Чем ответ на «пуск» расходится с частями, из которых он сложен, — на языке игры.
func _run_no_off() -> PackedStringArray:
	var off: PackedStringArray = PackedStringArray()
	for row in BROKEN:
		var why: int = int(row[0])
		_m.set_tape(String(row[1]))
		var said: String = _m.net_cmd(player, ACT_RUN, 0)
		var parts: String = "%s. %s" % [_m.refusal_text(), Tr.s(String(ClockworkConsole.WHY_FIX.get(why, "")))]
		if _m.state != FAIL or _m.why != why or not ClockworkConsole.is_syntax(why) \
				or said != String(ClockworkConsole.RUN_NO.get(why, "")) or Tr.s(said) != parts:
			off.append("«%s»: причина %d, ответ «%s», по частям «%s»" % [row[1], _m.why, Tr.s(said), parts])
	_m.clear_tape()
	return off


## Что не так со словами команд и причин на языке игры: пустое, повтор, объяснение не с того слова.
func _words_off() -> PackedStringArray:
	var off: PackedStringArray = PackedStringArray()
	var seen: PackedStringArray = PackedStringArray()
	for c in range(1, ClockworkConsole.Cmd.size()):
		var word: String = ClockworkConsole.cmd_word(c)
		var help: String = ClockworkConsole.cmd_help(c)
		if word == "" or seen.has(word):
			off.append("команда %d — «%s»" % [c, word])
		seen.append(word)
		if not help.begins_with(word.substr(0, 1).to_upper() + word.substr(1) + " ") or help.contains("%"):
			off.append("объяснение «%s» — «%s»" % [word, help])
	seen = PackedStringArray()
	for reason in range(1, ClockworkConsole.WHY_TEXT.size()):
		var text: String = ClockworkConsole.why_word(reason)
		if text == "" or seen.has(text):
			off.append("причина %d — «%s»" % [reason, text])
		seen.append(text)
	return off


# ------------------------------------------------------------------ СЛОВА

func _words() -> void:
	var words: Array = [""]
	var left: PackedStringArray = PackedStringArray()
	for c in range(1, ClockworkConsole.Cmd.size()):
		words.append(ClockworkConsole.cmd_word(c))
		if has_cyrillic(ClockworkConsole.cmd_word(c)) or has_cyrillic(ClockworkConsole.cmd_help(c)):
			left.append(ClockworkConsole.cmd_word(c))
	for reason in range(1, ClockworkConsole.WHY_TEXT.size()):
		if has_cyrillic(ClockworkConsole.why_word(reason)):
			left.append(ClockworkConsole.why_word(reason))
	ok("по-английски: семнадцать команд зовутся step, turn, wait … dig, kick, delve; русских слов нет ни у команд, ни у причин отказа",
			words == WORDS and left.is_empty(), "%s | %s" % [str(words), " | ".join(left)])
	var off: PackedStringArray = _words_off()
	ok("по-английски: слова команд и причин не совпадают, объяснение команды начинается со слова на её кнопке",
			off.is_empty() and ClockworkConsole.cmd_help(ClockworkConsole.Cmd.DOWN).contains(str(Balance.CLOCKWORK_DROP))
			and ClockworkConsole.cmd_help(ClockworkConsole.Cmd.TAKE).contains(str(Balance.CLOCKWORK_CARRY)), " | ".join(off))
	off = _run_no_off()
	ok("по-английски: ответ на «пуск» непонятой ленты слово в слово сложен из облачка котика и строки «как починить»",
			off.is_empty() and not has_cyrillic(Tr.s(String(ClockworkConsole.RUN_NO[OPEN]))), " | ".join(off))


func _file_words() -> void:
	_m.set_tape("повтори 3 шаг конец кругом")
	var card: Dictionary = ClockworkCards.of_console(_m, "Кира")
	ok("лента в файле мира, в коде карты и в журнале — прежними русскими словами, а окно показывает перевод",
			_m.tape_text() == "повтори 3, шаг, конец, кругом" and ClockworkCards.text(card) == "повтори 3, шаг, конец, кругом"
			and ClockworkCards.shown_text(card) == "repeat 3, step, end, turn"
			and ClockworkConsole.cell_text(ClockworkConsole.rep(3)) == "повтори 3"
			and ClockworkConsole.cell_shown(ClockworkConsole.rep(3)) == "repeat 3"
			and ClockworkCards.same(ClockworkCards.decode(ClockworkCards.encode(card)), card),
			"%s | %s" % [_m.tape_text(), ClockworkCards.shown_text(card)])
	_m.clear_tape()


# ------------------------------------------------------------------ ПЛАШКА И ОБЛАЧКО

func _plate() -> void:
	var hud: HUD = UI.hud
	var probe: MachineBase = MachineBase.create("Clockwork")
	var cut: PackedStringArray = PackedStringArray()
	var seen: int = 0
	var widest: float = 0.0
	for h in HintCatalog.hints("Clockwork", probe, WormPets.uid_of(player)):
		seen += 1
		var full: String = String(h) + HUD.HINT_PICKUP_TAIL
		widest = maxf(widest, hud._tw(full, _body))
		if has_cyrillic(String(h)) or hud._fit_text(full, _body, PLATE_W) != full:
			cut.append("«%s» — %d px" % [h, int(hud._tw(full, _body))])
	probe.free()
	ok("плашка у пульта по-английски: пустая и полная лента, «идёт», «готово» и каждый отказ (%d строк) влезают в плашку ПК с хвостом «[X] — забрать»" % seen,
			cut.is_empty() and seen == 4 + ClockworkConsole.WHY_TEXT.size() - 1,
			"самая длинная — %.0f px из %.0f; %d: %s" % [widest, PLATE_W, cut.size(), " | ".join(cut.slice(0, 4))])
	var empty: String = _m.logic_hint()
	_m.set_tape([STEP, STEP, STEP])
	var idle: String = _m.logic_hint()
	_m.state = RUN
	_m.cur = 0
	var going: String = _m.logic_hint()
	_m.state = DONE
	var done_hint: String = _m.logic_hint()
	_m.state = FAIL
	_m.why = WALL
	var cant: String = _m.logic_hint()
	var cloud: String = _m.refusal_text()
	var line: String = _m.status_text()
	_m.why = OPEN
	var lost: String = _m.logic_hint()
	var cloud_lost: String = _m.refusal_text()
	_m.stop()
	ok("плашка: «Console: the tape is empty», «commands — 3», «running: command 1 of 3», «done»",
			empty == "Console: the tape is empty · [E] — build it" and idle == "Console: commands — 3 · [E] — tape and run"
			and going == "Console: running: command 1 of 3 · [E] — tape" and done_hint == "Console: done · [E] — tape",
			"%s | %s | %s | %s" % [empty, idle, going, done_hint])
	ok("отказ: «не могу» — can't, «не понимаю» — don't understand: в плашке, в облачке котика и в строке состояния",
			cant == "Console: can't — wall · [E] — tape" and lost == "Console: don't understand the tape · [E] — fix it"
			and cloud == "Can't: wall" and cloud_lost == "Don't understand: no “end”"
			and line == "can't: wall (command 1 — “step”)", "%s | %s | %s | %s | %s" % [cant, lost, cloud, cloud_lost, line])


# ------------------------------------------------------------------ СТРОКА СОСТОЯНИЯ

func _status() -> void:
	_m.clear_tape()
	_w.set_caret(0)
	var empty: String = _w.status_line()
	_m.set_tape("повтори 3 шаг конец")
	_w.set_caret(3)
	var idle: String = _w.status_line()
	_w.set_caret(1)
	var reps: String = _w.status_line()
	_m.state = RUN
	_m.cur = 1
	var going: String = _w.status_line()
	_m.state = DONE
	var done_line: String = _w.status_line()
	_m.state = FAIL
	_m.why = WALL
	var cant: String = _w.status_line()
	_m.why = OPEN
	_m.cur = 0
	var lost: String = _w.status_line()
	_m.stop()
	ok("строка состояния: пустая лента, лента, число повторов — целыми английскими фразами",
			empty == "The tape is empty. " + Tr.s("Нажимай команды — они встают в ленту по порядку.")
			and idle == "Commands — 3. " + Tr.s("«Пуск» — котик выполнит их по порядку.")
			and reps.begins_with("Commands — 3. Repeats — 3: ") and not has_cyrillic(empty + idle + reps),
			"%s | %s | %s" % [empty, idle, reps])
	ok("строка состояния: «идёт», «готово», «не могу» и «не понимаю» — тоже",
			going == "Running: command 2 of 3." and done_line.begins_with("Done: the tape ran to the end. ")
			and cant.begins_with("Can't: wall (command 2 — “step”). ")
			and lost == "Don't understand: no “end” (command 1 — “repeat”). " + Tr.s(String(ClockworkConsole.WHY_FIX[OPEN]))
			and not has_cyrillic(going + done_line + cant + lost), "%s | %s | %s | %s" % [going, done_line, cant, lost])
	# Все состояния с самыми длинными числами: строка не длиннее места, которое ей даёт окно.
	var full: Array = []
	for i in Balance.CLOCKWORK_TAPE - 1:
		full.append(STEP)
	full.append(PLACE)
	_m.set_tape(full)
	var lines: Array = []
	_w.set_caret(Balance.CLOCKWORK_TAPE)
	lines.append(_w.status_line())
	_m.cur = Balance.CLOCKWORK_TAPE - 1
	for st in [RUN, DONE]:
		_m.state = st
		lines.append(_w.status_line())
	_m.state = FAIL
	for reason in range(1, ClockworkConsole.WHY_TEXT.size()):
		_m.why = reason
		lines.append(_w.status_line())
	_m.stop()
	_m.set_tape([ClockworkConsole.rep(ClockworkConsole.REP_MAX), END])
	_w.set_caret(1)
	lines.append(_w.status_line())
	_m.clear_tape()
	var tall: PackedStringArray = PackedStringArray()
	var most: int = 0
	for lay in _layouts():
		var room: Rect2 = ClockworkPanel.layout(Rect2(Vector2(10.0, 10.0), lay[0]), bool(lay[1]), bool(lay[2]))["status"]
		var fit: int = clampi(int(room.size.y / _font.get_height(_body)), 1, 3)
		for text in lines:
			var n: int = text_lines(_font, String(text), room.size.x, _body)
			most = maxi(most, n)
			if has_cyrillic(String(text)) or n > fit:
				tall.append("%s: «%s» — строк %d из %d" % [lay[3], text, n, fit])
	ok("строка состояния во всех состояниях (%d строк) по-английски и не длиннее своего места в трёх раскладках" % lines.size(),
			tall.is_empty() and lines.size() == 4 + ClockworkConsole.WHY_TEXT.size() - 1,
			"строк не больше %d; %d: %s" % [most, tall.size(), " | ".join(tall.slice(0, 3))])


# ------------------------------------------------------------------ ОТВЕТЫ ОКНА

func _answers() -> void:
	_m.clear_tape()
	_w.set_caret(0)
	_w.press("run")
	ok("пустая лента: пульт отвечает русским ключом, а окно показывает его перевод", _w.visible
			and _m.net_cmd(player, ACT_RUN, 0) == ClockworkConsole.SAY_EMPTY and has_cyrillic(ClockworkConsole.SAY_EMPTY)
			and _w.note == Tr.s(ClockworkConsole.SAY_EMPTY) and _w.note.begins_with("The tape is empty"), _w.note)
	_w.press("cmd:%d" % ELSE)
	var stray: String = _w.note
	_w.press("cmd:%d" % STEP)
	ok("«иначе» вне «если» не встаёт — окно говорит почему; команда встала — окно говорит, что она делает",
			stray == Tr.s(String(ClockworkConsole.WHY_FIX[STRAY_ELSE])) and not has_cyrillic(stray) and _m.tape_text() == "шаг"
			and _w.note == ClockworkConsole.cmd_help(STEP) and _w.note.begins_with("Step "), "%s | %s" % [stray, _w.note])
	for i in Balance.CLOCKWORK_TAPE - 1:
		_w.press("cmd:%d" % STEP)
	_w.press("cmd:%d" % TURN)
	var full: String = _w.note
	_w.press("erase")
	_w.press("cmd:%d" % REPEAT)
	ok("полная лента и блок, которому не хватило места: ответы — по-английски, число команд — то же",
			full == Tr.s(ClockworkConsole.SAY_FULL) and full.contains(str(Balance.CLOCKWORK_TAPE)) and not has_cyrillic(full)
			and _w.note == Tr.s(ClockworkConsole.SAY_NO_ROOM) and not has_cyrillic(_w.note)
			and _m.tape_len() == Balance.CLOCKWORK_TAPE - 1, "%s | %s" % [full, _w.note])
	_m.set_tape("повтори 2 шаг пока конец конец")
	_w.set_caret(3)
	_w.press("cmd:%d" % IF)
	var deep: String = _w.note
	_m.set_tape("повтори 3 шаг конец")
	_w.set_caret(1)
	_w.press("slot:0")
	ok("третий блок внутрь не встаёт, а тап по «повтори» прибавляет круг — и об этом окно говорит по-английски",
			deep == Tr.s(String(ClockworkConsole.WHY_FIX[NESTED])) and not has_cyrillic(deep) and _m.reps_at(0) == 4
			and _w.note.begins_with("Repeats — 4.") and not has_cyrillic(_w.note), "%s | %s" % [deep, _w.note])
	# Лента, которую котик не понял (такую окном не собрать — она из файла мира).
	_m.set_tape("шаг конец")
	_w.press("run")
	ok("неудачный пуск: окно остаётся и говорит, что сказал котик и как починить ленту", _w.visible and _m.state == FAIL
			and _w.note == Tr.s(String(ClockworkConsole.RUN_NO[STRAY_END])) and _w.note.begins_with("Don't understand: ")
			and _w.status_line().begins_with(_m.refusal_text() + " (command 2 — “end”). ") and not has_cyrillic(_w.note + _w.status_line()),
			"%s | %s" % [_w.note, _w.status_line()])
	ok("«конец» отдельно не ставят, чужой команды нет: и эти ответы пульта — ключи с переводом",
			_m.net_cmd(player, ACT_INSERT, ClockworkConsole.insert_arg(0, END)) == ClockworkConsole.SAY_END_ALONE
			and _m.net_cmd(player, ACT_INSERT, ClockworkConsole.insert_arg(0, 0)) == ClockworkConsole.SAY_UNKNOWN
			and not has_cyrillic(Tr.s(ClockworkConsole.SAY_END_ALONE) + Tr.s(ClockworkConsole.SAY_UNKNOWN)),
			"%s | %s" % [Tr.s(ClockworkConsole.SAY_END_ALONE), Tr.s(ClockworkConsole.SAY_UNKNOWN)])
	_m.clear_tape()


# ------------------------------------------------------------------ ОБРАЗЕЦ ГРУЗА

func _want() -> void:
	player.inv.add(PLANKS, 2)
	var slot: int = slot_of(PLANKS)
	var any0: String = _w.want_label()
	_w.press("want")
	var open_ok: bool = _w.picking and _w.buttons().has("pick:%d" % slot)
	_w.press("pick:%d" % slot)
	ok("образец груза: на кнопке «TAKES: ANY», после выбора — название вещи на языке игрока; окно и строка состояния — тоже",
			any0 == "TAKES: ANY" and open_ok and not _w.picking and _m.want_id == PLANKS and _w.want_label() == "TAKES: planks"
			and _w.note == "The kitty takes only: planks." and _w.status_line().ends_with(" Takes only: planks."),
			"%s | %s | %s | %s" % [any0, _w.want_label(), _w.note, _w.status_line()])
	_m.hold_id = PLANKS
	_m.hold_n = 2
	var held: String = _w.status_line()
	_m.hold_n = 0
	_m.hold_id = IDs.I.NONE
	# Герою клиента отвечает хост, а язык у гостя свой: строка с подставленным словом идёт
	# Tr.pack — её переведёт гость, а не хозяин мира.
	var guest: Guest = Guest.new()
	guest.inv = player.inv
	var to_guest: String = _m.net_cmd(guest, ACT_WANT, slot)
	var no_item: String = _m.net_cmd(guest, ACT_WANT, _free_slot())
	guest.free()
	ok("что у котика в лапах — словами на языке игрока; герою клиента хост отвечает не на своём языке",
			held.ends_with(" In its paws: planks × 2.") and Tr.packed(to_guest) and Tr.shown(to_guest) == "The kitty takes only: planks."
			and no_item == ClockworkConsole.SAY_WANT_EMPTY, "%s | %s | %s" % [held, to_guest, no_item])
	_w.press("want")
	_w.press("pick:any")
	ok("«любое» снимает образец: ответ пульта — ключ, окно показывает перевод", _m.want_id == IDs.I.NONE
			and _w.want_label() == "TAKES: ANY" and _w.note == Tr.s(ClockworkConsole.SAY_WANT_ANY) and not has_cyrillic(_w.note), _w.note)
	player.inv.remove_id(PLANKS, 2)


# ------------------------------------------------------------------ ПЕРФОКАРТЫ

func _cards() -> void:
	var nick: String = String(player.nick) if String(player.nick) != "" else "kitty"
	_m.clear_tape()
	_w.press("cards")
	var mine_empty: String = _w.cards_empty_text()
	_w.press("cards:world")
	var world_empty: String = _w.cards_empty_text()
	_w.press("cards:mine")
	_w.press("cards:save")
	ok("перфокарты: пустые списки и «записывать нечего» — по-английски", _w.carding and mine_empty.begins_with("You have no cards yet.")
			and world_empty.begins_with("This world has no cards yet.") and mine_empty.contains("“Save tape”")
			and world_empty.contains("“to world”") and not has_cyrillic(mine_empty + world_empty + _w.note)
			and _w.note.begins_with("The tape is empty"), "%s | %s | %s" % [mine_empty, world_empty, _w.note])
	_m.set_tape("повтори 3 шаг конец кругом")
	_w.press("cards:save")
	var mine: Array = ClockworkCards.mine()
	ok("«SAVE TAPE»: карту зовут «Card 1», строка о ней — английскими словами ленты, а на самой карте лента прежняя",
			mine.size() == 1 and ClockworkCards.text(mine[0]) == "повтори 3, шаг, конец, кругом" and _w.card_titles() == ["Card 1"]
			and _w.note == "Tape saved to card 1." and _w.card_info() == "Card 1 · %s: repeat 3, step, end, turn" % nick,
			"%s | %s" % [_w.note, _w.card_info()])
	_w.press("cards:code")
	var code: String = _w.last_code
	var code_note: String = _w.note
	var bad: PackedStringArray = PackedStringArray()
	for source in ["привет", ClockworkCards.PREFIX, ClockworkCards.PREFIX + "MDAw"]:
		if _w.paste_code(String(source)) or has_cyrillic(_w.note) or not _w.note.begins_with("The card was not pasted: ") \
				or not _w.note.ends_with(ClockworkCards.last_error + "."):
			bad.append("«%s» → «%s»" % [source, _w.note])
	ok("«CODE» и вставка: код в строке о карте; чужой текст, обрывок и лента, которую котик не поймёт, — словами почему",
			code.begins_with(ClockworkCards.PREFIX) and _w.card_info() == "Code: " + code and code_note.begins_with("Card code copied.")
			and code_note.contains("“paste code”") and not has_cyrillic(code_note) and bad.is_empty(),
			"%s | %s" % [code_note, " | ".join(bad)])
	var other: String = ClockworkCards.encode(ClockworkCards.clean({"tape": "пока шаг конец"}))
	var pasted: bool = _w.paste_code("лови: " + other)
	var paste_note: String = _w.note
	_w.press("card:0")
	_w.press("cards:share")
	var share_note: String = _w.note
	_w.press("cards:world")
	var hint: String = _w.card_info()
	_w.press("card:0")
	_w.press("cards:share")
	var take_note: String = _w.note
	ok("вставка, «TO WORLD» и «TAKE IT»: окно называет карту и говорит по-английски",
			pasted and paste_note == "Card pasted — as number 2: while, step, end." and Game.world_cards.size() == 1
			and share_note.begins_with("“Card 1” ") and hint == Tr.s("Нажми на карту — увидишь, что на ней.")
			and take_note.begins_with("“Card 1” ") and take_note.contains("2") and ClockworkCards.mine().size() == 2
			and not has_cyrillic(share_note + hint + take_note), "%s | %s | %s | %s" % [paste_note, share_note, hint, take_note])
	_w.press("cards:mine")
	_w.press("card:0")
	_w.press("cards:del")
	var del_note: String = _w.note
	_m.set_tape("жди")
	_w.press("card:0")
	_w.press("cards:load")
	ok("«DELETE» и «TO TAPE»: карта стёрта; вторая встала в пульт — лента на нём прежними словами",
			del_note == "Card deleted." and not _w.carding and _m.tape_text() == "повтори 3, шаг, конец, кругом"
			and _w.note.begins_with("“Card 1” ") and _w.note.contains("“Run”") and not has_cyrillic(_w.note),
			"%s | %s | %s" % [del_note, _w.note, _m.tape_text()])
	# Больше двенадцати своих карт не бывает; лента, которую котик не понимает, на карту не ложится.
	_w.press("cards")
	for i in ClockworkCards.MINE_MAX + 1:
		var cells: Array = [STEP]
		for k in i % 14 + 1:
			cells.append(TURN)
		_m.set_tape(cells)
		_w.press("cards:save")
	var old_note: String = _w.note
	_m.set_tape("повтори 2 шаг")
	_w.press("cards:save")
	ok("тринадцатая карта и лента, которую котик не понимает: обе строки — по-английски",
			ClockworkCards.mine().size() == ClockworkCards.MINE_MAX
			and old_note == "Tape saved to card %d. " % ClockworkCards.MINE_MAX + Tr.s("Самая старая карта ушла: их не больше %d.") % ClockworkCards.MINE_MAX
			and not has_cyrillic(old_note + _w.note) and _w.note.contains("understand"), "%s | %s" % [old_note, _w.note])
	_w.press("cards:close")
	_m.clear_tape()
	ClockworkCards.save_mine([])
	Game.set_world_cards([])


# ------------------------------------------------------------------ ПОДПИСИ КНОПОК

## Раскладки окна: наименьший размер, стоя ли, палец ли, как назвать.
func _layouts() -> Array:
	return [[ClockworkPanel.MIN_DESK, false, false, "ПК"], [ClockworkPanel.MIN_WIDE, false, true, "телефон лёжа"],
			[ClockworkPanel.MIN_TALL, true, true, "телефон стоя"]]


## Подписи кнопок — так, как их рисует окно (_btn, _draw_cmd, _draw_want, _draw_cards_button,
## _draw_picker, _draw_cards): [подпись, кегль, сколько ей места, px].
func _label_rows(pr: Rect2, tall: bool, touch: bool) -> Array:
	var rows: Array = []
	var title: int = int(UI.FONT["title"]) - 6
	var pad: float = ClockworkPanel.PAD
	var lb: Dictionary = ClockworkPanel.layout(pr, tall, touch)
	for c in ClockworkConsole.PALETTE + ClockworkConsole.BLOCKS:
		rows.append([ClockworkConsole.cmd_word(c), _small, (lb["cmd:%d" % c] as Rect2).size.x - 4.0])
	for pair in [["erase", "убрать"], ["clear", "очистить"], ["home", "НА МЕСТО"], ["slow", "МЕДЛЕННО: НЕТ"], ["slow", "МЕДЛЕННО: ДА"]]:
		rows.append([Tr.s(String(pair[1])), _small, (lb[pair[0]] as Rect2).size.x - 4.0])
	# «Пуск» и «стоп» — со значком слева от слова: ему 22 px.
	for pair in [["run", "ПУСК"], ["stop", "СТОП"]]:
		rows.append([Tr.s(String(pair[1])), _body, (lb[pair[0]] as Rect2).size.x - 6.0 - 22.0])
	rows.append([Tr.s("БЕРЁТ: ЛЮБОЕ"), _small, (lb["want"] as Rect2).size.x - 18.0])
	# «Карты»: слово стоит справа от бумажки, а она не шире 0,42 кнопки.
	var cards: Rect2 = lb["cards"]
	rows.append([Tr.s("карты"), _small, (cards.size.x * 0.58 - 18.0) if cards.size.y < 52.0 else cards.size.x])
	# Заголовок: лёжа — до кнопки «карты», стоя — до крестика.
	var title_end: float = (lb["close"] as Rect2).position.x if tall else cards.position.x
	rows.append([Tr.s("ПУЛЬТ — лента заводного котика") if tall else Tr.s("ЗАВОДНОЙ КОТИК"), title, title_end - pr.position.x - 28.0])
	rows.append([Tr.s("Тап по кнопкам   × — закрыть") if touch else Tr.s("ЛКМ по кнопкам   E / Esc — закрыть"), _small,
			pr.size.x - 2.0 * pad])
	# Перфокарты.
	var cl: Dictionary = ClockworkPanel.cards_layout(pr, tall, ClockworkPanel.CARDS_MAX)
	for pair in [["cards:mine", "МОИ"], ["cards:world", "ЭТОГО МИРА"], ["cards:save", "ЗАПИСАТЬ ЛЕНТУ"], ["cards:paste", "ВСТАВИТЬ КОД"],
			["cards:load", "НА ЛЕНТУ"], ["cards:share", "ВЗЯТЬ СЕБЕ"], ["cards:share", "В МИР"], ["cards:code", "КОД"], ["cards:del", "СТЕРЕТЬ"]]:
		rows.append([Tr.s(String(pair[1])), _small, (cl[pair[0]] as Rect2).size.x - 6.0])
	var info_w: float = (cl["cards:info"] as Rect2).size.x
	rows.append([Tr.s("ПЕРФОКАРТЫ"), _body, (cl["cards:box"] as Rect2).size.x - 2.0 * pad - 48.0])
	rows.append([ClockworkCards.title({}, ClockworkPanel.CARDS_MAX), _small, (cl["card:0"] as Rect2).size.x])
	rows.append([Tr.s("Нажми на карту — увидишь, что на ней."), _small, info_w])
	rows.append([Tr.s("Код: %s") % (ClockworkCards.PREFIX + "W".repeat(22)), _small, info_w])
	# Выбор образца: клетка «любое» (заголовок выбора — _titles_off).
	var pl: Dictionary = ClockworkPanel.pick_layout(pr, tall, [{"name": "pick:any"}])
	rows.append([Tr.s("любое"), _small, (pl["pick:any"] as Rect2).size.x - 6.0])
	return rows


func _labels() -> void:
	var bad: PackedStringArray = PackedStringArray()
	var seen: int = 0
	var tight: Array = [1.0e9, ""]
	for lay in _layouts():
		var pr: Rect2 = Rect2(Vector2(10.0, 10.0), lay[0])
		for row in _label_rows(pr, bool(lay[1]), bool(lay[2])):
			seen += 1
			var width: float = _font.get_string_size(String(row[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(row[1])).x
			if float(row[2]) - width < float(tight[0]):
				tight = [float(row[2]) - width, "%s: «%s» — %.0f из %.0f px" % [lay[3], row[0], width, float(row[2])]]
			if String(row[0]) == "" or has_cyrillic(String(row[0])) or width > float(row[2]):
				bad.append("%s: «%s» — %.0f из %.0f px" % [lay[3], row[0], width, float(row[2])])
		# Пустой список карт — до трёх строк в сетке карт.
		var grid_w: float = (ClockworkPanel.cards_layout(pr, bool(lay[1]), 0)["cards:grid"] as Rect2).size.x
		for world in [false, true]:
			_w.cards_world = world
			seen += 1
			if text_lines(_font, _w.cards_empty_text(), grid_w, _body) > 3:
				bad.append("%s: «%s» — строк %d" % [lay[3], _w.cards_empty_text(), text_lines(_font, _w.cards_empty_text(), grid_w, _body)])
	_w.cards_world = false
	ok("английские подписи (%d) влезают в свои кнопки и строки на ПК, на телефоне лёжа и стоя: палитра, пуск, «берёт», «карты», заголовки, перфокарты, выбор образца" % seen,
			bad.is_empty() and seen > 120, "теснее всех — %s; %d: %s" % [tight[1], bad.size(), " | ".join(bad.slice(0, 5))])
	var titles: PackedStringArray = _titles_off()
	ok("заголовок выбора образца по-английски читается целиком: одной строкой или двумя — мелким кеглем",
			titles.is_empty() and not has_cyrillic(Tr.s(String(PICK_TITLES[0])) + Tr.s(String(PICK_TITLES[1]))), " | ".join(titles))
	ok("кнопки зовутся RUN, STOP, HOME, SLOW: ON / SLOW: OFF, а в текстах окна — теми же словами в кавычках",
			Tr.s("ПУСК") == "RUN" and Tr.s("СТОП") == "STOP" and Tr.s("НА МЕСТО") == "HOME" and Tr.s("МЕДЛЕННО: ДА") == "SLOW: ON"
			and Tr.s("МЕДЛЕННО: НЕТ") == "SLOW: OFF" and Tr.s("«Пуск» — котик выполнит их по порядку.").contains("“Run”")
			and ClockworkConsole.cmd_help(ClockworkConsole.Cmd.PAINT).contains("“Home”")
			and Tr.s("Котик остановился: поправь ленту и нажми «пуск».").contains("“run”"),
			"%s | %s" % [Tr.s("«Пуск» — котик выполнит их по порядку."), ClockworkConsole.cmd_help(ClockworkConsole.Cmd.PAINT)])


# ------------------------------------------------------------------ ОТВЕТЫ ЧИТАЮТСЯ ЦЕЛИКОМ

func _read_whole() -> void:
	var notes: Array = _notes()
	var off: PackedStringArray = _notes_off()
	var left: PackedStringArray = PackedStringArray()
	var widest: Array = [0.0, ""]
	for text in notes:
		var width: float = _font.get_string_size(String(text), HORIZONTAL_ALIGNMENT_LEFT, -1, _small).x
		if width > float(widest[0]):
			widest = [width, String(text)]
		if has_cyrillic(String(text)):
			left.append(String(text))
	ok("ответы окна по-английски (%d): ответы пульта, объяснения команд, перфокарты — лёжа в одну строку, в узком окне стоя — не больше двух" % notes.size(),
			off.is_empty() and left.is_empty() and notes.size() > 40, "самая длинная — %.0f px: «%s»; %d: %s | %s" % [float(widest[0]),
			widest[1], off.size(), " | ".join(off.slice(0, 4)), " | ".join(left.slice(0, 4))])
	# Стоя верхняя строка ответа встаёт над прежней — и не ложится на строку состояния.
	var pr: Rect2 = Rect2(Vector2(10.0, 10.0), ClockworkPanel.MIN_TALL)
	var status: Rect2 = ClockworkPanel.layout(pr, true, true)["status"]
	var status_lines: int = clampi(int(status.size.y / _font.get_height(_body)), 1, 3)
	var status_end: float = status.position.y + float(status_lines) * _font.get_height(_body)
	var note_top: float = ClockworkPanel.note_base(pr, ClockworkPanel.NOTE_LINES, _font.get_height(_small)).y - _font.get_ascent(_small)
	var pick: Dictionary = ClockworkPanel.pick_layout(pr, true, [{"name": "pick:any"}])
	var head: float = (pick["pick:any"] as Rect2).position.y - (pick["pick:box"] as Rect2).position.y
	ok("в узком окне стоя две строки ответа встают под строкой состояния, а две строки заголовка выбора — над клетками",
			ClockworkPanel.NOTE_LINES == 2 and status_lines == 3 and status_end <= note_top
			and head == ClockworkPanel.PICK_HEAD and float(ClockworkPanel.PICK_TITLE_LINES) * _font.get_height(_small) <= head,
			"строка состояния кончается на %.0f px, ответ начинается с %.0f; заголовку выбора — %.0f px" % [status_end, note_top, head])


## Ответы окна на языке игры: что отвечает пульт, объяснения команд и строки перфокарт — с
## самыми длинными подстановками.
func _notes() -> Array:
	var card: String = ClockworkCards.title({}, ClockworkCards.MINE_MAX)
	var top: int = ClockworkCards.MINE_MAX
	var notes: Array = []
	var consts: Dictionary = (ClockworkConsole as Script).get_script_constant_map()
	for name in consts.keys():
		if String(name).begins_with("SAY_") and consts[name] is String:
			var said: String = Tr.s(String(consts[name]))
			notes.append(said % Tr.s(DB.item_name(PLANKS)).to_lower() if said.contains("%s") else said)
	for key in ClockworkConsole.WHY_FIX.values() + ClockworkConsole.RUN_NO.values():
		notes.append(Tr.s(String(key)))
	for c in range(1, ClockworkConsole.Cmd.size()):
		notes.append(ClockworkConsole.cmd_help(c))
	notes.append(Tr.s("Повторов — %d. Нажми на клетку ещё раз — станет больше.") % ClockworkConsole.REP_MAX)
	notes.append(Tr.s("«%s» — на ленте. «Пуск» — котик выполнит её.") % card)
	notes.append(Tr.s("«%s» теперь и в твоих картах — под номером %d.") % [card, top])
	notes.append(Tr.s("«%s» — в картах этого мира: её увидят все, кто здесь играет.") % card)
	notes.append(Tr.s("Карта стёрта."))
	notes.append(Tr.s("Лента пуста: записывать нечего."))
	notes.append(Tr.s("Такую ленту котик не понимает — на карту она не ляжет."))
	notes.append(Tr.s("Лента записана на карту %d.") % top + " " + Tr.s("Самая старая карта ушла: их не больше %d.") % top)
	notes.append(Tr.s("Код карты скопирован. Отправь его другу: у него — «вставить код»."))
	notes.append(Tr.s("Буфер обмена пуст. Скопируй код карты — он начинается с «%s».") % ClockworkCards.PREFIX)
	for why in [Tr.s("это не код карты — он начинается с «%s»") % ClockworkCards.PREFIX, Tr.s("код оборван — скопируй его целиком"),
			Tr.s("на карте лента, которую котик не поймёт")]:
		notes.append(Tr.s("Карта не вставилась: %s.") % why)
	return notes


## Ответы окна, которые не читаются целиком: лёжа ответу — одна строка (над ней — строка
## состояния), стоя — не больше ClockworkPanel.NOTE_LINES.
func _notes_off() -> PackedStringArray:
	var off: PackedStringArray = PackedStringArray()
	var notes: Array = _notes()
	for lay in _layouts():
		var room: float = (lay[0] as Vector2).x - 2.0 * ClockworkPanel.PAD
		var fit: int = ClockworkPanel.NOTE_LINES if bool(lay[1]) else 1
		for text in notes:
			var n: int = text_lines(_font, String(text), room, _small)
			if n > fit:
				off.append("%s: «%s» — строк %d из %d" % [lay[3], text, n, fit])
	return off


## Заголовки выбора образца, которые не читаются целиком: не входят ни одной строкой обычным
## кеглем, ни ClockworkPanel.PICK_TITLE_LINES строками — мелким.
func _titles_off() -> PackedStringArray:
	var off: PackedStringArray = PackedStringArray()
	for lay in _layouts():
		var pr: Rect2 = Rect2(Vector2(10.0, 10.0), lay[0])
		var box: Rect2 = ClockworkPanel.pick_layout(pr, bool(lay[1]), [{"name": "pick:any"}])["pick:box"]
		var room: float = box.size.x - 2.0 * ClockworkPanel.PAD
		for key in PICK_TITLES:
			var title: String = Tr.s(String(key))
			if _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, _body).x > room \
					and text_lines(_font, title, room, _small) > ClockworkPanel.PICK_TITLE_LINES:
				off.append("%s: «%s» — строк %d" % [lay[3], title, text_lines(_font, title, room, _small)])
	return off


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Пустая ячейка рюкзака героя (−1 — рюкзак полон: такой ячейки нет, и это тоже «пусто»).
func _free_slot() -> int:
	for i in player.inv.slots.size():
		if (player.inv.slots[i] as ItemStack).is_empty():
			return i
	return -1
