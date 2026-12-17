class_name DailyWorld
extends RefCounted
## Мир дня (docs/adr/0023-daily-world.md, идея из Noita: «забег дня» — у всех один сид).
## Сегодня у всех котиков один и тот же мир, завтра другой.
##
##   * Номер мира дня — сама дата числом: 13 декабря 2026 → 20261213. Его видно, его можно
##     назвать другу и набрать руками в «Номер мира»: так открывается мир любого дня.
##   * День — по часам устройства: мир меняется в полночь, как и ждёт ребёнок.
##   * Мир дня пишется в свой названный слот («Мир дня 13.12.2026») и основной мир не затирает.
##     Вернулся в тот же день — продолжаешь; на другой день вчерашний мир лежит в «Загрузить».
##
##   * У мира каждого дня — задание дня (§ 7): одна цель из короткого списка, одна на всех.
##     Список идёт по кругу, поэтому назавтра задание всегда другое. Засчитывает его
##     DailyTask; наград за него нет.
##   * Край дня (§ 9): раз в неделю, в субботу, мир дня начинается не в Мурграде, а в другом
##     краю — по кругу, в порядке перелётов котолёта. У мира края свой сид (Biomes.world_seed
##     от номера дня), а номер мира — та же дата: по ней его узнают меню, журнал и задание.
##
## Это не событие «успей до конца дня» (ADR-016, § 3): серий, наград за вход и отсчёта нет,
## а мир любого прошедшего дня открывается по его номеру.
##
## От автозагрузок класс не зависит: его зовут меню, main.gd и инструменты под --script.

## Месяцы в родительном падеже: «13 декабря».
# i18n: таблица
const MONTHS: Array = [
	"января", "февраля", "марта", "апреля", "мая", "июня",
	"июля", "августа", "сентября", "октября", "ноября", "декабря",
]
## Дней в месяцах невисокосного года.
const MONTH_DAYS: Array = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
## Годы, которые читаются из номера мира как дата: раньше первой версии игры и позже
## четырёх цифр года мира дня не бывает.
const YEAR_MIN: int = 2000
const YEAR_MAX: int = 9999

## Задания дня (ADR-023, § 7): key — что считать (DailyTask), need — сколько, text — цель
## словами, как она встаёт после «Задание дня: ». Порядок — круг по дням от CYCLE_FROM:
## 15 декабря 2026 года — первое в списке, 14-го — последнее. Любая правка списка сдвигает
## задания будущих дней; начатый мир своё задание помнит сам (Game.daily_key). Меняя, сверь
## сценарий daily_task. Задания про Мурград — задание жителя, труба, котёнок, телескоп,
## секретик — стоят в круге не подряд. «Сними котёнка с крыши» (#1048, #1010) — в мире дня с
## этим заданием котёнок на крыше бывает в каждую смену со второй, пока задание не выполнено
## (Game._tick_kitten). В круге — первые CIRCLE заданий; дальше — задания края дня (§ 9):
## «выполни поручение города» — в субботу Города, где у ратуши бывают поручения (CityBoard).
# i18n: таблица
const TASKS: Array = [
	{"key": "night", "need": 1, "text": "переживи ночь"},
	{"key": "ore", "need": 10, "text": "добудь десять кусков руды"},
	{"key": "quest", "need": 1, "text": "выполни задание жителя Мурграда"},
	{"key": "seeds", "need": 3, "text": "посади три семечка"},
	{"key": "roof", "need": 1, "text": "заберись на трубу своего дома"},
	{"key": "shades", "need": 5, "text": "рассей пять теней"},
	{"key": "kitten", "need": 1, "text": "сними котёнка с крыши и отнеси домой"},
	{"key": "deep", "need": 50, "text": "спустись на пятьдесят клеток под землю"},
	{"key": "scope", "need": 1, "text": "загляни в телескоп Звездочёта"},
	{"key": "mur", "need": 1, "text": "найди Большого Мура и погладь его"},
	{"key": "secret", "need": 1, "text": "найди секретик в домике Мурграда"},
	{"key": "errand", "need": 1, "text": "выполни поручение города"},
]
## Сколько заданий идёт по кругу (первые в TASKS).
const CIRCLE: int = 11

## «Сегодня» для сценариев и кадров: {year, month, day}. Пусто — часы устройства.
static var fake_today: Dictionary = {}


## Сегодняшняя дата по часам устройства: {year, month, day}.
static func today() -> Dictionary:
	if not fake_today.is_empty():
		return fake_today.duplicate()
	var now: Dictionary = Time.get_date_dict_from_system()
	return {"year": int(now["year"]), "month": int(now["month"]), "day": int(now["day"])}


## Номер мира дня: дата числом, 13 декабря 2026 → 20261213.
static func number(date: Dictionary) -> int:
	return int(date["year"]) * 10000 + int(date["month"]) * 100 + int(date["day"])


## Дата по номеру мира; {} — число не дата (обычный номер мира).
static func date_of(n: int) -> Dictionary:
	var year: int = n / 10000
	var month: int = (n / 100) % 100
	var day: int = n % 100
	if n <= 0 or year < YEAR_MIN or year > YEAR_MAX or month < 1 or month > 12:
		return {}
	if day < 1 or day > month_days(year, month):
		return {}
	return {"year": year, "month": month, "day": day}


## Сколько дней в месяце month года year.
static func month_days(year: int, month: int) -> int:
	var leap: bool = (year % 4 == 0 and year % 100 != 0) or year % 400 == 0
	return 29 if month == 2 and leap else int(MONTH_DAYS[month - 1])


## Вчерашний день для даты date.
static func day_before(date: Dictionary) -> Dictionary:
	var year: int = int(date["year"])
	var month: int = int(date["month"])
	var day: int = int(date["day"]) - 1
	if day < 1:
		month -= 1
		if month < 1:
			month = 12
			year -= 1
		day = month_days(year, month)
	return {"year": year, "month": month, "day": day}


## Номер дня по порядку (юлианский день): у соседних дат он отличается на единицу — по нему
## задания дня идут по кругу и через конец месяца, и через Новый год.
static func day_index(date: Dictionary) -> int:
	var a: int = (14 - int(date["month"])) / 12
	var y: int = int(date["year"]) + 4800 - a
	var m: int = int(date["month"]) + 12 * a - 3
	return int(date["day"]) + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045


## С какого дня идёт круг заданий: в этот день — первое в списке. Круг считается от него, а не
## от начала юлианских дней: новое задание в списке не сдвигает первое с этой даты.
const CYCLE_FROM: Dictionary = {"year": 2026, "month": 12, "day": 15}


## Задание мира дня с номером n: {key, need, text} или {} — номер не дата. В краю дня (§ 9):
## в субботу Города — его поручение (KRAI_TASK); в другом краю — из выполнимых в любом краю
## (KRAI_KEYS): своё по кругу, а если оно про Мурград — ближайшее такое дальше по кругу, но не
## завтрашнее: и назавтра задание другое.
static func task_of(n: int) -> Dictionary:
	var date: Dictionary = date_of(n)
	if date.is_empty():
		return {}
	var i: int = posmod(day_index(date) - day_index(CYCLE_FROM), CIRCLE)
	var krai: String = krai_of(n)
	if krai == "" or (not KRAI_TASK.has(krai) and KRAI_KEYS.has(String(TASKS[i]["key"]))):
		return TASKS[i]
	if KRAI_TASK.has(krai):
		return task_by_key(String(KRAI_TASK[krai]))
	for step in range(2, CIRCLE - 1):
		var t: Dictionary = TASKS[posmod(i + step, CIRCLE)]
		if KRAI_KEYS.has(String(t["key"])):
			return t
	return TASKS[0]


# ------------------------------------------------------------------ КРАЙ ДНЯ (§ 9, #1048)

## В какой день недели мир дня начинается в другом краю: 6 — суббота (0 — воскресенье).
## Выходной: в новом краю есть время осмотреться.
const KRAI_WEEKDAY: int = 6
## Первая суббота края: с неё идёт круг. Миры прошлых суббот остаются, какими были, — номер
## мира открывает тот же мир, что был в тот день.
const KRAI_FROM: Dictionary = {"year": 2026, "month": 12, "day": 19}
## Края по кругу — в порядке перелётов котолёта (Biomes.ORDER без Мурграда).
const KRAI_ORDER: Array[String] = [Biomes.SNOW, Biomes.MUSHROOM, Biomes.CITY, Biomes.MOUNTAINS, Biomes.HELL,
		Biomes.FOREST, Biomes.BONES]
## Задания, которые выполнимы в любом краю: без Мурграда, Большого Мура, телескопа и котёнка.
const KRAI_KEYS: Array = ["night", "ore", "shades", "deep"]
## Своё задание края: в Городе у ратуши каждую смену поручение (ADR-028) — его и выполнить.
const KRAI_TASK: Dictionary = {Biomes.CITY: "errand"}


## День недели даты: 0 — воскресенье, 6 — суббота.
static func weekday(date: Dictionary) -> int:
	return posmod(day_index(date) + 1, 7)


## Край, в котором начинается мир с номером n, или "" — Мурград: номер не дата, не суббота или
## суббота раньше KRAI_FROM.
static func krai_of(n: int) -> String:
	var date: Dictionary = date_of(n)
	if date.is_empty() or weekday(date) != KRAI_WEEKDAY:
		return ""
	var days: int = day_index(date) - day_index(KRAI_FROM)
	if days < 0:
		return ""
	return KRAI_ORDER[(days / 7) % KRAI_ORDER.size()]


## Сессия меню (Net.session) для нового мира: номер мира — суббота края — мир начинается в
## краю. seed — сид мира края, krai — край, home — номер мира (дата). Мир из файла, глава,
## мастерская и случайный номер — как есть.
static func krai_session(session: Dictionary) -> Dictionary:
	if session.has("load") or session.has("mission") or int(session.get("creative", 0)) > 0:
		return session
	var n: int = int(session.get("seed", -1))
	var krai: String = krai_of(n)
	if krai == "":
		return session
	var out: Dictionary = session.duplicate()
	out["seed"] = Biomes.world_seed(n, krai)
	out["krai"] = krai
	out["home"] = n
	return out


## Строка в начале мира края: где он начинается.
static func krai_line(krai: String) -> String:
	return Tr.f("Суббота — край дня: мир начинается не в Мурграде, а в краю «{krai}».",
			{"krai": Tr.s(Biomes.name_of(krai))})


## Строка под кнопкой «Мир дня» в субботу края: где сегодня мир и его номер.
static func krai_note(n: int) -> String:
	return Tr.f("Суббота — край дня: у всех котиков мир в краю «{krai}», номер {n}. Завтра будет другой, а этот останется в «Загрузить».",
			{"krai": Tr.s(Biomes.name_of(krai_of(n))), "n": n})


## Задание по ключу или {} — такого нет (файл из будущей версии).
static func task_by_key(key: String) -> Dictionary:
	for t in TASKS:
		if String(t["key"]) == key:
			return t
	return {}


## Цель задания словами на языке игрока — как она встаёт после «Задание дня: ».
static func task_text(task: Dictionary) -> String:
	return Tr.s(String(task.get("text", "")))


## Дата словами на языке игрока: «13 декабря», по-английски — «13 December».
static func label(date: Dictionary) -> String:
	return "%d %s" % [int(date["day"]), Tr.s(String(MONTHS[clampi(int(date["month"]), 1, 12) - 1]))]


## Название сохранения мира дня; его слот — Save.title_slot(title), как у «Сохранить как…».
## Название не переводят: на другом языке мир дня потерял бы свой файл (как у мастерской,
## Creative.title). Дата — цифрами: её читают на любом языке.
static func title(date: Dictionary) -> String:
	return "Мир дня %02d.%02d.%04d" % [int(date["day"]), int(date["month"]), int(date["year"])]   # i18n: нет


## Номер мира дня, который начинает сессия меню (Net.session), или 0: не мир дня либо мир
## дня продолжают из файла — тогда слот и название придут из него.
static func new_in(session: Dictionary) -> int:
	if String(session.get("mode", "")) != "single" or session.has("load"):
		return 0
	var n: int = int(session.get("daily", 0))
	return n if not date_of(n).is_empty() else 0


## Первая строка нового мира дня. С любой датой она короче HUD.NOTE_LONG — читается целиком
## одной строкой ленты.
static func greeting(n: int) -> String:
	return Tr.f("Мир дня {date}. У всех котиков сегодня такой же!", {"date": label(date_of(n))})
