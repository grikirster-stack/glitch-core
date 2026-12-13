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
