class_name DataMoveTest
extends RefCounted
## Проверки переезда папки данных (scripts/core/data_move.gd) на временных папках.
##
## Настоящую папку игрока не трогают: «прежняя» и «новая» лежат в
## user://data_move_test~t<pid>/ и стираются в конце. Идут первой частью секции
## «== Сохранение ==» (tools/save_test.gd) — и в --test, и в отдельном запуске.
## Как переезд ведёт себя в настоящем процессе (первая автозагрузка, сервер, песочница
## вместо папки данных системы) — tools/data_move_smoke.py.

const OLD_NAME: String = "ГЛИТЧ-КОРЕ"
const NEW_NAME: String = "Мур-Глитч"


## ok — проверка вызывающего: ok.call(название, условие, подробности).
static func run(ok: Callable) -> void:
	var root: String = OS.get_user_data_dir().path_join("data_move_test~t%d" % OS.get_process_id())
	_wipe(root, root)
	_plain(ok, root.path_join("plain"))
	_same_names(ok, root.path_join("same"))
	_stuck(ok, root.path_join("stuck"))
	_locks(ok, root.path_join("locks"))
	_rules(ok, root.path_join("rules"))
	_wipe(root, root)
	ok.call("переезд: временные папки проверки убраны", not DirAccess.dir_exists_absolute(root), root)


## Обычный переезд: всё перенесено как было, прежней папки нет, отметка стоит.
static func _plain(ok: Callable, base: String) -> void:
	var old_dir: String = base.path_join(OLD_NAME)
	var new_dir: String = base.path_join(NEW_NAME)
	var save_bytes: PackedByteArray = PackedByteArray([0, 255, 10, 13, 26, 1, 2, 3])
	_put(old_dir.path_join("profile.cfg"), "[cat]\nfish=42\n")
	_put_bytes(old_dir.path_join("save_1.sav"), save_bytes)
	_put(old_dir.path_join("playtest/вечер.md"), "первый вечер")
	_put(old_dir.path_join("universe_Мурра/snow/save_snow.sav"), "снег")
	_put(old_dir.path_join(".hidden"), "скрытый")
	_put(old_dir.path_join("logs/godot.log"), "старый журнал")
	_put(old_dir.path_join("shader_cache/a/b.cache"), "кэш")
	_put(new_dir.path_join("logs/godot.log"), "журнал этого запуска")
	var saved_at: int = int(FileAccess.get_modified_time(old_dir.path_join("save_1.sav")))

	var res: Dictionary = DataMove.move(old_dir, new_dir)
	ok.call("переезд: закончен, отметка стоит", bool(res["done"]) and FileAccess.file_exists(new_dir.path_join(DataMove.MARK)),
			str(res))
	ok.call("переезд: перенесено пять записей, ничего не отложено и не сорвалось",
			int(res["moved"]) == 5 and (res["aside"] as Array).is_empty()
			and (res["failed"] as Array).is_empty(), str(res))
	ok.call("переезд: профиль и сохранение — те же байты",
			FileAccess.get_file_as_string(new_dir.path_join("profile.cfg")) == "[cat]\nfish=42\n"
			and FileAccess.get_file_as_bytes(new_dir.path_join("save_1.sav")) == save_bytes)
	ok.call("переезд: время сохранения прежнее (переименование, не копия)",
			int(FileAccess.get_modified_time(new_dir.path_join("save_1.sav"))) == saved_at)
	ok.call("переезд: вложенные папки и скрытый файл на месте",
			FileAccess.get_file_as_string(new_dir.path_join("playtest/вечер.md")) == "первый вечер"
			and FileAccess.get_file_as_string(new_dir.path_join("universe_Мурра/snow/save_snow.sav")) == "снег"
			and FileAccess.get_file_as_string(new_dir.path_join(".hidden")) == "скрытый")
	ok.call("переезд: журнал нового запуска цел, старый журнал и кэш с собой не взяты",
			FileAccess.get_file_as_string(new_dir.path_join("logs/godot.log")) == "журнал этого запуска"
			and not DirAccess.dir_exists_absolute(new_dir.path_join("shader_cache")))
	ok.call("переезд: прежней папки больше нет", bool(res["old_removed"]) and not DirAccess.dir_exists_absolute(old_dir))
	ok.call("переезд: замок снят", not DirAccess.dir_exists_absolute(new_dir.path_join(DataMove.LOCK)))
	var mark: ConfigFile = ConfigFile.new()
	mark.load(new_dir.path_join(DataMove.MARK))
	ok.call("переезд: в отметке — откуда приехали", String(mark.get_value("moved", "from", "")) == old_dir)
	ok.call("переезд: строка в журнал называет обе папки",
			DataMove.report(res, old_dir, new_dir).contains(old_dir) and DataMove.report(res, old_dir, new_dir).contains(new_dir),
			DataMove.report(res, old_dir, new_dir))

	# Отметка стоит: прежняя папка, даже если появится снова, больше не разбирается.
	_put(old_dir.path_join("save_1.sav"), "старая копия из архива")
	var again: Dictionary = DataMove.move(old_dir, new_dir)
	ok.call("переезд: второй раз ничего не переносит (отметка)",
			bool(again["done"]) and int(again["moved"]) == 0
			and FileAccess.get_file_as_bytes(new_dir.path_join("save_1.sav")) == save_bytes
			and FileAccess.file_exists(old_dir.path_join("save_1.sav")), str(again))


## В новой папке уже лежит запись с таким же именем (её оставил тестовый прогон или его
## процесс-ребёнок): главнее прежняя папка, файл новой откладывается рядом как .bak.
static func _same_names(ok: Callable, base: String) -> void:
	var old_dir: String = base.path_join(OLD_NAME)
	var new_dir: String = base.path_join(NEW_NAME)
	_put(old_dir.path_join("profile.cfg"), "профиль с рыбками")
	_put(old_dir.path_join("save_1.sav"), "сохранение")
	_put(old_dir.path_join("playtest/a.md"), "настоящий вечер")
	_put(old_dir.path_join("playtest/b.md"), "второй вечер")
	_put(old_dir.path_join("worlds/мой.json"), "мир")
	_put(new_dir.path_join("profile.cfg"), "пустой профиль")
	_put(new_dir.path_join("playtest/a.md"), "чужой вечер")
	_put(new_dir.path_join("playtest/c.md"), "третий вечер")
	_put(new_dir.path_join("worlds"), "файл на месте папки")

	var res: Dictionary = DataMove.move(old_dir, new_dir)
	var aside: Array = res["aside"]
	ok.call("те же имена: переезд закончен, названо всё отложенное",
			bool(res["done"]) and (res["failed"] as Array).is_empty() and aside.size() == 3
			and aside.has("profile.cfg") and aside.has("playtest/a.md") and aside.has("worlds"), str(res))
	ok.call("те же имена: игра видит то, что было до обновления",
			FileAccess.get_file_as_string(new_dir.path_join("profile.cfg")) == "профиль с рыбками"
			and FileAccess.get_file_as_string(new_dir.path_join("playtest/a.md")) == "настоящий вечер"
			and FileAccess.get_file_as_string(new_dir.path_join("playtest/b.md")) == "второй вечер"
			and FileAccess.get_file_as_string(new_dir.path_join("worlds/мой.json")) == "мир"
			and FileAccess.get_file_as_string(new_dir.path_join("save_1.sav")) == "сохранение")
	ok.call("те же имена: отложенное цело рядом как .bak, соседний файл не тронут",
			_bak_text(new_dir, "profile.cfg") == "пустой профиль"
			and _bak_text(new_dir.path_join("playtest"), "a.md") == "чужой вечер"
			and _bak_text(new_dir, "worlds") == "файл на месте папки"
			and FileAccess.get_file_as_string(new_dir.path_join("playtest/c.md")) == "третий вечер")
	ok.call("те же имена: прежней папки больше нет", bool(res["old_removed"]) and not DirAccess.dir_exists_absolute(old_dir))
	ok.call("те же имена: в журнал — что отложено",
			DataMove.report(res, old_dir, new_dir).contains("profile.cfg") and DataMove.report(res, old_dir, new_dir).contains(".bak"),
			DataMove.report(res, old_dir, new_dir))
	ok.call("записка в прежней папке называет новую", DataMove.note_text(new_dir).contains(new_dir))


## Текст отложенного файла <имя>.<время>.bak в папке dir ("" — такого нет).
static func _bak_text(dir: String, file_name: String) -> String:
	for found in DirAccess.get_files_at(dir):
		if found.begins_with(file_name + ".") and found.ends_with(".bak"):
			return FileAccess.get_file_as_string(dir.path_join(found))
	return ""


## Запись не далась (файл занят, в папку нельзя писать): переезд отменяется целиком —
## отметки нет, перенесённое возвращено. Следующий запуск переносит заново.
static func _stuck(ok: Callable, base: String) -> void:
	var old_dir: String = base.path_join(OLD_NAME)
	var new_dir: String = base.path_join(NEW_NAME)
	var files: Dictionary = {
		"profile.cfg": "профиль",
		"playtest/a.md": "вечер",
		"universe_Мурра/snow.sav": "снег",
		"universe_Мурра/meadow.sav": "луг",
	}
	for name in files:
		_put(old_dir.path_join(name), files[name])
	DirAccess.make_dir_recursive_absolute(new_dir.path_join("playtest"))
	_put(new_dir.path_join("profile.cfg"), "пустой профиль")   # отложится и должен вернуться
	var stuck: String = "universe_Мурра/snow.sav"
	var held: FileAccess = null
	if OS.get_name() == "Windows":
		# Открытый файл Windows не переносит — и папку с ним целиком тоже: её разбирают по частям.
		held = FileAccess.open(old_dir.path_join(stuck), FileAccess.READ)
	else:
		stuck = "playtest/a.md"
		FileAccess.set_unix_permissions(new_dir.path_join("playtest"), 365)   # r-xr-xr-x: в папку нельзя писать
		var probe: FileAccess = FileAccess.open(new_dir.path_join("playtest/проба"), FileAccess.WRITE)
		if probe != null:   # суперпользователю права не помеха — помеху не построить
			probe.close()
			FileAccess.set_unix_permissions(new_dir.path_join("playtest"), 493)
			print("  --   переезд: проверка «запись не далась» пропущена (права не действуют)")
			return

	var res: Dictionary = DataMove.move(old_dir, new_dir)
	ok.call("помеха: недоставленное названо, отметки нет",
			(res["failed"] as Array) == [stuck] and not bool(res["done"])
			and not FileAccess.file_exists(new_dir.path_join(DataMove.MARK)), str(res))
	var back: bool = bool(res["rolled_back"])
	for name in files:
		back = back and FileAccess.get_file_as_string(old_dir.path_join(name)) == files[name]
	ok.call("помеха: перенесённое вернулось — в прежней папке всё как было", back, str(res))
	ok.call("помеха: новая папка — как до попытки: свой профиль на месте, лишнего нет",
			FileAccess.get_file_as_string(new_dir.path_join("profile.cfg")) == "пустой профиль"
			and _bak_text(new_dir, "profile.cfg") == ""
			and not FileAccess.file_exists(new_dir.path_join("playtest/a.md"))
			and not DirAccess.dir_exists_absolute(new_dir.path_join("universe_Мурра")), str(res))
	ok.call("помеха: замок снят, в журнал — что не далось",
			not DirAccess.dir_exists_absolute(new_dir.path_join(DataMove.LOCK))
			and DataMove.report(res, old_dir, new_dir).contains("не вышел")
			and DataMove.report(res, old_dir, new_dir).contains(stuck), DataMove.report(res, old_dir, new_dir))

	if held != null:
		held.close()
		held = null
	else:
		FileAccess.set_unix_permissions(new_dir.path_join("playtest"), 493)   # rwxr-xr-x
	var again: Dictionary = DataMove.move(old_dir, new_dir)
	var arrived: bool = bool(again["done"]) and bool(again["old_removed"])
	for name in files:
		arrived = arrived and FileAccess.get_file_as_string(new_dir.path_join(name)) == files[name]
	ok.call("помеха: следующий запуск доводит переезд до конца", arrived, str(again))


## Переносит один процесс: чужой свежий замок ждём, брошенный занимаем.
static func _locks(ok: Callable, base: String) -> void:
	var old_dir: String = base.path_join(OLD_NAME)
	var new_dir: String = base.path_join(NEW_NAME)
	var lock: String = new_dir.path_join(DataMove.LOCK)
	_put(old_dir.path_join("save_1.sav"), "сохранение")
	DirAccess.make_dir_recursive_absolute(lock)
	ok.call("замок: время создания папки читается", int(FileAccess.get_modified_time(lock)) > 0,
			str(FileAccess.get_modified_time(lock)))

	var busy: Dictionary = DataMove.move(old_dir, new_dir, 0.3)
	ok.call("замок: чужой свежий замок — не переносим и не ломаем",
			bool(busy["busy"]) and not bool(busy["done"]) and int(busy["moved"]) == 0
			and FileAccess.file_exists(old_dir.path_join("save_1.sav"))
			and DirAccess.dir_exists_absolute(lock), str(busy))

	# Порог «брошенного» −1 с: любой существующий замок старше него.
	var taken: Dictionary = DataMove.move(old_dir, new_dir, 0.3, -1)
	ok.call("замок: брошенный замок занят, переезд закончен",
			bool(taken["done"]) and int(taken["moved"]) == 1 and bool(taken["old_removed"])
			and FileAccess.get_file_as_string(new_dir.path_join("save_1.sav")) == "сохранение"
			and not DirAccess.dir_exists_absolute(lock), str(taken))


## Правила: кто остаётся в прежней папке, что считается сервером, где искать прежнюю папку.
static func _rules(ok: Callable, base: String) -> void:
	var old_dir: String = base.path_join(OLD_NAME)
	DirAccess.make_dir_recursive_absolute(old_dir)
	ok.call("правила: игрок из обычной папки уезжает", DataMove.stay_reason(old_dir, false) == "")
	ok.call("правила: выделенный сервер остаётся", DataMove.stay_reason(old_dir, true) != "")
	_put(old_dir.path_join(DataMove.STOP_FILE), "stop")
	ok.call("правила: рядом с файлом остановки сервера игра остаётся",
			DataMove.stay_reason(old_dir, false).contains(DataMove.STOP_FILE))
	_put(old_dir.path_join(DataMove.GUARD), DataMove.guard_text(base.path_join(NEW_NAME)))
	ok.call("правила: рядом с меткой сервера игра остаётся",
			DataMove.stay_reason(old_dir, false).contains(DataMove.GUARD))
	ok.call("правила: --server и --server=порт — сервер; --server-awake и --mp-host — нет",
			DataMove.dedicated_server(PackedStringArray(["--seed=1", "--server"]))
			and DataMove.dedicated_server(PackedStringArray(["--server=24642"]))
			and not DataMove.dedicated_server(PackedStringArray(["--server-awake"]))
			and not DataMove.dedicated_server(PackedStringArray(["--mp-host=24642"])))
	var olds: PackedStringArray = DataMove.old_dirs("/home/cat/.local/share/godot/app_userdata/" + NEW_NAME)
	ok.call("правила: прежняя папка — сосед новой",
			olds == PackedStringArray(["/home/cat/.local/share/godot/app_userdata/" + OLD_NAME]), str(olds))
	ok.call("правила: папка с прежним именем сама себе не прежняя",
			DataMove.old_dirs("/x/app_userdata/" + OLD_NAME).is_empty())
	ok.call("правила: соседние папки — на одном диске", DataMove.same_disk(old_dir, base))

	# Уборка стирает только внутри указанной папки.
	var keep: String = base.path_join("чужое/logs")
	_put(keep.path_join("важный.txt"), "не трогать")
	DataMove._wipe(keep, old_dir)
	ok.call("правила: уборка не выходит за прежнюю папку", FileAccess.file_exists(keep.path_join("важный.txt")))


static func _put(path: String, text: String) -> void:
	_put_bytes(path, text.to_utf8_buffer())


static func _put_bytes(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


## Стереть временную папку проверки. Ничего вне root не трогает.
static func _wipe(path: String, root: String) -> void:
	if not (path == root or path.begins_with(root + "/")) or not root.contains("data_move_test~t"):
		return
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.include_navigational = false
	for sub in dir.get_directories():
		_wipe(path.path_join(sub), root)
	for file_name in dir.get_files():
		dir.remove(file_name)
	DirAccess.remove_absolute(path)
