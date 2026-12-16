class_name CallPlan
extends RefCounted
## Зов закрытой игры: когда и о чём звать уведомлением (ADR-018, § 2.2; этап В9в, #915).
##
## Здесь только расчёт — без телефона и без часов системы. По тому, когда началась и когда
## закрылась игра, и по делам, которые кончатся без игрока, plan() отвечает списком уведомлений:
## когда и какими словами. Дела даёт CallDeeds, ставит уведомления на телефоне PhoneCalls —
## модулем уведомлений Android в сборке через Gradle (ADR-018 § 2.5, § 2.6).
##
## Правила (ADR-018, § 2.2):
##  * зовём о деле, которое игрок запустил сам и которое теперь ждёт его: червь съел лакомства
##    или наполнил ящик, цветок света раскрылся. «Заходи» и «мы скучаем» не шлём;
##  * зовём не тогда, когда дело кончилось, а на следующий день в привычный час — в тот, когда
##    началась прошлая игра;
##  * тихие часы зашиты: в будни — только с 15:00 до 19:30, в выходные — с 10:00 до 19:30;
##    привычный час мимо — ближайшее разрешённое время того же дня;
##  * не раньше чем через Balance.CALL_GAP_HOURS после выхода;
##  * не чаще одного в день; дела одного дня — одним сообщением; о том же деле второй раз не
##    зовём; новых дел нет — тишина;
##  * три уведомления без входа в игру — и тишина, пока игрок не зайдёт сам: за один уход
##    больше Balance.CALL_ROW_MAX не ставим;
##  * выключено, пока не включили;
##  * три текста на событие, от имени того, кто зовёт; тот же дважды подряд не идёт.
##
## Дело — словарь: key — что и где, свой у каждого случая (второй голод того же червя — новый
## ключ); kind — «treats» (кончились лакомства), «full» (полон ящик) или «bloom» (цветок
## раскрылся); who — кто зовёт, как его видит игрок; n — число к тексту (рейсов); at — когда дело
## кончится или кончилось, секунды Unix.
##
## Память — словарь в профиле: on — зов включён; told — ключи дел, о которых уже звали; last —
## какой текст шёл последним у каждого события.

const DAY: int = 86400
## Название игры в заголовке уведомления.
const TITLE: String = "Мур-Глитч"   # i18n: нет — имя игры
## Тексты зова: событие → три варианта. {who} — кто зовёт, {n} и {trips} — сколько рейсов.
# i18n: таблица
const TEXTS: Dictionary = {
	"treats": [
		"{who} сходил в {n} {trips} и ждёт лакомств.",
		"{who} вернулся из рейсов и проголодался.",
		"Кормушка пуста: {who} ждёт лакомств.",
	],
	"full": [
		"{who} наполнил ящик доверху и отдыхает.",
		"Ящик полон: {who} привёз всё, что влезло.",
		"{who} ждёт у норы: класть груз больше некуда.",
	],
	"bloom": [
		"{who} раскрылся.",
		"{who} раскрылся: лепестки готовы.",
		"{who} распустился и светится.",
	],
}


# ------------------------------------------------------------------ ЧАСЫ

## Местный день: номер суток от 1 января 1970. bias_min — сколько минут местное время впереди
## всемирного (Time.get_time_zone_from_system().bias).
static func local_day(unix: int, bias_min: int) -> int:
	return floori(float(unix + bias_min * 60) / float(DAY))


## Минута местного дня: 0 — полночь, 16 * 60 — четыре часа дня.
static func local_minute(unix: int, bias_min: int) -> int:
	return posmod(unix + bias_min * 60, DAY) / 60


## Выходной ли местный день: суббота или воскресенье (1 января 1970 — четверг).
static func is_weekend(day: int) -> bool:
	var weekday: int = posmod(day + 4, 7)   # 0 — воскресенье, 6 — суббота
	return weekday == 0 or weekday == 6


## Когда в этот день можно звать: минуты от полуночи, с x по y.
static func window(day: int) -> Vector2i:
	return Vector2i(Balance.CALL_WEEKEND_FROM if is_weekend(day) else Balance.CALL_WEEKDAY_FROM, Balance.CALL_UNTIL)


## Когда звать в местный день day, секунды Unix: в привычную минуту usual, а если она мимо
## разрешённого времени — в ближайшую разрешённую того же дня.
static func slot(day: int, usual: int, bias_min: int) -> int:
	var w: Vector2i = window(day)
	return day * DAY + clampi(usual, w.x, w.y) * 60 - bias_min * 60


# ------------------------------------------------------------------ ПЛАН

## Уведомления на время, пока игра закрыта. start — когда началась эта игра (её час и есть
## привычный), close — когда её закрывают, секунды Unix; deeds — дела, которые кончились или
## кончатся без игрока; memo — память зова. Ответ — не больше Balance.CALL_ROW_MAX записей по
## порядку времени: at — когда звать, keys — о каких делах, kind и pick — событие и номер
## текста, title и text — что написать. Пусто — тишина.
static func plan(start: int, close: int, bias_min: int, deeds: Array, memo: Dictionary = {}) -> Array:
	if not bool(memo.get("on", false)):
		return []
	var told: Array = memo.get("told", [])
	var usual: int = local_minute(start, bias_min)
	var first_day: int = local_day(start, bias_min) + 1
	var ready_from: int = close + Balance.CALL_GAP_HOURS * 3600
	# Дела — по дням зова: каждое встаёт на первый день, когда привычный час уже не раньше
	# конца дела и не слишком скоро после выхода.
	var by_day: Dictionary = {}
	for d in deeds:
		if not (d is Dictionary):
			continue
		var key: String = String(d.get("key", ""))
		var kind: String = String(d.get("kind", ""))
		if key == "" or told.has(key) or not TEXTS.has(kind):
			continue
		var ready: int = maxi(int(d.get("at", close)), ready_from)
		var day: int = maxi(first_day, local_day(ready, bias_min))
		if slot(day, usual, bias_min) < ready:
			day += 1
		if not by_day.has(day):
			by_day[day] = []
		(by_day[day] as Array).append(d)
	var days: Array = by_day.keys()
	days.sort()
	var last: Dictionary = (memo.get("last", {}) as Dictionary).duplicate()
	var out: Array = []
	for day in days:
		if out.size() >= Balance.CALL_ROW_MAX:
			break
		var group: Array = by_day[day]
		var lead: Dictionary = group[0]
		var kind: String = String(lead["kind"])
		var pick: int = next_pick(kind, int(last.get(kind, -1)), int(lead.get("n", 0)))
		last[kind] = pick
		var keys: Array = []
		for d in group:
			keys.append(String(d["key"]))
		out.append({"at": slot(int(day), usual, bias_min), "keys": keys, "kind": kind, "pick": pick,
				"title": TITLE, "text": text(lead, pick, group.size() - 1)})
	return out


## Номер текста события kind после текста last: следующий по кругу — тот же дважды подряд не
## идёт. Текст с числом рейсов без числа не годится: берём следующий за ним.
static func next_pick(kind: String, last: int, n: int) -> int:
	var count: int = (TEXTS[kind] as Array).size()
	var pick: int = posmod(last + 1, count)
	if n <= 0 and String(TEXTS[kind][pick]).contains("{n}"):
		pick = posmod(pick + 1, count)
	return pick


## Слова уведомления о деле deed текстом номер pick; more — сколько ещё дел ждёт вместе с ним.
static func text(deed: Dictionary, pick: int, more: int = 0) -> String:
	var n: int = int(deed.get("n", 0))
	var line: String = Tr.f(String(TEXTS[String(deed["kind"])][pick]), {"who": String(deed.get("who", "")), "n": n,
			"trips": Tr.n(n, ["рейс", "рейса", "рейсов"])})
	if more > 0:
		line += " " + Tr.f("И ещё {n} {deeds}.", {"n": more, "deeds": Tr.n(more, ["дело ждёт", "дела ждут", "дел ждут"])})
	return line


# ------------------------------------------------------------------ ПАМЯТЬ

## Игру открыли в миг opened: что из плана calls успело прозвучать, то запоминаем — о тех делах
## больше не зовём, а следующий текст события будет другим. Что не успело — снято: игрок уже
## здесь. Ответ — новая память (memo не меняется).
static func settle(memo: Dictionary, calls: Array, opened: int) -> Dictionary:
	var told: Array = (memo.get("told", []) as Array).duplicate()
	var last: Dictionary = (memo.get("last", {}) as Dictionary).duplicate()
	for c in calls:
		if not (c is Dictionary) or int(c.get("at", 0)) > opened:
			continue
		for key in c.get("keys", []):
			if not told.has(String(key)):
				told.append(String(key))
		last[String(c.get("kind", ""))] = int(c.get("pick", 0))
	# Память не растёт без конца: старые дела давно решены, их ключи больше не встретятся.
	while told.size() > Balance.CALL_TOLD_MAX:
		told.remove_at(0)
	return {"on": bool(memo.get("on", false)), "told": told, "last": last}


## Сколько уведомлений плана calls прозвучало к мигу now (для хроники и проверок).
static func rang(calls: Array, now: int) -> int:
	var count: int = 0
	for c in calls:
		if c is Dictionary and int(c.get("at", 0)) <= now:
			count += 1
	return count
