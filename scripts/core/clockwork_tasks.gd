class_name ClockworkTasks
extends RefCounted
## Задачки заводного котика (ADR-008, § 3.9; этап 5, #1046): тринадцать целей для того, кто
## пишет ленты, — от первой программы до гола. Каждая открывает одну возможность котика:
## ходить, носить, блоки, дела, мячик (этап 7, #1130).
##
## Задачка решается сама: лента пройдена до конца (не отказ), и за этот пуск случилось то, о
## чём задачка. Счёт пуска ведёт пульт (ClockworkConsole.run_stats) и отдаёт его в note_run().
## «Перфокарту» решает запись ленты на карту (ClockworkPanel.save_card), «Гол программой» —
## гол мячиком, который пнул котик (ToyGoal зовёт ClockworkConsole.scored).
##
## Решённое лежит в профиле игрока (раздел "cat_tasks"): оно одно на все миры, как птичий
## альбом и свои перфокарты. Страница — в журнале, в карточке пульта на «Находках»
## (JournalPanel.clockwork_task_lines). Наград, кроме отметки, нет.
##
## В сетевом мире программу считает хозяин мира. Его пуски (и пуски лучом) решают его задачки;
## пуск гостя решает задачки гостя: хозяин шлёт ему маску решённых (NetCodec.Ev.TASKS, mask_of),
## а в свой профиль гость пишет сам (note_keys).
##
## Профиль — файл: читаем его один раз на путь профиля и дальше держим в памяти.

const SECTION: String = "cat_tasks"
## Цвет строки «задачка решена» в ленте героя.
const COLOR: Color = Color(1.0, 0.91, 0.63)
## Сколько нужно для задачки (ключ → число): команд, шагов, ступенек, кругов, клеток, блоков.
## Слова в подсказках согласованы с этими числами («4 шага», «5 клеток»): поменял число —
## поправь и подсказку.
const NEED: Dictionary = {"first": 3, "there_back": 4, "stairs": 2, "repeat": 3, "while": 3, "paint": 5, "fence": 3,
		"tunnel": 3}
## Задачки по порядку страницы: ключ, название и что попробовать ({n} — число из NEED).
## Порядок — ещё и номера битов маски, которую хозяин мира шлёт гостю (mask_of): задачки только
## дописывать в конец, иначе — поднять Net.PROTO.
# i18n: таблица
const TASKS: Array = [
	["first", "Первая программа", "Собери ленту из {n} команд — и пусть котик пройдёт её до конца."],
	["there_back", "Туда и обратно", "{n} шага за один пуск — и котик снова там, где стоял. Поможет «кругом»."],
	["stairs", "Лестница", "Подними котика на {n} ступеньки за один пуск: команда «вверх»."],
	["courier", "Курьер", "«Возьми» из сундука, донеси и «положи» в другой сундук или в машину."],
	["beam", "По сигналу", "Пусти котика лучом: поставь перед пультом огонёк и кнопку."],
	["card", "Перфокарта", "Запиши ленту на карту: кнопка «карты» в окне пульта."],
	["repeat", "Три круга", "Блок «повтори»: пусть котик пройдёт его {n} раза за один пуск."],
	["while", "До упора", "Блок «пока»: {n} круга подряд, пока впереди свободно."],
	["if_else", "Развилка", "За один пуск пусть сработают и «если», и «иначе»."],
	["paint", "Маляр", "Покрась {n} клеток пола за один пуск."],
	["fence", "Забор", "Поставь {n} блока за один пуск. Блоки — в сундуке у пульта."],
	["tunnel", "Тоннель", "Выкопай {n} блока за один пуск."],
	["goal", "Гол программой", "Пусть котик забьёт гол: «пни» мячик в ворота."],
]

## В проверках задачки выключены, пока сценарий не включит их себе сам: иначе первая же
## пройденная лента прогона писала бы в общий профиль проверок и строку в ленту героя.
static var in_scenario: bool = false
## Что уже решено: ключ → true. _path — для какого файла профиля это прочитано.
static var _known: Dictionary = {}
static var _path: String = ""


## Идёт ли счёт задачек: в игре — всегда, в проверках — когда сценарий включил.
static func live() -> bool:
	return in_scenario or not TestEnv.active()


## Ключи задачек по порядку страницы.
static func keys() -> Array:
	var out: Array = []
	for t in TASKS:
		out.append(String(t[0]))
	return out


static func _row(key: String) -> Array:
	for t in TASKS:
		if String(t[0]) == key:
			return t
	return []


## Название задачки: «Маляр».
static func title_of(key: String) -> String:
	var row: Array = _row(key)
	return Tr.s(String(row[1])) if not row.is_empty() else ""


## Что попробовать: «Покрась 5 клеток пола за один пуск.»
static func hint_of(key: String) -> String:
	var row: Array = _row(key)
	return Tr.f(String(row[2]), {"n": int(NEED.get(key, 0))}) if not row.is_empty() else ""


static func _load() -> void:
	var path: String = Profile.default_path()
	if path == _path:
		return
	_path = path
	_known = {}
	for key in keys():
		if Profile.read_flag(SECTION, String(key)):
			_known[String(key)] = true


## Решена ли задачка.
static func has(key: String) -> bool:
	_load()
	return _known.has(key)


static func count() -> int:
	_load()
	var n: int = 0
	for key in keys():
		if _known.has(String(key)):
			n += 1
	return n


static func total() -> int:
	return TASKS.size()


static func full() -> bool:
	return count() >= total()


## Какие задачки решает пройденная до конца лента со счётом пуска stats: cmds — выполнено
## команд, moves — шагов и ступенек, back — котик вернулся туда, откуда пошёл, ups — ступенек
## вверх, carried — вещей положено из лап, beam — пуск дал луч, rounds — кругов «повтори»,
## whiles — кругов «пока», if_yes и if_no — сколько раз сработали «если» и «иначе», paints —
## клеток покрашено, places и digs — блоков поставлено и выкопано. Ответ — ключи по порядку.
static func solved_by(stats: Dictionary) -> Array:
	var cmds: int = int(stats.get("cmds", 0))
	var out: Array = []
	if cmds >= int(NEED["first"]):
		out.append("first")
	if int(stats.get("moves", 0)) >= int(NEED["there_back"]) and bool(stats.get("back", false)):
		out.append("there_back")
	if int(stats.get("ups", 0)) >= int(NEED["stairs"]):
		out.append("stairs")
	if int(stats.get("carried", 0)) >= 1:
		out.append("courier")
	if bool(stats.get("beam", false)) and cmds >= 1:
		out.append("beam")
	# Пустой блок кругов не даёт: считаются круги, в которых котик что-то делал.
	if int(stats.get("rounds", 0)) >= int(NEED["repeat"]) and cmds >= int(NEED["repeat"]):
		out.append("repeat")
	if int(stats.get("whiles", 0)) >= int(NEED["while"]) and cmds >= int(NEED["while"]):
		out.append("while")
	if int(stats.get("if_yes", 0)) >= 1 and int(stats.get("if_no", 0)) >= 1:
		out.append("if_else")
	if int(stats.get("paints", 0)) >= int(NEED["paint"]):
		out.append("paint")
	if int(stats.get("places", 0)) >= int(NEED["fence"]):
		out.append("fence")
	if int(stats.get("digs", 0)) >= int(NEED["tunnel"]):
		out.append("tunnel")
	return out


## Записать задачку решённой. Ответ — строки герою: «Задачка котика решена…»; первой задачке —
## ещё и где лежат остальные, последней — что решены все. Пусто — такая уже решена, задачки
## такой нет или счёт выключен (live).
static func note(key: String) -> Array:
	if not live() or _row(key).is_empty() or has(key):
		return []
	Profile.write_flag(SECTION, key)
	_known[key] = true
	var lines: Array = [Tr.f("Задачка котика решена: «{name}». Решено {n} из {all}.",
			{"name": title_of(key), "n": count(), "all": total()})]
	if count() == 1:
		lines.append(Tr.s("Остальные задачки — в журнале: «Находки», карточка пульта."))
	if full():
		lines.append(Tr.s("Все задачки решены: котик слушается тебя с полуслова!"))
	return lines


## Записать решёнными задачки solved (ключи). Ответ — строки герою (пусто — нового нет или
## счёт выключен).
static func note_keys(solved: Array) -> Array:
	var lines: Array = []
	if not live():
		return lines
	for key in solved:
		lines.append_array(note(String(key)))
	return lines


## Лента пройдена до конца со счётом пуска stats: записать решённые задачки. Ответ — строки
## герою (пусто — нового нет).
static func note_run(stats: Dictionary) -> Array:
	return note_keys(solved_by(stats))


## Задачки solved (ключи) одной маской — для сети: бит i — задачка i по порядку TASKS.
static func mask_of(solved: Array) -> int:
	var mask: int = 0
	var all: Array = keys()
	for key in solved:
		var i: int = all.find(String(key))
		if i >= 0:
			mask |= 1 << i
	return mask


## Ключи задачек из маски, по порядку страницы. Биты за последней задачкой — не задачки.
static func keys_of(mask: int) -> Array:
	var out: Array = []
	var all: Array = keys()
	for i in all.size():
		if mask & (1 << i) != 0:
			out.append(all[i])
	return out


## Заголовок страницы: «ЗАДАЧКИ КОТИКА: 3 ИЗ 12».
static func title() -> String:
	return Tr.s("ЗАДАЧКИ КОТИКА: %d ИЗ %d") % [count(), total()]


## Забыть прочитанное: профиль сменили или стёрли (проверки).
static func forget() -> void:
	_path = ""
	_known = {}
