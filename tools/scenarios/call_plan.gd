extends ScenarioBase
## Зов закрытой игры (ADR-018, § 2.2; этап В9в): расчёт «когда и о чём звать» — CallPlan.
## Телефона и часов системы тут нет: в расчёт идут секунды Unix и сдвиг местного времени.
## Неделя проверок — с понедельника 14 декабря 2026 года, местное время — всемирное + 3 часа.
##  * привычный час — когда началась прошлая игра; зовём на следующий день в этот час;
##  * тихие часы: привычный час в школьное время — сдвиг на 15:00, вечером — на 19:30, в
##    выходной зовём с 10:00; на всей неделе зов не выходит из разрешённого времени;
##  * ночная игра через полночь и игра длиннее суток: не раньше чем через восемь часов после
##    выхода;
##  * дела одного дня — одним сообщением, дела разных дней — по одному в день;
##  * три уведомления за один уход — четвёртого нет;
##  * о деле, о котором уже звали, второй раз не зовём; выключено — тишина;
##  * три текста на событие: тот же дважды подряд не идёт, текст с числом рейсов без числа не
##    берётся; слова — от имени того, кто зовёт, без «скорее» и счёта дней;
##  * память: прозвучавшее запоминается, не успевшее — снято, список не растёт без конца.

## Понедельник 14.12.2026 — номер суток от 1 января 1970.
const MONDAY: int = 20801
## Местное время проверок: всемирное + 3 часа.
const BIAS: int = 180
const ON: Dictionary = {"on": true}


func run() -> void:
	_clock()
	_usual_hour()
	_quiet_hours()
	_gap_after_close()
	_groups()
	_three_in_a_row()
	_told_and_off()
	_texts()
	_memory()
	finish()


## Секунды Unix местного времени: день недели проверок (0 — понедельник) и час с минутами.
func _t(day: int, hour: int, minute: int = 0, bias: int = BIAS) -> int:
	return (MONDAY + day) * CallPlan.DAY + (hour * 60 + minute) * 60 - bias * 60


## Когда прозвучит уведомление: «день недели проверок, часы:минуты» — так строка читается в логе.
func _when(unix: int, bias: int = BIAS) -> String:
	var minute: int = CallPlan.local_minute(unix, bias)
	return "%d, %02d:%02d" % [CallPlan.local_day(unix, bias) - MONDAY, minute / 60, minute % 60]


func _worm(key: String, at: int, n: int = 12) -> Dictionary:
	return {"key": key, "kind": "treats", "who": "Буся", "n": n, "at": at}


func _flower(key: String, at: int) -> Dictionary:
	return {"key": key, "kind": "bloom", "who": "Красный цветок света", "at": at}


## Одно дело червя сразу после выхода: когда позовут.
func _one(start: int, close: int, bias: int = BIAS) -> String:
	var calls: Array = CallPlan.plan(start, close, bias, [_worm("w", close + 1200)], ON)
	return _when(int(calls[0]["at"]), bias) if calls.size() == 1 else "звонков %d" % calls.size()


# ------------------------------------------------------------------ ЧАСЫ

func _clock() -> void:
	ok("14 декабря 2026 — понедельник: местный день и минута дня считаются по сдвигу времени",
			CallPlan.local_day(_t(0, 0, 0), BIAS) == MONDAY and CallPlan.local_day(_t(0, 23, 59), BIAS) == MONDAY
			and CallPlan.local_day(_t(1, 0, 0), BIAS) == MONDAY + 1 and CallPlan.local_minute(_t(0, 16, 10), BIAS) == 16 * 60 + 10
			and CallPlan.local_minute(_t(0, 2, 30), BIAS) == 150)
	var weekends: Array = []
	for d in 7:
		weekends.append(CallPlan.is_weekend(MONDAY + d))
	ok("выходные — суббота и воскресенье", weekends == [false, false, false, false, false, true, true], str(weekends))
	ok("разрешённое время: в будни с 15:00, в выходные с 10:00, всегда до 19:30",
			CallPlan.window(MONDAY) == Vector2i(15 * 60, 19 * 60 + 30) and CallPlan.window(MONDAY + 5) == Vector2i(10 * 60, 19 * 60 + 30),
			"%s | %s" % [CallPlan.window(MONDAY), CallPlan.window(MONDAY + 5)])


# ------------------------------------------------------------------ КОГДА

func _usual_hour() -> void:
	ok("играл в понедельник в 16:10 — позовут во вторник в 16:10: на следующий день в привычный час",
			_one(_t(0, 16, 10), _t(0, 16, 50)) == "1, 16:10", _one(_t(0, 16, 10), _t(0, 16, 50)))
	ok("час считается по часам телефона: в другом поясе — тот же местный час",
			_one(_t(0, 16, 10, -300), _t(0, 16, 50, -300), -300) == "1, 16:10", _one(_t(0, 16, 10, -300), _t(0, 16, 50, -300), -300))
	var calls: Array = CallPlan.plan(_t(0, 16, 10), _t(0, 16, 50), BIAS, [_worm("w", _t(0, 17, 10))], ON)
	ok("уведомление называет игру, дело и того, кто зовёт", calls.size() == 1 and String(calls[0]["title"]) == "Мур-Глитч"
			and String(calls[0]["text"]) == "Буся сходил в 12 рейсов и ждёт лакомств." and calls[0]["keys"] == ["w"]
			and String(calls[0]["kind"]) == "treats", str(calls))


func _quiet_hours() -> void:
	var school: String = _one(_t(0, 8, 0), _t(0, 8, 30))
	var evening: String = _one(_t(0, 21, 0), _t(0, 21, 40))
	ok("привычный час в школьное время (8:00) — зовём в 15:00; вечером (21:00) — в 19:30",
			school == "1, 15:00" and evening == "1, 19:30", "%s | %s" % [school, evening])
	var saturday: String = _one(_t(4, 11, 0), _t(4, 11, 30))
	var early: String = _one(_t(4, 8, 0), _t(4, 8, 30))
	var monday: String = _one(_t(6, 12, 0), _t(6, 12, 30))
	ok("в выходной зовём с 10:00: пятничные 11:00 — в субботу в 11:00, 8:00 — в 10:00; воскресные 12:00 — в понедельник в 15:00",
			saturday == "5, 11:00" and early == "5, 10:00" and monday == "7, 15:00", "%s | %s | %s" % [saturday, early, monday])
	# Вся неделя: когда бы игра ни началась, зов не выходит из разрешённого времени.
	var bad: Array = []
	var seen: int = 0
	for step in range(0, 7 * 24 * 60, 37):
		var start: int = _t(0, 0, 0) + step * 60
		var close: int = start + 40 * 60
		var calls: Array = CallPlan.plan(start, close, BIAS, [_worm("w", close + 600)], ON)
		seen += 1
		if calls.size() != 1:
			bad.append("%s: звонков %d" % [_when(start), calls.size()])
			continue
		var at: int = int(calls[0]["at"])
		var day: int = CallPlan.local_day(at, BIAS)
		var minute: int = CallPlan.local_minute(at, BIAS)
		var w: Vector2i = CallPlan.window(day)
		if minute < w.x or minute > w.y or day <= CallPlan.local_day(start, BIAS) or at < close + Balance.CALL_GAP_HOURS * 3600 \
				or at > close + 2 * CallPlan.DAY:
			bad.append("%s → %s" % [_when(start), _when(at)])
	ok("неделя игр через каждые 37 минут (%d стартов): зов всегда на другой день, в разрешённое время, не раньше восьми часов и не позже двух суток после выхода" % seen,
			bad.is_empty(), str(bad.slice(0, 5)))


func _gap_after_close() -> void:
	var night: String = _one(_t(0, 23, 50), _t(1, 0, 30))
	ok("ночная игра через полночь (23:50–0:30): зовём вечером того же дня, в 19:30, — не через сутки",
			night == "1, 19:30", night)
	var long: String = _one(_t(0, 16, 0), _t(1, 15, 30))
	ok("игру закрыли за полчаса до привычного часа: звать сразу — дёргать, зовём через день",
			long == "2, 16:00", long)


# ------------------------------------------------------------------ О ЧЁМ

func _groups() -> void:
	var start: int = _t(0, 16, 10)
	var close: int = _t(0, 16, 50)
	var two: Array = CallPlan.plan(start, close, BIAS, [_worm("w", close + 600),
			{"key": "box", "kind": "full", "who": "Тоша", "at": close + 900}], ON)
	ok("два дела одного дня — одно сообщение: говорит первое дело, о втором — «и ещё одно»", two.size() == 1
			and two[0]["keys"] == ["w", "box"] and String(two[0]["text"]) == "Буся сходил в 12 рейсов и ждёт лакомств. И ещё 1 дело ждёт.",
			str(two))
	var many: Array = CallPlan.plan(start, close, BIAS, [_worm("w", close + 600), _flower("f1", close + 700),
			_flower("f2", close + 800), _flower("f3", close + 900), _flower("f4", close + 950), _flower("f5", close + 990)], ON)
	ok("шесть дел одного дня — тоже одно сообщение", many.size() == 1 and (many[0]["keys"] as Array).size() == 6
			and String(many[0]["text"]).ends_with("И ещё 5 дел ждут."), str(many))
	# Цветок раскроется в среду ночью, второй — в пятницу вечером, уже после привычного часа.
	var spread: Array = CallPlan.plan(start, close, BIAS, [_flower("late", _t(4, 20, 0)), _worm("w", close + 600),
			_flower("wed", _t(2, 3, 0))], ON)
	var times: Array = []
	for c in spread:
		times.append(_when(int(c["at"])))
	ok("дела разных дней — по одному уведомлению в день, по порядку: червь — завтра, цветок — в день, когда раскрылся, вечерний цветок — назавтра",
			times == ["1, 16:10", "2, 16:10", "5, 16:10"] and spread[0]["keys"] == ["w"] and spread[1]["keys"] == ["wed"]
			and spread[2]["keys"] == ["late"], str(times))
	ok("о цветке говорит цветок", spread.size() == 3 and String(spread[1]["text"]) == "Красный цветок света раскрылся.",
			String(spread[1]["text"]) if spread.size() == 3 else "")


func _three_in_a_row() -> void:
	var start: int = _t(0, 16, 10)
	var close: int = _t(0, 16, 50)
	var deeds: Array = [_worm("w", close + 600)]
	for d in range(2, 7):
		deeds.append(_flower("f%d" % d, _t(d, 9, 0)))
	var calls: Array = CallPlan.plan(start, close, BIAS, deeds, ON)
	var days: Array = []
	for c in calls:
		days.append(CallPlan.local_day(int(c["at"]), BIAS) - MONDAY)
	ok("шесть дел в шесть разных дней: три уведомления без входа в игру — и тишина",
			calls.size() == Balance.CALL_ROW_MAX and Balance.CALL_ROW_MAX == 3 and days == [1, 2, 3], str(days))
	ok("к четвёртому дню прозвучали все три, к утру второго — одно", CallPlan.rang(calls, _t(4, 0, 0)) == 3
			and CallPlan.rang(calls, _t(2, 9, 0)) == 1 and CallPlan.rang(calls, close) == 0)
	# Игрок зашёл сам: что прозвучало — запомнено, об остальных делах зовём заново.
	var opened: int = _t(3, 18, 0)
	var memo: Dictionary = CallPlan.settle(ON, calls, opened)
	var again: Array = CallPlan.plan(opened, opened + 1800, BIAS, deeds, memo)
	var keys: Array = []
	for c in again:
		keys.append_array(c["keys"])
	ok("зашёл сам на четвёртый день — счёт начат заново: о прозвучавших делах молчим, об остальных зовём снова, по одному в день",
			memo["told"] == ["w", "f2", "f3"] and again.size() == 3 and keys == ["f4", "f5", "f6"], "%s | %s" % [str(memo["told"]), str(keys)])


func _told_and_off() -> void:
	var start: int = _t(0, 16, 10)
	var close: int = _t(0, 16, 50)
	var deed: Dictionary = _worm("w", close + 600)
	ok("зов выключен, пока его не включили: без памяти и с «on: false» — тишина",
			CallPlan.plan(start, close, BIAS, [deed]).is_empty() and CallPlan.plan(start, close, BIAS, [deed], {"on": false}).is_empty())
	ok("о деле, о котором уже звали, второй раз не зовём; новых дел нет — тишина",
			CallPlan.plan(start, close, BIAS, [deed], {"on": true, "told": ["w"]}).is_empty()
			and CallPlan.plan(start, close, BIAS, [], ON).is_empty())
	var mixed: Array = CallPlan.plan(start, close, BIAS, [deed, _flower("f", close + 600)], {"on": true, "told": ["w"]})
	ok("старое дело и новое — зовёт только новое", mixed.size() == 1 and mixed[0]["keys"] == ["f"], str(mixed))
	var junk: Array = CallPlan.plan(start, close, BIAS, [{"key": "", "kind": "treats"}, {"key": "x", "kind": "скучаем"}, "мусор"], ON)
	ok("дело без ключа и событие, которого нет в списке («мы скучаем»), не зовут", junk.is_empty(), str(junk))


# ------------------------------------------------------------------ СЛОВА

func _texts() -> void:
	var notes: Array = []
	var kinds: Array = CallPlan.TEXTS.keys()
	for kind in kinds:
		var lines: Array = CallPlan.TEXTS[kind]
		if lines.size() != 3:
			notes.append("%s: текстов %d" % [kind, lines.size()])
		var seen: Dictionary = {}
		for i in lines.size():
			var line: String = CallPlan.text({"kind": kind, "who": "Земляничка", "n": 12}, i)
			seen[line] = true
			var low: String = line.to_lower()
			if line.contains("{") or not line.contains("Земляничка") or line.length() > 60:
				notes.append("%s %d: «%s»" % [kind, i, line])
			for word in ["скорее", "успей", "заходи", "скуча", "подряд", "!"]:
				if low.contains(word):
					notes.append("%s %d: «%s» в «%s»" % [kind, i, word, line])
		if seen.size() != lines.size():
			notes.append("%s: тексты повторяются" % kind)
	ok("у каждого события три разных текста: от имени того, кто зовёт, не длиннее 60 знаков, без «скорее», «успей», «заходи» и восклицаний",
			notes.is_empty() and kinds == ["treats", "full", "bloom"], str(notes))
	var trips: Array = []
	for n in [1, 3, 12, 21]:
		trips.append(CallPlan.text(_worm("w", 0, n), 0))
	ok("число рейсов — по-русски: 1 рейс, 3 рейса, 12 рейсов, 21 рейс", trips == ["Буся сходил в 1 рейс и ждёт лакомств.",
			"Буся сходил в 3 рейса и ждёт лакомств.", "Буся сходил в 12 рейсов и ждёт лакомств.", "Буся сходил в 21 рейс и ждёт лакомств."],
			str(trips))
	ok("ещё дела — по-русски: 1 дело ждёт, 2 дела ждут, 5 дел ждут", CallPlan.text(_flower("f", 0), 0, 1).ends_with("И ещё 1 дело ждёт.")
			and CallPlan.text(_flower("f", 0), 0, 2).ends_with("И ещё 2 дела ждут.") and CallPlan.text(_flower("f", 0), 0, 5).ends_with("И ещё 5 дел ждут."))
	# Тот же текст дважды подряд не идёт: каждый новый зов берёт следующий.
	var picks: Array = []
	var last: int = -1
	for i in 5:
		last = CallPlan.next_pick("treats", last, 12)
		picks.append(last)
	ok("тексты идут по кругу: тот же дважды подряд не идёт", picks == [0, 1, 2, 0, 1], str(picks))
	var blind: Array = []
	last = -1
	for i in 4:
		last = CallPlan.next_pick("treats", last, 0)
		blind.append(last)
	ok("рейсов не сосчитали — текст с числом не берётся", blind == [1, 2, 1, 2], str(blind))
	var start: int = _t(0, 16, 10)
	var close: int = _t(0, 16, 50)
	var after: Array = CallPlan.plan(start, close, BIAS, [_worm("w2", close + 600)], {"on": true, "last": {"treats": 0}})
	ok("память помнит прошлый текст: после первого идёт второй", after.size() == 1 and int(after[0]["pick"]) == 1
			and String(after[0]["text"]) == "Буся вернулся из рейсов и проголодался.", str(after))
	# В одном плане два зова червей в разные дни — тексты тоже разные.
	var two: Array = CallPlan.plan(start, close, BIAS, [_worm("a", close + 600), _worm("b", _t(2, 9, 0))], ON)
	ok("два зова одного события в одном плане — разными словами", two.size() == 2 and int(two[0]["pick"]) == 0
			and int(two[1]["pick"]) == 1, str(two))


# ------------------------------------------------------------------ ПАМЯТЬ

func _memory() -> void:
	var calls: Array = [{"at": 100, "keys": ["a", "b"], "kind": "treats", "pick": 2}, {"at": 200, "keys": ["c"], "kind": "bloom", "pick": 1},
			{"at": 300, "keys": ["d"], "kind": "full", "pick": 0}]
	var memo: Dictionary = CallPlan.settle({"on": true, "told": ["z"], "last": {"full": 2}}, calls, 250)
	ok("игру открыли: прозвучавшее запомнено (дела и тексты), не успевшее — снято, включённость та же",
			memo["told"] == ["z", "a", "b", "c"] and memo["last"] == {"full": 2, "treats": 2, "bloom": 1} and bool(memo["on"]),
			str(memo))
	var source: Dictionary = {"on": true, "told": ["z"], "last": {}}
	CallPlan.settle(source, calls, 1000)
	ok("память, которую дали, расчёт не меняет: ответ — новая", source["told"] == ["z"] and (source["last"] as Dictionary).is_empty())
	var long_told: Array = []
	for i in Balance.CALL_TOLD_MAX + 10:
		long_told.append("k%d" % i)
	var capped: Dictionary = CallPlan.settle({"on": true, "told": long_told}, calls, 150)
	ok("память не растёт без конца: помнит последние %d дел" % Balance.CALL_TOLD_MAX,
			(capped["told"] as Array).size() == Balance.CALL_TOLD_MAX and (capped["told"] as Array).back() == "b"
			and not (capped["told"] as Array).has("k0"), str((capped["told"] as Array).size()))
	ok("выключенный зов остаётся выключенным", not bool(CallPlan.settle({}, calls, 1000)["on"]))
