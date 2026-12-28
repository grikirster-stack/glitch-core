class_name NetAway
extends RefCounted
## Пока тебя не было — в сетевом мире (docs/adr/0018-farmilka-calls.md, § 3, этап С1;
## docs/come-back.md, «В сетевом мире»).
##
## Мир на сервере идёт и без тебя: пока в нём кто-то есть — как обычно, пока никого — стоит и
## при первом входе доходит по часам (ServerKeeper.wake, Away). Вошедшему сервер говорит, что
## за это время сделало ЕГО хозяйство, что сделал сосед мира и кто заходил (ADR-016, этап В8), —
## карточкой «С возвращением!», той же, что в одиночной игре (PauseMenu.show_away).
##
## Считается разницей. Игрок выходит — в запись его героя (Net.parked, раздел players
## сохранения) кладётся отметка: когда он ушёл, что лежало в его сундуках и копилках, сколько
## рейсов сделали его черви. Вернулся — сравниваем с тем, что есть. В итог попадает и работа при
## других игроках, и смены «на бумаге», а второго счёта хозяйства нет. Что было в мире — сосед
## и гости, — берётся из хроники мира (Chronicle) со смены ухода; это узнаёт и тот, у кого
## хозяйства в мире нет. История «Кто стучит?» (ADR-039) по сети общая и тоже идёт без него: в отметке — где
## она была (tale), в карточке — что в ней нового.
##
## Отсутствие ничего не стоит: копилку ушедшего тени не трогают (FishPail.can_be_robbed), его
## ящик червя дикие черви не грызут (WormRaids). Срок работы хозяйства задаёт запас,
## который хозяин оставил: рыбки в копилке, лакомства в кормушке, место в сундуках.
##
## Строки собирает хост (packs) и шлёт вошедшему упакованными (Tr.pack, CoopEv.AWAY): переводит их тот, кто
## вернулся (filled). Кто его зовёт, он считает у себя сам — по той же доске, что в журнале.

## Видов вещей в отметке, не больше (самые многочисленные): запись героя не должна расти.
const ITEMS_MAX: int = 64
## Зовов в карточке: остальные покажет колокольчик.
const CALLS_SHOWN: int = 2
## Ников в строке «Заходили».
const GUESTS_SHOWN: int = 4
## Сосед мира в карточке (ADR-016, этап В8): самых больших счетов его работы и названий его
## новых построек в строке. Строка — не длиннее ROW_BYTES байт по-русски: карточку читают и на телефоне,
## и названия построек убавляются, пока строка не влезет.
const KEEPER_WORK_SHOWN: int = 3
const KEEPER_BUILT_SHOWN: int = 3
const ROW_BYTES: int = 255
## Столько писем называет строка об истории, больше — только считает.
const TALE_LETTERS: int = 2

## Мир только что дошёл по часам (ServerKeeper.wake, загрузка мира сервером): итог Away.apply —
## его увидит первый вошедший, один раз. Никто с хозяйством не вошёл за WOKE_KEEP секунд —
## новость устарела: следующему о ней не говорим.
static var woke: Dictionary = {}
static var woke_at: int = 0
const WOKE_KEEP: int = 120


## Мир дошёл по часам: запомнить итог для первого вошедшего.
static func note_woke(got: Dictionary) -> void:
	woke = got.duplicate(true)
	woke_at = Away.now()


## Что есть у хозяйств всех игроков сейчас — одним проходом по постройкам мира:
## {uid: {"items": {предмет: число} в его сундуках и ящиках заказа и запроса, "fish": рыбок в
## копилках, "trips": {"x,y" норы: рейсов её червя}, "farm": есть ли у него хозяйство — копилка,
## нора или рабочее место}}.
static func holdings_all() -> Dictionary:
	var out: Dictionary = {}
	var seen: Dictionary = {}
	for m in World.machines.values():
		if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or seen.has(m.get_instance_id()):
			continue
		seen[m.get_instance_id()] = true
		var owner = m.get("owner_uid")
		if owner == null or int(owner) <= 0:
			continue
		var uid: int = int(owner)
		if not out.has(uid):
			out[uid] = blank()
		var have: Dictionary = out[uid]
		if m is Chest:
			var items: Dictionary = have["items"]
			for s in (m as Chest).slots:
				if not s.is_empty():
					items[int(s.id)] = int(items.get(int(s.id), 0)) + int(s.count)
		elif m is FishPail:
			have["fish"] = int(have["fish"]) + (m as FishPail).fish
			have["farm"] = true
		elif m is WormBurrow:
			var b: WormBurrow = m
			have["farm"] = true
			if b.has_worm:
				have["trips"]["%d,%d" % [b.cell.x, b.cell.y]] = b.trips
		elif m is Workplace:
			have["farm"] = true
	return out


static func blank() -> Dictionary:
	return {"items": {}, "fish": 0, "trips": {}, "farm": false}


## То же для одного игрока.
static func holdings(uid: int) -> Dictionary:
	return holdings_all().get(uid, blank())


## Отметка ухода игрока uid — в запись его героя под ключом "away". all — итог holdings_all,
## если он уже посчитан (сохранение мира отмечает всех, кто в игре, одним проходом). У кого в
## мире ничего нет, в отметке только когда он ушёл: вернувшемуся расскажут о мире — что сделал
## сосед и кто заходил (ADR-016, этап В8). Пусто — только у героя без uid.
static func mark(uid: int, all = null) -> Dictionary:
	if uid == 0:
		return {}
	var have: Dictionary = ((all as Dictionary) if all is Dictionary else holdings_all()).get(uid, blank())
	var items: Dictionary = have["items"]
	if items.size() > ITEMS_MAX:
		var top: Dictionary = {}
		for id in Away._sorted(items).slice(0, ITEMS_MAX):
			top[id] = items[id]
		items = top
	return {"at": Away.now(), "day": Game.day_number, "items": items, "fish": int(have["fish"]), "trips": have["trips"],
			"tale": tale()}


## Где сейчас история: письма (бит на край SevenLetters.LANDS), имён за озером, пел ли котёнок, посажено ли
## семечко в новом мире, ответили ли на стук. В наших мирах её нет — там одни нули.
static func tale() -> Array:
	var letters: int = 0
	for land in SevenLetters.LANDS.size():
		letters |= int(Tech.letter_done(land)) << land
	var song: StarEchoSong = Game.star_song
	return [letters, song.words.size() + int(song.color != 0), int((Game.signal_heard & RollCall.SANG) != 0), int(song.gift != 0),
			int(Game.knock.state >= Knock.St.ANSWERED)]


## Отметка из файла или из записи героя: только известные поля и разумные числа ({} — нет).
static func clean(v) -> Dictionary:
	if not (v is Dictionary) or int((v as Dictionary).get("at", 0)) <= 0:
		return {}
	var out: Dictionary = {"at": int(v["at"]), "day": maxi(1, int(v.get("day", 1))), "items": {}, "fish": 0, "trips": {}}
	out["fish"] = clampi(int(v.get("fish", 0)), 0, 99999)
	var items = v.get("items", {})
	if items is Dictionary:
		for id in items:
			if DB.item_defs.has(int(id)) and (out["items"] as Dictionary).size() < ITEMS_MAX:
				out["items"][int(id)] = clampi(int(items[id]), 0, 999999)
	var trips = v.get("trips", {})
	if trips is Dictionary:
		for key in trips:
			if (out["trips"] as Dictionary).size() < 16:
				out["trips"][String(key)] = clampi(int(trips[key]), 0, 999999)
	var told = v.get("tale")
	if told is Array and told.size() == tale().size() and told.all(func(n) -> bool: return n is int and n >= 0):
		out["tale"] = (told as Array).duplicate()
	return out


## «5 мин», «3 ч», «2 дн» — сколько игрока не было (без точки: её ставит фраза).
static func span_text(seconds: float) -> String:
	return Tr.shown(span_pack(seconds))


static func span_pack(seconds: float) -> String:
	if seconds < 3600.0:
		return Tr.pack("%d мин", [maxi(1, int(seconds / 60.0))])
	if seconds < 86400.0:
		return Tr.pack("%d ч", [int(seconds / 3600.0)])
	return Tr.pack("%d дн", [int(seconds / 86400.0)])


## Строки карточки вернувшемуся герою hero по отметке его ухода was: [[текст, значок], …],
## первая — приветствие. Сначала — его хозяйство, потом — мир: что выросло, что сделал сосед мира
## (ADR-016, этап В8) и кто заходил. У кого хозяйства нет, в карточке только мир. Пусто —
## показывать нечего: отметки нет, уходил меньше чем на Balance.AWAY_MIN или за это время
## ничего не случилось.
static func rows(hero, was: Dictionary) -> Array:
	return filled(packs(hero, was), hero)


## Карточка вернувшегося hero на его устройстве: строки хоста — на его языке, на месте пустой — кто его зовёт.
## Осталось одно приветствие — карточки нет.
static func filled(got: Array, hero) -> Array:
	var out: Array = []
	for row in got:
		if String(row[0]) == CALLS:
			out.append_array(call_rows(hero))
		else:
			out.append([Tr.shown(String(row[0])), int(row[1])])
	return out.slice(0, Away.ROWS_MAX + 1) if out.size() > 1 else []


## Строка без слов в карточке от хоста: сюда вернувшийся вставит, кто его зовёт (call_rows).
const CALLS: String = ""


## Кто зовёт: первые строки «?» его доски; остальных покажет колокольчик.
static func call_rows(hero) -> Array:
	var out: Array = []
	var calls: Array = FarmBoard.build(hero).get("calls", [])
	for c in calls.slice(0, CALLS_SHOWN):
		out.append([Tr.s("Зовёт %s — %s.") % [String(c["name"]), String(c["text"])], int(c["icon"])])
	if calls.size() > CALLS_SHOWN:
		out.append([Tr.s("И ещё зовут: %d — колокольчик покажет, кто и где.") % (calls.size() - CALLS_SHOWN), IDs.I.NONE])
	return out


## Строки rows, как их шлёт хост: Tr.pack — переведёт вернувшийся.
static func packs(hero, was: Dictionary) -> Array:
	# Новость о спавшем мире ждёт WOKE_KEEP секунд, дальше она устарела.
	if absi(Away.now() - woke_at) > WOKE_KEEP:
		woke = {}
	was = clean(was)
	if hero == null or not is_instance_valid(hero):
		return []
	var uid: int = WormPets.uid_of(hero)
	# Его не было дольше срока — хозяйство стало общим (NetLapse, этап С2): карточка об этом.
	var gone: Dictionary = NetLapse.take_note(uid)
	if not gone.is_empty():
		return lapse_rows(uid, gone, int(was.get("at", 0)))
	if was.is_empty():
		return []
	var have: Dictionary = holdings(uid)
	# Что выросло, пока мир спал, — первому вошедшему с хозяйством: у кого его нет, новость
	# остаётся следующему.
	var world: Dictionary = {}
	if _holds(have) or _holds(was):
		world = woke
		woke = {}
	var away: float = float(Away.now() - int(was["at"]))
	if away < Balance.AWAY_MIN:
		return []
	var out: Array = [[Tr.pack("С возвращением! Тебя не было %s.", [span_pack(away)]), IDs.I.NONE]]
	# Что прибавилось в его сундуках и ящиках.
	var goods: Dictionary = {}
	for id in have["items"]:
		var more: int = int(have["items"][id]) - int((was["items"] as Dictionary).get(id, 0))
		if more > 0:
			goods[id] = more
	if not goods.is_empty():
		out.append([Tr.pack("В сундуках прибавилось: %s.", [Away._listed_pack(goods)]), Away._top(goods)])
	# Рейсы его червей.
	var trips: int = 0
	var busy: Array = []
	for key in have["trips"]:
		var done: int = int(have["trips"][key]) - int((was["trips"] as Dictionary).get(key, 0))
		if done > 0:
			trips += done
			busy.append(key)
	if trips > 0:
		var who: String = _worm_word(String(busy[0])) if busy.size() == 1 else ""
		out.append([Tr.pack("%s сходил в рейсы: %d.", [who, trips]) if who != "" else Tr.pack("Черви сходили в рейсы: %d.", [trips]),
				IDs.I.WORM_BURROW])
	# Копилки: сколько оставил и сколько есть — зарплата, улов рыбаков и выручка продавца вместе.
	if int(have["fish"]) != int(was["fish"]):
		out.append([Tr.pack("В копилках было рыбок: %d, стало: %d.", [int(was["fish"]), int(have["fish"])]), IDs.I.FISH_PAIL])
	# История без него: раньше о ней говорил только журнал.
	var news: String = tale_row(was.get("tale", []))
	if news != "":
		out.append([news, IDs.I.GARLAND])
	if not (FarmBoard.build(hero).get("calls", []) as Array).is_empty():
		out.append([CALLS, IDs.I.NONE])
	# Мир спал и дошёл по часам: что выросло — первому вошедшему.
	out.append_array(Away.world_packs(world))
	# Что сделал сосед мира, пока его не было (ADR-016, этап В8).
	out.append_array(keeper_rows(int(was["day"])))
	# Кто заходил, пока его не было.
	var guests: Array = visitors(int(was["day"]), Chronicle.clean_text(Chronicle.nick_of(hero), Chronicle.NICK_MAX))
	if not guests.is_empty():
		out.append([Tr.pack("Заходили: %s.", [Chronicle.names_pack(guests, GUESTS_SHOWN)]), IDs.I.NONE])
	if out.size() == 1:
		return []
	return out.slice(0, Away.ROWS_MAX + 1)


## Что в истории нового с отметки was — одной строкой, словами хроники мира (Chronicle.sentences), Tr.pack. "" —
## ничего или отметка старой сборки. Строка длинная — уступает то, что было раньше: в журнале оно есть.
static func tale_row(was: Array) -> String:
	if was.is_empty():
		return ""
	var now: Array = tale()
	var parts: Array = []
	if int(now[4]) > int(was[4]):
		parts.append(Tr.word("На стук снизу ответили"))
	var letters: Array = []
	for land in SevenLetters.LANDS.size():
		if ((int(now[0]) & ~int(was[0])) >> land) & 1:
			letters.append(Tr.quoted(SevenLetters.TITLES[land]))
	if letters.size() > TALE_LETTERS:
		parts.append(Tr.pack("Сложено писем: %d", [letters.size()]))
	elif not letters.is_empty():
		parts.append(Tr.pack("Сложено: %s", [Tr.join(letters)]))
	if int(was[1]) == 0 and int(now[1]) > 0:
		parts.append(Tr.pack("За озером выросла роща «%s»", [StarEchoSong.packed(Game.star_song.tune(Game.star_song.color))]))
	if int(now[1]) > maxi(1, int(was[1])):
		# TRANSLATORS: карточка вернувшемуся в сетевой мир: друзья дали имена новым местам за озером; %d — скольким
		parts.append(Tr.pack("Новых имён за озером: %d", [int(now[1]) - maxi(1, int(was[1]))]))
	if int(now[2]) > int(was[2]):
		# TRANSLATORS: карточка вернувшемуся в сетевой мир: на сигнал котёнок впервые спел имя рощи сам, без повторов
		parts.append(Tr.word("Котёнок запел сам"))
	if int(now[3]) > int(was[3]):
		parts.append(Tr.word("В новом мире посажено семечко"))
	while not parts.is_empty():
		var row: String = Tr.pack("%s %s.", [Tr.word(Knock.TITLE), Tr.join(parts, ". ")])
		if _fits(row):
			return row
		parts.pop_front()
	return ""


## Влезает ли строка карточки.
static func _fits(row: String) -> bool:
	return Tr.shown(row).to_utf8_buffer().size() <= ROW_BYTES


## Новичку, которого позвали посреди истории: что здесь уже было — одной строкой ленты, под тем же заголовком, что у
## карточки. Собрана Tr.pack: переведёт он сам. "" — ещё ничего: на первый стук его и так зовёт карточка. Вернувшемуся
## то же говорит tale_row.
static func tale_so_far() -> String:
	var parts: Array = []
	var song: StarEchoSong = Game.star_song
	if Tech.letters_done() > 0:
		# TRANSLATORS: новичку в сетевой игре: сколько писем из семи друзья уже собрали по кусочкам
		parts.append(Tr.pack("Писем Первой семёрки сложено: %d из %d.", [Tech.letters_done(), SevenLetters.LANDS.size()]))
	if song.color != 0:
		parts.append(Tr.pack("За озером растёт роща «%s».", [StarEchoSong.packed(song.tune(song.color))]))
	if parts.is_empty() and Game.knock.state >= Knock.St.ANSWERED:
		parts.append(Tr.word("Снизу стучали, и твои друзья ответили."))
	if parts.is_empty():
		return ""
	# TRANSLATORS: {title} — «Кто стучит?», {tale} — одно-два предложения о том, что уже случилось
	return Tr.pack("{title} {tale} Всё записано в журнале (J).", {"title": Tr.word(Knock.TITLE), "tale": Tr.join(parts, " ")})


## Карточка хозяину uid, чьё хозяйство стало общим, пока его не было (gone — запись
## NetLapse.freed, left — когда он ушёл по отметке ухода; 0 — отметки нет). Что прибавилось в
## сундуках, тут не считаем: сундуки уже не его.
static func lapse_rows(uid: int, gone: Dictionary, left: int = 0) -> Array:
	var since: int = left if left > 0 else int(gone.get("seen", 0))
	var out: Array = [[Tr.pack("С возвращением! Тебя не было %s.", [span_pack(float(Away.now() - since))]), IDs.I.NONE]
			if since > 0 else [Tr.word("С возвращением!"), IDs.I.NONE]]
	out.append([Tr.pack("Тебя не было больше %d дней — твоё хозяйство стало общим: его могли разобрать другие котики.",
			[NetLapse.days]), IDs.I.CHEST])
	out.append([Tr.word("Герой и рюкзак — на месте. Построишь новое — оно снова будет твоим."), IDs.I.NONE])
	var cats: int = Workers.waiting_of(uid).size()
	if cats > 0:
		out.append([Tr.pack("Котики-работники тебя ждут: поставь рабочее место — придут. Их: %d.", [cats]), IDs.I.WORK_BASKET])
	return out


## Имя червя из норы по ключу "x,y" словом для Tr.pack ("" — норы уже нет).
static func _worm_word(key: String) -> String:
	var parts: PackedStringArray = key.split(",")
	if parts.size() != 2:
		return ""
	var b: WormBurrow = World.machines.get(Vector2i(int(parts[0]), int(parts[1]))) as WormBurrow
	return b.worm_word() if b != null and is_instance_valid(b) and b.has_worm else ""


## Есть ли у игрока что-то в мире — по записи holdings или по отметке ухода: вещи в его
## сундуках и ящиках, рыбки в копилках, черви, рабочие места.
static func _holds(d: Dictionary) -> bool:
	return not (d.get("items", {}) as Dictionary).is_empty() or int(d.get("fish", 0)) > 0 \
			or not (d.get("trips", {}) as Dictionary).is_empty() or bool(d.get("farm", false))


## Что сделал сосед мира со смены day — по хронике мира (Chronicle): {"n": счёт его работы
## (ключи Chronicle.WORK), "lib": названия построек из устава мира, "own": сколько своих
## построек он придумал и построил, "mine": которую по счёту шахту открыл последней (0 — новых
## не было)}. Запись хроники, начатая раньше смены ухода, шла ещё при игроке — она не в счёт.
static func keeper_since(day: int) -> Dictionary:
	var n: Dictionary = {}
	var lib: Array = []
	var own: int = 0
	var mine: int = 0
	for rec in Chronicle.list:
		if not (rec is Dictionary) or int((rec as Dictionary).get("a", 0)) < day:
			continue
		var counts = (rec as Dictionary).get("n", {})
		if counts is Dictionary:
			for key in counts:
				n[String(key)] = int(n.get(String(key), 0)) + int(counts[key])
		for e in (rec as Dictionary).get("ev", []):
			if not (e is Array) or (e as Array).size() < 4:
				continue
			match String(e[0]):
				"lib":
					if String(e[1]) != "" and not lib.has(String(e[1])):
						lib.append(String(e[1]))
				"own":
					own += maxi(1, int(e[3]))
				"mine":
					mine = maxi(mine, int(e[3]))
	return {"n": n, "lib": lib, "own": own, "mine": mine}


## Строки карточки о соседе мира со смены day (пусто — соседа в мире нет или он ничего не
## сделал): три самых больших счёта его работы, новые постройки, новая шахта. Названия своих
## построек соседа сочинила модель — в карточке только сколько их: карточку собирает хост и не
## знает, открыт ли вернувшемуся свой текст (docs/chat.md; страница «Мир» журнала прячет их на
## его устройстве сама).
static func keeper_rows(day: int) -> Array:
	var name: String = Chronicle.clean_text(String(WorldPack.keeper().get("name", "")), Chronicle.NICK_MAX)
	if name == "":
		return []
	var did: Dictionary = keeper_since(day)
	var out: Array = []
	var counts: Dictionary = did["n"]
	var work: Array = []
	for k in Chronicle.WORK.size():
		if int(counts.get(Chronicle.WORK[k][0], 0)) > 0:
			work.append(k)
	# Больше — раньше; поровну — в порядке хроники.
	work.sort_custom(func(a: int, b: int) -> bool:
		var count_a: int = int(counts[Chronicle.WORK[a][0]])
		var count_b: int = int(counts[Chronicle.WORK[b][0]])
		return count_a > count_b or (count_a == count_b and a < b))
	var parts: Array = []
	for k in work.slice(0, KEEPER_WORK_SHOWN):
		parts.append(Tr.pack("%s: %d", [Tr.word(String(Chronicle.WORK[k][1])), int(counts[Chronicle.WORK[k][0]])]))
	if not parts.is_empty():
		out.append([Tr.pack("%s за это время — %s.", [Tr.word(name), Tr.join(parts)]), IDs.I.STONE])
	var built: String = _built_line(did["lib"], int(did["own"]))
	if built != "":
		out.append([built, IDs.I.PLANKS])
	if int(did["mine"]) > 0:
		out.append([Tr.join([Tr.pack("Порода в шахте соседа кончилась — открыта новая рядом, уже %d-я", [int(did["mine"])]), "."], ""),
				IDs.I.STONE])
	return out


## Строка о новых постройках соседа ("" — их нет): названия построек устава — сколько влезет в
## пакет, не больше KEEPER_BUILT_SHOWN; не влезло ни одно — только сколько их; и сколько своих
## построек он придумал и построил.
static func _built_line(lib: Array, own: int) -> String:
	var tail: String = Tr.join([Tr.pack("Придумано и построено своих построек: %d", [own]), "."], "") if own > 0 else ""
	if lib.is_empty():
		return tail
	var line: String = ""
	for shown in range(mini(lib.size(), KEEPER_BUILT_SHOWN), -1, -1):
		var listed: Array = []
		for title in lib.slice(0, shown):
			listed.append(Tr.quoted(String(title)))
		var what: Array = [Tr.join(listed)]
		if shown == 0:
			what = [str(lib.size())]
		elif lib.size() > shown:
			what.append(Tr.pack(" и ещё %d", [lib.size() - shown]))
		var head: String = Tr.word("Новая постройка") if lib.size() == 1 else Tr.word("Новые постройки")
		line = Tr.pack("%s: %s.", [head, Tr.join(what, "")])
		if tail != "":
			line = Tr.join([line, tail], " ")
		if _fits(line):
			break
	return line


## Кто играл в мире со смены day (по хронике мира), кроме самого игрока me.
static func visitors(day: int, me: String) -> Array:
	var out: Array = []
	for rec in Chronicle.list:
		if not (rec is Dictionary) or int((rec as Dictionary).get("b", 0)) < day:
			continue
		for nick in (rec as Dictionary).get("who", []):
			if String(nick) != me and not out.has(String(nick)):
				out.append(String(nick))
	return out
