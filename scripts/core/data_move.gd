class_name DataMove
extends RefCounted
## Переезд папки данных игры на компьютере:
##   …/app_userdata/ГЛИТЧ-КОРЕ → …/app_userdata/Мур-Глитч.
##
## Проект переименован, и движок кладёт user:// в папку с новым именем. Сохранения, профиль
## и всё остальное лежат в прежней. При первом запуске новой версии игра переносит их сама —
## раньше, чем кто-либо откроет user:// (Boot — первая автозагрузка, работает в _init).
##
## Как переносим. Только переименованием (DirAccess.rename): файл не копируется и не
## стирается — он тот же, просто в другой папке, и время изменения у него прежнее. После
## переезда игра видит ровно то, что видела до обновления, поэтому при совпадении имён
## главнее прежняя папка: файл новой откладывается рядом как <имя>.<время>.bak (так же
## откладывает сохранения Save.set_aside — игра такие файлы не читает). В новой папке до
## переезда настоящим данным взяться неоткуда: туда пишут только тестовые прогоны и их
## процессы-дети. Что движок пишет сам (журналы, кэш шейдеров), с собой не берём. Всё
## перенесли — в новой папке появляется отметка MARK, и в прежнюю больше не смотрим.
## Прежнюю папку убираем; не далась (занят старый журнал) — оставляем с запиской NOTE.
## Журнал, записки и причины остановки читает взрослый, а переезд идёт раньше загрузки
## перевода — строки файла не переводятся (tools/i18n/extract.py, SKIP_FILES).
##
## Переносит один процесс: замок — папка LOCK, mkdir на всех системах либо создаёт её, либо
## отказывает. Без замка две копии игры, запущенные разом, губили бы файлы в Windows: там
## rename движка сначала стирает файл на месте назначения, а уже потом переносит — второй
## процесс стёр бы только что перенесённое первым.
##
## Когда остаёмся в прежней папке. user:// перенаправляется на неё настройками проекта —
## движок читает их при каждом обращении к user://, проверка в tools/data_move_smoke.py:
##   * выделенный сервер (--server). На его папку смотрят службы, файл остановки,
##     автообновление и резервные копии, поэтому сам он никуда не едет и кладёт в папку
##     метку GUARD. Админ переезжает руками, когда готов (docs/server.md);
##   * в папке метка сервера или файл остановки: игра на той же учётной записи не уводит
##     данные из-под сервера;
##   * новая и прежняя папки на разных дисках (том Docker смонтирован прямо в прежнюю):
##     переименованием не перенести, а копия легла бы мимо тома.
##
## Решение принимает первый процесс и передаёт детям переменной окружения ENV: вселенная
## поднимает процессы биомов, тест — клиентов, и все они должны смотреть в одну папку.
## Тестовые прогоны (TestEnv) папку игрока не трогают. На телефоне папка приложения от
## имени проекта не зависит — там переезжать нечему.

## Прежние имена папки данных (имена проекта, под которыми игра выходила).
const OLD_NAMES: PackedStringArray = ["ГЛИТЧ-КОРЕ"]
## В новой папке: переезд сделан, в прежнюю больше не смотрим.
const MARK: String = "moved_here.cfg"
## В прежней папке, если она осталась после переезда: куда всё делось.
const NOTE: String = "moved_away.txt"
## В прежней папке: её держит выделенный сервер, никто отсюда не переезжает.
const GUARD: String = "server_here.txt"
## Файл остановки сервера (ServerKeeper.STOP_FILE): признак, что папкой пользуется сервер.
const STOP_FILE: String = "server_stop"
## Замок переезда — папка в новой папке данных.
const LOCK: String = ".moving"
## Что движок заводит в папке данных сам: с собой не берём, из прежней стираем.
const ENGINE_DIRS: PackedStringArray = ["logs", "shader_cache", "vulkan"]
## Папка данных, которую выбрал первый процесс, — его детям.
const ENV: String = "MURGLITCH_USER_DIR"
## Замок старше этого остался от процесса, которого уже нет, с.
const LOCK_STALE_SEC: int = 20
## Сколько ждём чужой замок, с: переезд — дело миллисекунд, а брошенный замок через
## LOCK_STALE_SEC занимаем сами.
const LOCK_WAIT_SEC: float = 30.0
## Файл может быть занят на миг (антивирус, проводник): столько попыток с паузой.
const RENAME_TRIES: int = 5
const RENAME_PAUSE_MS: int = 100

const SETTING_CUSTOM: String = "application/config/use_custom_user_dir"
const SETTING_DIR: String = "application/config/custom_user_dir_name"


## Первым делом при запуске (Boot._init): решить, где лежат данные, и перевезти их.
static func boot() -> void:
	if not on_computer():
		return
	var new_dir: String = OS.get_user_data_dir()
	# Решение родителя годится, только если оно про те же папки: у процесса с другой
	# папкой данных системы (песочница) решение своё.
	var given: String = OS.get_environment(ENV)
	if given == new_dir:
		return
	if old_dirs(new_dir).has(given) and DirAccess.dir_exists_absolute(given):
		_point_to(given)
		return
	OS.set_environment(ENV, _settle(new_dir))


## Папка, с которой работает этот процесс: новая или прежняя.
static func _settle(new_dir: String) -> String:
	if TestEnv.active() or FileAccess.file_exists(new_dir.path_join(MARK)):
		return new_dir
	for old_dir in old_dirs(new_dir):
		if not DirAccess.dir_exists_absolute(old_dir):
			continue
		var server: bool = dedicated_server(OS.get_cmdline_user_args())
		var why: String = stay_reason(old_dir, server)
		# Остаёмся из-за сервера или дисков — подсказка, как переехать руками.
		var by_hand: bool = true
		if why == "":
			var res: Dictionary = move(old_dir, new_dir)
			if bool(res["busy"]):
				_die("папку данных переносит другая копия игры и не закончила за %d с. Закройте все копии и запустите игру ещё раз." % int(LOCK_WAIT_SEC))
			if bool(res["other_disk"]):
				why = "прежняя и новая папки на разных дисках"
			else:
				if not bool(res["by_other"]):
					print(report(res, old_dir, new_dir))
				if bool(res["done"]):
					return new_dir
				if not bool(res["rolled_back"]):
					_die("данные остались наполовину в %s, наполовину в %s. Закройте всё, что держит файлы игры, и запустите её ещё раз." % [old_dir, new_dir])
				why = "переезд не вышел, следующий запуск попробует снова"
				by_hand = false
		if server:
			_write_text(old_dir.path_join(GUARD), guard_text(new_dir))
		_point_to(old_dir)
		print("ДАННЫЕ: остаёмся в прежней папке %s — %s.%s" % [old_dir, why,
				" Как переехать: docs/server.md, «Переезд папки данных»." if by_hand else ""])
		return old_dir
	return new_dir


## Папка данных есть только на компьютере: телефон и браузер кладут их по-своему.
static func on_computer() -> bool:
	return ["Windows", "macOS", "Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD"].has(OS.get_name())


## Прежние папки данных — соседи новой.
static func old_dirs(new_dir: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for old_name in OLD_NAMES:
		var dir: String = new_dir.get_base_dir().path_join(old_name)
		if dir != new_dir:
			out.append(dir)
	return out


## Выделенный сервер: --server или --server=порт (Net.parse_args).
static func dedicated_server(args: PackedStringArray) -> bool:
	for a in args:
		if a == "--server" or a.begins_with("--server="):
			return true
	return false


## Почему из прежней папки нельзя уезжать ("" — можно).
static func stay_reason(old_dir: String, server: bool) -> String:
	if server:
		return "выделенный сервер сам папку не переносит"
	if FileAccess.file_exists(old_dir.path_join(GUARD)):
		return "в ней работает сервер (%s)" % GUARD
	if FileAccess.file_exists(old_dir.path_join(STOP_FILE)):
		return "в ней файл остановки сервера (%s)" % STOP_FILE
	return ""


## Перевезти всё из old_dir в new_dir — целиком или никак: не далась хоть одна запись,
## перенесённое возвращается обратно. Наполовину переехавшие данные опасны: игра завела бы
## в новой папке пустой профиль, и при следующей попытке он оказался бы главнее настоящего.
## Итог:
##   moved — сколько записей верхнего уровня и их частей перенесено;
##   aside — что в новой папке отложено (.bak), потому что из прежней приехало то же имя;
##   failed — что перенести не удалось;
##   done — в новой папке стоит отметка MARK;
##   rolled_back — переезд не вышел, и всё перенесённое вернулось в прежнюю папку;
##   old_removed — прежней папки больше нет;
##   other_disk — папки на разных дисках, ничего не трогали;
##   by_other — пока ждали замок, всё перевёз другой процесс;
##   busy — переносит другой процесс и не закончил за lock_wait секунд (замок старше
##     lock_stale секунд считается брошенным).
static func move(old_dir: String, new_dir: String, lock_wait: float = LOCK_WAIT_SEC,
		lock_stale: int = LOCK_STALE_SEC) -> Dictionary:
	# Списки — обычные массивы: упакованный массив из словаря достаётся копией, и запись
	# в него терялась бы.
	var res: Dictionary = {"moved": 0, "aside": [], "failed": [], "done": false,
			"rolled_back": false, "old_removed": false, "other_disk": false, "by_other": false,
			"busy": false}
	var mark: String = new_dir.path_join(MARK)
	var lock: String = new_dir.path_join(LOCK)
	match _take_lock(lock, mark, lock_wait, lock_stale):
		ERR_BUSY:
			res["busy"] = true
			return res
		ERR_ALREADY_EXISTS:      # отметка стоит: всё перевёз другой процесс (или прошлый запуск)
			res["done"] = true
			res["by_other"] = true
			res["old_removed"] = not DirAccess.dir_exists_absolute(old_dir)
			return res
		OK:
			pass
		_:                       # замок не создать: в новую папку нельзя писать
			res["other_disk"] = true
			return res
	if not same_disk(old_dir, new_dir):
		res["other_disk"] = true
	else:
		# Что сделано, по порядку: [откуда, куда] — перенос, ["", папка] — заведённая папка.
		var steps: Array = []
		_move_tree(old_dir, new_dir, "", res, steps)
		if (res["failed"] as Array).is_empty() and _write_mark(mark, old_dir, res):
			res["done"] = true
			res["old_removed"] = _tidy(old_dir)
			if not bool(res["old_removed"]):
				_write_text(old_dir.path_join(NOTE), note_text(new_dir))
		else:
			res["rolled_back"] = _undo(steps)
	DirAccess.remove_absolute(lock)
	return res


## Строка в журнал об итоге переезда.
static func report(res: Dictionary, old_dir: String, new_dir: String) -> String:
	var aside: PackedStringArray = PackedStringArray(res["aside"] as Array)
	var failed: PackedStringArray = PackedStringArray(res["failed"] as Array)
	if not bool(res["done"]):
		return "ДАННЫЕ: переезд папки не вышел — не далось: %s. %s" % [
				", ".join(failed) if not failed.is_empty() else "отметка " + MARK,
				"Всё возвращено в %s." % old_dir if bool(res["rolled_back"]) else "Вернуть перенесённое не удалось."]
	var tail: String = ""
	if not aside.is_empty():
		tail = "; что лежало в новой папке под теми же именами, отложено как .bak: %s" % ", ".join(aside)
	return "ДАННЫЕ: папка игры переехала: %s → %s (перенесено записей: %d%s)" % [
			old_dir, new_dir, int(res["moved"]), tail]


## Одна ли файловая система у папок: пустую папку переименованием между дисками не
## перенести (файл движок в Linux перенёс бы копией — папку нет).
static func same_disk(old_dir: String, new_dir: String) -> bool:
	var probe: String = ".probe~%d" % OS.get_process_id()
	var from: String = old_dir.path_join(probe)
	var to: String = new_dir.path_join(probe)
	if DirAccess.make_dir_absolute(from) != OK:
		return false             # в прежнюю папку нельзя писать — не трогаем её
	var same: bool = DirAccess.rename_absolute(from, to) == OK
	DirAccess.remove_absolute(to if same else from)
	return same


# ------------------------------------------------------------------ ЗАМОК

## Занять замок. OK — наш; ERR_ALREADY_EXISTS — отметка уже стоит, переезжать нечему;
## ERR_BUSY — чужой свежий замок не отпустили за wait секунд; прочее — папку не создать.
static func _take_lock(lock: String, mark: String, wait: float, stale: int) -> int:
	var deadline: int = Time.get_ticks_msec() + int(wait * 1000.0)
	var phantom: int = 0
	while true:
		if FileAccess.file_exists(mark):
			return ERR_ALREADY_EXISTS
		var err: int = DirAccess.make_dir_absolute(lock)
		if err == OK:
			# Отметку могли поставить между проверкой и замком.
			if FileAccess.file_exists(mark):
				DirAccess.remove_absolute(lock)
				return ERR_ALREADY_EXISTS
			return OK
		if err != ERR_ALREADY_EXISTS:
			return err
		# «Уже есть», а папки нет: её только что сняли — или создать её нельзя вовсе
		# (Windows так отвечает и на отказ в доступе). Секунду подряд — значит, нельзя.
		if not DirAccess.dir_exists_absolute(lock):
			phantom += 1
			if phantom > 20:
				return ERR_CANT_CREATE
		else:
			phantom = 0
			var born: int = int(FileAccess.get_modified_time(lock))
			if born > 0 and int(Time.get_unix_time_from_system()) - born > stale \
					and DirAccess.remove_absolute(lock) == OK:
				continue         # хозяин замка не дожил — занимаем сами
		if Time.get_ticks_msec() >= deadline:
			return ERR_BUSY
		OS.delay_msec(50)
	return ERR_BUSY


# ------------------------------------------------------------------ ПЕРЕНОС

## Перенести содержимое from в to. rel — путь от корня папки данных ("" — сам корень),
## steps — сделанное, чтобы вернуть обратно (_undo).
static func _move_tree(from: String, to: String, rel: String, res: Dictionary, steps: Array) -> void:
	var dir: DirAccess = DirAccess.open(from)
	if dir == null:
		(res["failed"] as Array).append(rel if rel != "" else from)
		return
	dir.include_hidden = true
	dir.include_navigational = false
	var top: bool = rel == ""
	for sub in dir.get_directories():
		if top and (ENGINE_DIRS.has(sub) or sub == LOCK or sub.begins_with(".probe~")):
			continue
		var src: String = from.path_join(sub)
		var dst: String = to.path_join(sub)
		var name: String = rel.path_join(sub)
		if FileAccess.file_exists(dst) and not _set_aside(dst, name, res, steps):
			(res["failed"] as Array).append(name)   # на месте папки — файл, и он не уступает
			continue
		if not DirAccess.dir_exists_absolute(dst):
			if _rename(src, dst):
				res["moved"] = int(res["moved"]) + 1
				steps.append([src, dst])
				continue
			# Целиком папка не далась (внутри занят файл) — переносим по частям. Ссылку на
			# папку по частям не разбираем: за ней чужое место.
			if dir.is_link(src) or DirAccess.make_dir_absolute(dst) != OK:
				(res["failed"] as Array).append(name)
				continue
			steps.append(["", dst])
		_move_tree(src, dst, name, res, steps)
		DirAccess.remove_absolute(src)   # пустая уйдёт, не пустая останется
	for file_name in dir.get_files():
		if top and (file_name == NOTE or file_name == GUARD or file_name == STOP_FILE):
			continue
		var src: String = from.path_join(file_name)
		var dst: String = to.path_join(file_name)
		var name: String = rel.path_join(file_name)
		var taken: bool = FileAccess.file_exists(dst) or DirAccess.dir_exists_absolute(dst)
		if taken and not _set_aside(dst, name, res, steps):
			(res["failed"] as Array).append(name)
		elif _rename(src, dst):
			res["moved"] = int(res["moved"]) + 1
			steps.append([src, dst])
		else:
			(res["failed"] as Array).append(name)


## Отложить запись новой папки, чьё имя нужно приехавшей: <имя>.<время>.bak рядом.
static func _set_aside(path: String, name: String, res: Dictionary, steps: Array) -> bool:
	var stamp: int = int(Time.get_unix_time_from_system())
	var aside: String = "%s.%d.bak" % [path, stamp]
	while FileAccess.file_exists(aside) or DirAccess.dir_exists_absolute(aside):
		stamp += 1
		aside = "%s.%d.bak" % [path, stamp]
	if not _rename(path, aside):
		return false
	steps.append([path, aside])
	(res["aside"] as Array).append(name)
	return true


## Переименовать с повтором: файл бывает занят на миг. Места назначения ещё нет — это
## проверил вызывающий, а замок не даёт занять его другому процессу игры.
static func _rename(src: String, dst: String) -> bool:
	for attempt in RENAME_TRIES:
		if DirAccess.rename_absolute(src, dst) == OK:
			return true
		if attempt + 1 < RENAME_TRIES:
			OS.delay_msec(RENAME_PAUSE_MS)
	return false


## Вернуть перенесённое обратно, с конца: файлы и папки — на прежние места, заведённые
## при переносе папки — убрать. true — всё вернулось.
static func _undo(steps: Array) -> bool:
	var clean: bool = true
	for i in range(steps.size() - 1, -1, -1):
		var src: String = String(steps[i][0])
		var dst: String = String(steps[i][1])
		if src == "":
			DirAccess.remove_absolute(dst)
			continue
		# Папку, из которой всё вынесли, перенос убрал — заводим её снова.
		DirAccess.make_dir_recursive_absolute(src.get_base_dir())
		if not _rename(dst, src):
			clean = false
	return clean


## Прибрать прежнюю папку: стереть то, что завёл движок, и убрать её, если она опустела.
## true — папки больше нет.
static func _tidy(old_dir: String) -> bool:
	for sub in ENGINE_DIRS:
		_wipe(old_dir.path_join(sub), old_dir)
	return DirAccess.remove_absolute(old_dir) == OK


## Стереть папку движка внутри inside со всем содержимым. Ничего вне inside не трогает и
## за ссылками не ходит.
static func _wipe(path: String, inside: String) -> void:
	if not path.begins_with(inside + "/") or not DirAccess.dir_exists_absolute(path):
		return
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.include_navigational = false
	for sub in dir.get_directories():
		if dir.is_link(path.path_join(sub)):
			dir.remove(sub)
		else:
			_wipe(path.path_join(sub), inside)
	for file_name in dir.get_files():
		dir.remove(file_name)
	DirAccess.remove_absolute(path)


# ------------------------------------------------------------------ ЗАПИСКИ

static func _write_mark(mark: String, old_dir: String, res: Dictionary) -> bool:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("moved", "from", old_dir)
	cfg.set_value("moved", "at", Time.get_datetime_string_from_system())
	cfg.set_value("moved", "entries", int(res["moved"]))
	cfg.set_value("moved", "aside", res["aside"])
	return cfg.save(mark) == OK


static func _write_text(path: String, text: String) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


static func note_text(new_dir: String) -> String:
	return "\n".join(PackedStringArray([
		"Данные игры «Мур-Глитч» переехали в соседнюю папку:",
		"  " + new_dir,
		"",
		"Эту папку игра больше не читает, её можно удалить.",
	])) + "\n"


static func guard_text(new_dir: String) -> String:
	return "\n".join(PackedStringArray([
		"Здесь лежат данные выделенного сервера «Мур-Глитч».",
		"",
		"Игра переименована, и новые установки держат данные в соседней папке:",
		"  " + new_dir,
		"Сервер свою папку сам не переносит: на неё смотрят службы, файл остановки,",
		"автообновление и резервные копии. Пока этот файл здесь, игра на этой учётной",
		"записи тоже работает с этой папкой.",
		"",
		"Как переехать — docs/server.md, раздел «Переезд папки данных».",
	])) + "\n"


# ------------------------------------------------------------------ ПРЕЖНЯЯ ПАПКА

## Направить user:// на папку dir. Движок сам складывает путь из папки данных системы и
## application/config/custom_user_dir_name при каждом обращении к user://.
static func _point_to(dir: String) -> void:
	var root: String = OS.get_data_dir().trim_suffix("/") + "/"
	if dir.begins_with(root):
		ProjectSettings.set_setting(SETTING_CUSTOM, true)
		ProjectSettings.set_setting(SETTING_DIR, dir.trim_prefix(root))
	if OS.get_user_data_dir() != dir:
		_die("данные лежат в %s, но направить туда игру не удалось (user:// — %s). Обновление не подходит к этой версии движка." % [
				dir, OS.get_user_data_dir()])


## Работать дальше нельзя: игра завела бы новые пустые данные рядом с настоящими и потом
## не смогла бы их свести. Останавливаемся сразу, пока ни одна автозагрузка не открыла user://.
static func _die(why: String) -> void:
	printerr("ДАННЫЕ: игра остановлена — %s" % why)
	OS.kill(OS.get_process_id())
