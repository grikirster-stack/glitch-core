class_name Chronicle
extends RefCounted
## Хроника мира (docs/adr/0009-living-universe.md § 5 и § 22, этап К3в): мир помнит, что в нём
## было. Страница «Мир» журнала (JournalPanel) показывает её всем, кто зашёл: кто тут играл, что
## починил и построил сосед, кто прилетел и улетел, рекорды. Модель тут ни при чём: токенов ноль.
##
## Запись — отрезок смен, в который в мире играли одни и те же котики:
##   {"a": первая смена, "b": последняя, "who": [ники], "n": {счёт соседа}, "ev": [события]}
##   n   — что сделал сосед (KeeperPost) за эти смены: fix — поставил блоков (починка и свои
##         постройки), tidy — убрал лишних, dig — выкопал в шахте, chop — срубил деревьев,
##         fuel — подкинул угля в огоньки, sow — посеял геля в пустотах своих шахт;
##   ev  — [вид, строка, строка, число] по порядку появления, виды — KINDS.
## Смена кончилась — её запись сливается с предыдущей, если играли те же и смены идут подряд
## (не длиннее SPAN_MAX смен): день в игре — четыре минуты, строка на каждую была бы шумом.
##
## Считает тот, кто считает мир (хост, одиночная). Живёт в сохранении мира (Game.save_state —
## значит, и в снимке входа), клиентам при изменении — Msg.CHRONICLE (NetWorld). Выделенный
## сервер пишет ещё и файл: строка на каждую смену, в которую что-то было (file_path).
##
## Чего в хронике нет: кто ломал (наказания и славы за это нет — ADR-009 § 9), свой текст
## игроков, герои, заглянувшие меньше чем на GUEST_AFTER секунд (проба обновления сервера).

## Записей в памяти мира.
const MAX: int = 40
## Смен в одной записи.
const SPAN_MAX: int = 12
## Ников в записи и сколько из них показывается («… и ещё 2»).
const WHO_MAX: int = 8
const WHO_SHOWN: int = 6
## Событий в записи: при слиянии смен — не больше EV_MAX, за одну смену — не больше EV_DAY_MAX.
const EV_MAX: int = 6
const EV_DAY_MAX: int = 10
## Длина ника, названия постройки и названия мира в записи.
const NICK_MAX: int = 16
const NAME_MAX: int = 24
const WORLD_MAX: int = 32
## Герой попадает в «гости» через столько секунд в мире.
const GUEST_AFTER: float = 30.0
## Сверка «кто сейчас в мире» — раз в столько секунд.
const TICK: float = 5.0
## Виды событий — в том порядке, в каком идут в тексте записи:
##   in     — прилетел котолётом: ник, название мира отлёта, сколько раз;
##   lib    — сосед собрал постройку из библиотеки устава: её название;
##   own    — сосед придумал и построил своё: название ("" — без названия), сколько;
##   mine   — порода в шахте соседа кончилась, он открыл новую рядом: которую по счёту;
##   gift   — игрок положил соседу в сундук нужные блоки: ник, "", сколько (взял назад — меньше);
##   post   — посылка почтой из другого мира созвездия (Links, этап К5): ник, название мира,
##            сколько вещей;
##   jump   — рекорд прыжка курорта: ник, "", метры;
##   speed  — рекорд скорости курорта: ник, "", км/ч;
##   raid   — налёт теней отбит без потерь: сколько; hit — налёт что-то сломал: сколько;
##   signal — сигнал ушёл к звёздам: который по счёту;
##   brew   — найден секретный рецепт края (котёл, ADR-029): ник того, кто сварил первым;
##   kitten — котёнка сняли с крыши (ADR-027): ник того, кто донёс его домой, имя котёнка;
##   muro   — найден скелет мурозавра (Костяной край, #1263): ник того, кто дошёл первым;
##   knock  — на стук снизу ответили (пролог, Knock): ник того, кто позвонил в колокольчик;
##   letter — письмо Первой семёрки сложено (ADR-039): "", его название (SevenLetters.TITLES);
##   grove  — тому, кто стучит, понравилось первое имя, и за озером выросла роща (StarEcho): "", "",
##            голос × 10 + сколько слогов — имя рощи у каждого звучит на его языке;
##   seed   — в новом мире посажено семечко (глава 5, MeetingPlace): ник того, кто туда летал;
##   free   — хозяина не было дольше срока, его хозяйство стало общим (NetLapse, ADR-018,
##            этап С2): ник ("" — неизвестен), "", сколько построек;
##   out    — улетел котолётом: ник, название мира назначения, сколько раз.
const KINDS: Array[String] = ["in", "lib", "own", "mine", "gift", "post", "jump", "speed", "raid", "hit", "signal",
		"brew", "kitten", "muro", "knock", "letter", "grove", "seed", "free", "out"]
## Счёт соседа: ключ → как он назван в записи. «Поставлено» и «убрано лишних», а не «починено»
## и «убрано чужих»: в тот же счёт идут блоки его собственных построек и старая постройка,
## которую он разобрал, чтобы на её месте собрать новую.
# i18n: таблица
const WORK: Array = [["fix", "поставлено блоков"], ["tidy", "убрано лишних"], ["dig", "выкопано в шахте"],
		["chop", "срублено деревьев"], ["fuel", "подкинуто угля"], ["sow", "посеяно геля"]]
## Файл хроники у выделенного сервера больше этого уходит в «.old» и начинается заново.
const FILE_MAX: int = 512 * 1024

## Записи, старые первыми.
static var list: Array = []
## Счёт соседа на прошлом рассвете: что он сделал за смену — разница с ним.
static var base: Dictionary = {}
## Растёт с каждой правкой: по нему хост решает, что пора разослать, а страница — перерисовать.
static var rev: int = 0
## Куда писать строки смен ("" — никуда). Ставит main.gd выделенному серверу; сценарии — своё.
static var file_path: String = ""
## Сценарии: считать гостей и без сети (в одиночной игре гость один — сам игрок, и писать
## его в каждую запись незачем).
static var guests_offline: bool = false

## Строки, уже прошедшие фильтр (clean_text): «длина|строка» → что можно показать.
const CHECKED_MAX: int = 512
static var _checked: Dictionary = {}
## Когда героя впервые увидели в мире: id узла → секунды часов хроники.
static var _since: Dictionary = {}
static var _clock: float = 0.0
static var _tick_t: float = 0.0


# ------------------------------------------------------------------ СОСТОЯНИЕ

## Новый мир: хроника пуста.
static func reset() -> void:
	list = []
	base = {}
	_since = {}
	_clock = 0.0
	_tick_t = 0.0
	rev += 1


## Ведёт ли этот процесс хронику: тот, кто считает мир, и не в главе кампании.
static func recording() -> bool:
	return Net.is_authority() and not Game.in_mission()


static func to_save() -> Dictionary:
	return {"v": 1, "list": list.duplicate(true), "base": base.duplicate()}


## Из сохранения или снимка входа. Файл старше хроники — записей нет, а счёт соседа берётся
## нынешний: всё, что он сделал за жизнь мира, в первую запись не попадёт.
static func from_save(v) -> void:
	_since = {}
	if v is Dictionary:
		list = clean(v.get("list", []))
		base = _clean_counts(v.get("base", {}))
	else:
		list = []
		base = _counts_now()
	rev += 1


## Список записей с хоста (клиент).
static func from_net(v) -> void:
	list = clean(v)
	rev += 1


## Привести чужой список в порядок: типы, длины, числа. Строки — через фильтр чата: хост мог
## быть чужим (docs/chat.md). Кривая запись пропускается.
static func clean(v) -> Array:
	var out: Array = []
	if not (v is Array):
		return out
	for raw in v:
		if not (raw is Dictionary) or not _is_num(raw.get("a", null)):
			continue
		var a: int = clampi(_num(raw.get("a", 0)), 1, 9999999)
		var b: int = clampi(_num(raw.get("b", 0)), a, 9999999)
		var rec: Dictionary = {"a": a, "b": b, "who": [], "n": _clean_counts(raw.get("n", {})), "ev": []}
		var who = raw.get("who", [])
		if who is Array:
			for nick in who:
				var nm: String = clean_text(nick, NICK_MAX)
				if nm != "" and not (rec["who"] as Array).has(nm) and (rec["who"] as Array).size() < WHO_MAX:
					(rec["who"] as Array).append(nm)
		var ev = raw.get("ev", [])
		if ev is Array:
			for e in ev:
				if not (e is Array) or (e as Array).size() != 4 or not KINDS.has(str(e[0])):
					continue
				if (rec["ev"] as Array).size() >= EV_DAY_MAX:
					break
				(rec["ev"] as Array).append([str(e[0]), clean_text(e[1], NAME_MAX), clean_text(e[2], WORLD_MAX),
						clampi(_num(e[3]), -999999, 999999)])
		out.append(rec)
	while out.size() > MAX:
		out.pop_front()
	return out


static func _clean_counts(v) -> Dictionary:
	var out: Dictionary = {}
	if v is Dictionary:
		for pair in WORK:
			var n: int = clampi(_num(v.get(pair[0], 0)), 0, 9999999)
			if n > 0:
				out[String(pair[0])] = n
	return out


static func _is_num(v) -> bool:
	return v is int or v is float


## Число из чужой записи (не число — ноль).
static func _num(v) -> int:
	return int(v) if _is_num(v) else 0


## Строка записи, которую можно показать: одна строка без управляющих знаков, без грубых слов
## и телефонов (ChatFilter), не длиннее max_len. Фильтр дорог — доли миллисекунды на строку, —
## а ники и названия в записях повторяются, и клиенту весь список приходит заново при каждой
## правке: проверенные строки помнятся (сорок записей — 40 мс без памяти и меньше 1 мс с ней).
static func clean_text(v, max_len: int) -> String:
	if not (v is String) or String(v) == "":
		return ""
	var raw: String = String(v).substr(0, max_len * 4)
	var key: String = "%d|%s" % [max_len, raw]
	if _checked.has(key):
		return String(_checked[key])
	if _checked.size() >= CHECKED_MAX:
		_checked.clear()
	var out: String = String(ChatFilter.clean(raw, max_len)["text"])
	_checked[key] = out
	return out


# ------------------------------------------------------------------ ЗАПИСЬ (хост)

## Запись, в которую идёт случившееся в смену day: последняя, если она об этой смене, иначе
## новая. Часы мира назад не ходят; если всё же — пишем в последнюю.
static func _rec(day: int) -> Dictionary:
	if not list.is_empty():
		var last: Dictionary = list[list.size() - 1]
		if int(last["b"]) >= day:
			return last
	var rec: Dictionary = {"a": day, "b": day, "who": [], "n": {}, "ev": []}
	list.append(rec)
	return rec


## Игрок с таким ником играет в мире в эту смену.
static func guest(nick: String) -> void:
	if not recording():
		return
	var nm: String = clean_text(nick, NICK_MAX)
	if nm == "":
		return
	var who: Array = _rec(Game.day_number)["who"]
	if who.has(nm) or who.size() >= WHO_MAX:
		return
	who.append(nm)
	rev += 1


## Событие этой смены (KINDS, кроме помощи — её ведёт gift). Одинаковые не множатся: рекорд
## остаётся один, рейсы и постройки без названия складываются.
static func note(kind: String, s1: String = "", s2: String = "", n: int = 1) -> void:
	if not recording() or not KINDS.has(kind) or kind == "gift":
		return
	if _add_event(_rec(Game.day_number), kind, clean_text(s1, NAME_MAX), clean_text(s2, WORLD_MAX), n, EV_DAY_MAX):
		rev += 1


## Помощь соседу: игрок nick положил в его сундук d нужных блоков (d < 0 — забрал назад).
## Итог — на сколько запись этой смены изменилась на самом деле: забрать больше, чем записано
## сегодня, нельзя — вчерашняя помощь остаётся в хронике.
static func gift(nick: String, d: int) -> int:
	if not recording() or d == 0:
		return 0
	var nm: String = clean_text(nick, NICK_MAX)
	if nm == "":
		return 0
	# Забрал, а записи об этой смене ещё нет — писать нечего.
	if d < 0 and (list.is_empty() or int(list[list.size() - 1]["b"]) < Game.day_number):
		return 0
	var ev: Array = _rec(Game.day_number)["ev"]
	for i in ev.size():
		var e: Array = ev[i]
		if String(e[0]) != "gift" or String(e[1]) != nm:
			continue
		var was: int = int(e[3])
		var now: int = maxi(0, was + d)
		if now == 0:
			ev.remove_at(i)
		else:
			e[3] = now
		rev += 1
		return now - was
	if d < 0 or ev.size() >= EV_DAY_MAX:
		return 0
	ev.append(["gift", nm, "", d])
	rev += 1
	return d


## Дописать событие в запись rec (не больше limit событий). true — запись изменилась.
static func _add_event(rec: Dictionary, kind: String, s1: String, s2: String, n: int, limit: int) -> bool:
	var ev: Array = rec["ev"]
	for i in ev.size():
		var e: Array = ev[i]
		if String(e[0]) != kind:
			continue
		match kind:
			"jump", "speed", "signal", "mine":
				# Рекорд, номер сигнала и номер шахты только растут: остаётся последний.
				if n < int(e[3]):
					return false
				ev.remove_at(i)
				ev.append([kind, s1, s2, n])
				return true
			"raid", "hit":
				e[3] = int(e[3]) + n
				return true
			_:
				if String(e[1]) != s1 or String(e[2]) != s2:
					continue
				if kind == "lib" or (kind == "own" and s1 != ""):
					return false   # эта постройка уже записана
				e[3] = int(e[3]) + n
				return true
	if ev.size() >= limit:
		return false
	ev.append([kind, s1, s2, n])
	return true


## Рассвет: смена day началась — закрыть прошлую. Что сосед сделал за неё — в её запись; запись
## сливается с предыдущей, если играли те же. Кто встречает рассвет в мире — гости новой смены.
static func on_day(day: int) -> void:
	if not recording():
		return
	_sample(day - 1)
	_file_line(day - 1)
	_close(day - 1)
	while list.size() > MAX:
		list.pop_front()
		rev += 1
	_guests_now()


## Счёт соседа сейчас ({} — соседа в этом мире нет).
static func _counts_now() -> Dictionary:
	var post: KeeperPost = World.keeper_post()
	if post == null or not is_instance_valid(post):
		return {}
	return {"fix": post.fixed, "tidy": post.tidied, "dig": post.dug, "chop": post.chopped, "fuel": post.fed,
			"sow": post.sown}


## Что сосед сделал с прошлого рассвета — в запись смены day.
static func _sample(day: int) -> void:
	var now: Dictionary = _counts_now()
	if now.is_empty():
		return
	var rec: Dictionary = {}
	for key in now:
		var d: int = int(now[key]) - int(base.get(key, 0))
		if d <= 0:
			continue
		if rec.is_empty():
			rec = _rec(day)
		rec["n"][key] = int((rec["n"] as Dictionary).get(key, 0)) + d
	base = now
	if not rec.is_empty():
		rev += 1


## Закрыть смену day: её запись сливается с предыдущей, если смены идут подряд, играли те же и
## событий на двоих не больше EV_MAX. Иначе остаётся отдельной строкой.
static func _close(day: int) -> void:
	var n: int = list.size()
	if n < 2:
		return
	var cur: Dictionary = list[n - 1]
	var prev: Dictionary = list[n - 2]
	if int(cur["a"]) != day or int(cur["b"]) != day or int(prev["b"]) + 1 != day:
		return
	if int(prev["b"]) - int(prev["a"]) + 1 >= SPAN_MAX or not _same_who(prev["who"], cur["who"]):
		return
	if (prev["ev"] as Array).size() + (cur["ev"] as Array).size() > EV_MAX:
		return
	prev["b"] = day
	for key in (cur["n"] as Dictionary):
		prev["n"][key] = int((prev["n"] as Dictionary).get(key, 0)) + int(cur["n"][key])
	for e in (cur["ev"] as Array):
		_add_event(prev, String(e[0]), String(e[1]), String(e[2]), int(e[3]), EV_MAX)
	list.remove_at(n - 1)
	rev += 1


static func _same_who(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for nick in a:
		if not b.has(nick):
			return false
	return true


## Раз в TICK секунд (Game._process у того, кто считает мир): кто пробыл в мире GUEST_AFTER
## секунд — гость этой смены. В одиночной игре гостей нет: там один герой — свой.
static func tick(delta: float) -> void:
	_clock += delta
	_tick_t += delta
	if _tick_t < TICK:
		return
	_tick_t = 0.0
	if recording():
		_guests_now()


static func _guests_now() -> void:
	if not Net.is_online() and not guests_offline:
		_since = {}
		return
	var seen: Dictionary = {}
	for h in Game.players:
		if h == null or not is_instance_valid(h) or bool(h.get("server_ghost")):
			continue
		var id: int = (h as Object).get_instance_id()
		seen[id] = float(_since.get(id, _clock))
		if _clock - float(seen[id]) >= GUEST_AFTER:
			guest(nick_of(h))
	_since = seen


## Ник героя: у своего героя хоста ника на узле нет — он в профиле.
static func nick_of(h) -> String:
	if h == null or not is_instance_valid(h):
		return ""
	var nick: String = String(h.nick)
	if nick == "" and h == Game.local_player:
		nick = String(Net.local_profile.get("nick", ""))
	return nick


# ------------------------------------------------------------------ ТЕКСТ

## Заголовок записи: «Дни 116–119 · в гостях: Кира, Тим». keeper — в мире живёт сосед: у него
## «в гостях», в мире без соседа — «играли».
static func head(rec: Dictionary, keeper: bool) -> String:
	var a: int = int(rec.get("a", 0))
	var b: int = int(rec.get("b", a))
	var out: String = Tr.s("День %d") % a if a == b else Tr.s("Дни %d–%d") % [a, b]
	var who: Array = rec.get("who", [])
	if not who.is_empty():
		out += " · %s: %s" % [Tr.s("в гостях") if keeper else Tr.s("играли"), names(who, WHO_SHOWN)]
	return out


## Что было за запись — фразами без точки на конце, по порядку (пусто — только заголовок):
## рейсы сюда, что сделал сосед, постройки, новая шахта, помощь, рекорды, налёты, сигнал, рецепт
## края, история («Кто стучит?»), рейсы отсюда.
## keeper_name — имя соседа. Род имён неизвестен: вместо «поставил» и «прилетела» — «поставлено»
## и «рейс». own_names — показывать ли названия построек, которые сосед придумал сам: их
## сочинила модель, и игроку, у которого свой текст в чате выключен, они не показываются
## (docs/chat.md).
static func sentences(rec: Dictionary, keeper_name: String = "", own_names: bool = true) -> PackedStringArray:
	var ev: Array = rec.get("ev", [])
	var parts: PackedStringArray = PackedStringArray()
	_flights(parts, ev, "in", "Рейс из мира «%s»: %s")   # i18n: таблица — шаблон переводит _flights
	var work: PackedStringArray = PackedStringArray()
	var counts: Dictionary = rec.get("n", {})
	for pair in WORK:
		if int(counts.get(pair[0], 0)) > 0:
			work.append("%s: %d" % [Tr.s(String(pair[1])), int(counts[pair[0]])])
	if not work.is_empty():
		parts.append("%s — %s" % [WorldPack.shown(keeper_name) if keeper_name != "" else Tr.s("Сосед"), ", ".join(work)])
	var built: PackedStringArray = PackedStringArray()
	var own: PackedStringArray = PackedStringArray()
	var own_more: int = 0
	var gifts: PackedStringArray = PackedStringArray()
	for e in ev:
		match String(e[0]):
			"lib":
				# Название — из файла мира: запись хранит его как есть, показ — на языке игрока.
				built.append(Tr.quote(WorldPack.shown(String(e[1]))))
			"own":
				if String(e[1]) != "" and own_names:
					own.append(Tr.quote(String(e[1])))
				else:
					own_more += maxi(1, int(e[3]))
			"gift":
				if int(e[3]) > 0:
					gifts.append("%s — %d" % [String(e[1]), int(e[3])])
	if not built.is_empty():
		parts.append("%s: %s" % [Tr.s("Новая постройка") if built.size() == 1 else Tr.s("Новые постройки"), ", ".join(built)])
	if not own.is_empty():
		parts.append(Tr.s("Придумано и построено: %s%s") % [", ".join(own), Tr.s(" и ещё %d") % own_more if own_more > 0 else ""])
	elif own_more > 0:
		parts.append(Tr.s("Придумано и построено своих построек: %d") % own_more)
	for e in ev:
		if String(e[0]) == "mine":
			parts.append(Tr.s("Порода в шахте соседа кончилась — открыта новая рядом, уже %d-я") % int(e[3]))
	if not gifts.is_empty():
		parts.append(Tr.s("Помощь соседу блоками: %s") % ", ".join(gifts))
	_posts(parts, ev)
	for e in ev:
		match String(e[0]):
			"jump":
				parts.append(Tr.s("Рекорд прыжка: %d м — %s") % [int(e[3]), String(e[1])])
			"speed":
				parts.append(Tr.s("Рекорд скорости: %d км/ч — %s") % [int(e[3]), String(e[1])])
			"raid":
				parts.append(Tr.s("Отбито налётов теней: %d") % int(e[3]))
			"hit":
				parts.append(Tr.s("Налётов с поломками: %d") % int(e[3]))
			"signal":
				parts.append(Tr.s("К звёздам ушёл сигнал №%d") % int(e[3]))
			"brew":
				parts.append(Tr.s("Найден секретный рецепт края — %s") % String(e[1]) if String(e[1]) != ""
						else Tr.s("Найден секретный рецепт края"))
			"kitten":
				parts.append((Tr.s("Котёнок %s снят с крыши — герой дня: %s") % [String(e[2]), String(e[1])])
						if String(e[1]) != "" else Tr.s("Котёнок %s снят с крыши") % String(e[2]))
			"muro":
				parts.append(Tr.s("Найден скелет мурозавра — %s") % String(e[1]) if String(e[1]) != ""
						else Tr.s("Найден скелет мурозавра"))
			"knock":
				parts.append(Tr.s("На стук снизу ответили — %s") % String(e[1]) if String(e[1]) != ""
						else Tr.s("На стук снизу ответили"))
			"letter":
				if SevenLetters.TITLES.has(String(e[2])):
					# TRANSLATORS: хроника мира; %s — название письма Первой семёрки в кавычках: «Письмо из Снега»
					parts.append(Tr.s("Сложено: %s") % Tr.quote(Tr.s(String(e[2]))))
			"grove":
				var grove: String = StarEchoSong.name_for(int(e[3]) / 10, int(e[3]) % 10)
				if grove != "":
					# TRANSLATORS: хроника мира; %s — имя рощи из слогов песенки: «Лу-лу»
					parts.append(Tr.s("За озером выросла роща «%s»") % grove)
			"seed":
				# TRANSLATORS: хроника мира: игрок слетал через телескоп в новый мир и оставил там семечко; %s — его ник
				parts.append(Tr.s("В новом мире посажено семечко — %s") % String(e[1]) if String(e[1]) != ""
						else Tr.s("В новом мире посажено семечко"))
			"free":
				# Кто первый пришёл, тот и забирает: постройки ничьи, их можно разобрать.
				parts.append((Tr.s("Хозяйство котика %s стало общим — построек: %d") % [String(e[1]), int(e[3])])
						if String(e[1]) != "" else Tr.s("Давно оставленное хозяйство стало общим — построек: %d") % int(e[3]))
	_flights(parts, ev, "out", "Рейс в мир «%s»: %s")   # i18n: таблица — шаблон переводит _flights
	return parts


## То же одним абзацем: фразы через точку ("" — только заголовок).
static func body(rec: Dictionary, keeper_name: String = "", own_names: bool = true) -> String:
	var parts: PackedStringArray = sentences(rec, keeper_name, own_names)
	return ". ".join(parts) + "." if not parts.is_empty() else ""


## Запись одной строкой — для файла сервера.
static func line(rec: Dictionary, keeper_name: String = "") -> String:
	var text: String = body(rec, keeper_name)
	return head(rec, keeper_name != "") + (". " + text if text != "" else ".")


## Вся хроника строками, новые записи первыми (харнесс: status.world.log).
static func lines(keeper_name: String = "") -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for i in range(list.size() - 1, -1, -1):
		out.append(line(list[i], keeper_name))
	return out


## Рейсы вида kind по мирам: «Рейс из мира «Космосклон»: Тим, Кира».
static func _flights(parts: PackedStringArray, ev: Array, kind: String, pattern: String) -> void:
	var by_world: Dictionary = {}
	var order: Array = []
	for e in ev:
		if String(e[0]) != kind:
			continue
		var world: String = String(e[2])
		if not by_world.has(world):
			by_world[world] = []
			order.append(world)
		if not (by_world[world] as Array).has(String(e[1])):
			(by_world[world] as Array).append(String(e[1]))
	for world in order:
		# Мир сервера из списка «Наши миры» — на языке игрока (каталог), чужое название — как есть.
		parts.append(Tr.s(pattern) % [Tr.s(String(world)), names(by_world[world], WHO_SHOWN)])


## Посылки почтой по мирам: «Посылки почтой из мира «Мурград»: Кира — 12, Тим — 6».
static func _posts(parts: PackedStringArray, ev: Array) -> void:
	var by_world: Dictionary = {}
	var order: Array = []
	for e in ev:
		if String(e[0]) != "post":
			continue
		var world: String = String(e[2])
		if not by_world.has(world):
			by_world[world] = []
			order.append(world)
		var who: String = String(e[1])
		(by_world[world] as Array).append("%s — %d" % [who, int(e[3])] if who != "" else "%d" % int(e[3]))
	for world in order:
		parts.append(Tr.s("Посылки почтой из мира «%s»: %s") % [Tr.s(String(world)), ", ".join(PackedStringArray(by_world[world]))])


## Имена через запятую: «Кира, Тим и ещё 2».
static func names(who: Array, shown: int) -> String:
	return Tr.shown(names_pack(who, shown))


## То же для Tr.pack: ники — как есть, «и ещё» переведёт тот, кто читает.
static func names_pack(who: Array, shown: int) -> String:
	var parts: Array = [Tr.join(who.slice(0, shown))]
	if who.size() > shown:
		parts.append(Tr.pack(" и ещё %d", [who.size() - shown]))
	return Tr.join(parts, "")


# ------------------------------------------------------------------ ФАЙЛ СЕРВЕРА

## Дописать в файл строку о смене day, если в неё что-то было. Файл — для взрослого и для
## истории мира: записи в игре сливаются и стареют, а строки файла остаются.
static func _file_line(day: int) -> void:
	if file_path == "" or list.is_empty():
		return
	var rec: Dictionary = list[list.size() - 1]
	if int(rec["a"]) != day or int(rec["b"]) != day:
		return
	var keeper: Dictionary = WorldPack.keeper()
	var text: String = line(rec, String(keeper.get("name", "")))
	if FileAccess.file_exists(file_path):
		if _file_size(file_path) > FILE_MAX:
			var old: String = ProjectSettings.globalize_path(file_path + ".old")
			DirAccess.remove_absolute(old)
			DirAccess.rename_absolute(ProjectSettings.globalize_path(file_path), old)
	var f: FileAccess = FileAccess.open(file_path, FileAccess.READ_WRITE) if FileAccess.file_exists(file_path) \
			else FileAccess.open(file_path, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(text)
	f.close()


static func _file_size(path: String) -> int:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var n: int = f.get_length()
	f.close()
	return n
