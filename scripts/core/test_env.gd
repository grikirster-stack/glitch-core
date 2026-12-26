class_name TestEnv
extends RefCounted
## Тестовый прогон этого процесса (#132): --test, --scenario=, --mp-scenario= (хост и
## клиенты-процессы харнесса) или инструмент под --script (tools/*.gd).
##
## Зачем: на одной машине тесты гоняются параллельно (несколько worktree, сиды CI
## разом), а user:// у проекта один. В тестовом прогоне файлы сохранений получают
## суффикс процесса (Save.path_for: save_<слот>~t<pid>.sav), профиль по умолчанию —
## свой файл (Profile.default_path: profile~t<pid>.cfg) — прогоны не стирают файлы
## друг друга и не трогают (и не читают) сохранения и профиль игрока.
## Игра без этих флагов (меню, --seed=, --mp-host, --mp-join=) работает как раньше.
##
## Запуск из исходников без окна и без сети — тоже прогон, даже если флаг забыли: игрока у
## такого процесса нет. Забытый --test стоил дорого: фоновый запуск «--seed=31337» начал новую
## игру в папке игрока, и мир ребёнка уехал в «Прежний мир». Сервер, хост и гость из
## исходников и любая выпущенная игра работают со своими файлами. Нужны файлы игрока и без
## окна — флаг REAL_FILES (так запускает игру tools/data_move_smoke.py).
##
## От автозагрузок не зависит: Profile и Save зовут его и в режиме --script.

## Метка тестового файла: имя файла игрока её не содержит (слоты игры — «1» и
## mp_<буквы/цифры/_>_auto, см. Save.net_auto_slot).
const MARK: String = "~t"
## Флаг «работать с файлами игрока», хотя окна нет.
const REAL_FILES: String = "--real-files"

## −1 — ещё не определяли; 0 / 1 — игра / тест. Тесты могут задать явно.
static var _active: int = -1


static func active() -> bool:
	if _active < 0:
		_active = 1 if _detect() else 0
		if _active == 1:
			sweep()
	return _active == 1


## Тестовый файл, который не меняли дольше этого, остался от прогона, которого уже нет.
## Самый долгий прогон — все сценарии на одном сиде — идёт меньше часа.
const STALE_SEC: int = 6 * 3600


## Убрать тестовые файлы user:// от прогонов, которых уже нет (упавший прогон, профиль,
## созданный меню после конца сетевой сессии). Свои файлы и свежие чужие не трогаем.
##
## Раньше «жив ли сосед» спрашивали у OS.is_process_running(pid). Он знает только процессы,
## которые запустил этот же процесс: про соседний прогон всегда отвечает «не запущен»
## (проверено на Godot 4.7.2, Windows). Поэтому каждый новый прогон стирал профиль и
## сохранения всех идущих рядом, и параллельные прогоны ломали друг друга: в сценарии
## «Мурград» рыбки в кошельке обнулялись посреди проверки. Теперь решает возраст файла.
static func sweep() -> int:
	var dir: DirAccess = DirAccess.open("user://")
	if dir == null:
		return 0
	var now: int = int(Time.get_unix_time_from_system())
	var n: int = 0
	var me: int = OS.get_process_id()
	for f in dir.get_files():
		if is_stale(f, int(FileAccess.get_modified_time("user://" + f)), now, me) and dir.remove(f) == OK:
			n += 1
	return n


## Пора ли убирать файл: он тестовый (метка и pid в имени), не этого процесса и не менялся
## дольше STALE_SEC. modified и now — секунды Unix.
static func is_stale(file_name: String, modified: int, now: int, me: int) -> bool:
	var at: int = file_name.rfind(MARK)
	if at < 0:
		return false
	var tail: String = file_name.substr(at + MARK.length()).get_basename()
	if not tail.is_valid_int() or int(tail) == me:
		return false
	return now - modified > STALE_SEC


static func _detect() -> bool:
	if tool_loop(Engine.get_main_loop()):
		return true
	return is_test_run(OS.get_cmdline_user_args(), DisplayServer.get_name() == "headless",
			OS.has_feature("editor"))


## Главный цикл ml — инструмента (--script res://tools/…). У самой игры он тоже со скриптом: StartTree.
static func tool_loop(ml: MainLoop) -> bool:
	return ml != null and ml.get_script() != null and ml.get_script() != StartTree


## Прогон ли это, по флагам запуска. headless — окна нет, from_source — игру запустил движок
## из папки проекта, а не выпущенная сборка.
static func is_test_run(args: PackedStringArray, headless: bool, from_source: bool) -> bool:
	var net: bool = false
	for a in args:
		if a == "--test" or a.begins_with("--scenario=") or a.begins_with("--mp-scenario="):
			return true
		net = net or a == "--server" or a.begins_with("--server=") or a.begins_with("--mp-") \
				or a.begins_with("--universe")
	return headless and from_source and not net and not args.has(REAL_FILES)


## Суффикс имени файла этого процесса ("" — игра).
static func suffix() -> String:
	return "%s%d" % [MARK, OS.get_process_id()] if active() else ""


## Временный файл теста — свой у процесса: user://x/profile.cfg → user://x/profile~t<pid>.cfg.
static func file(path: String) -> String:
	return "%s%s%d.%s" % [path.get_basename(), MARK, OS.get_process_id(), path.get_extension()]
