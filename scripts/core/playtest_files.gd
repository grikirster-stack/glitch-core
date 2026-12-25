class_name PlaytestFiles
extends Node
## Где лежат записи прогона (#318) и какая из них последняя. Саму запись ведёт PlaytestLog,
## наследник: ему нужна идущая игра, а кнопкам в «Настройках» — только папка (быстрый старт, #1516).

const DIR: String = "user://playtest/"


## Самая свежая запись в папке dir ("" — записей нет): имена файлов — дата и время, по
## алфавиту они идут по времени.
static func latest_path(dir: String = DIR) -> String:
	var best: String = ""
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".md") and f > best:
			best = f
	return "" if best == "" else dir.path_join(best)
