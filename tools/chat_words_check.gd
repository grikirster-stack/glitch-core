extends SceneTree
## Прогнать список слов через фильтр чата (scripts/core/chat_filter.gd) и показать, какие
## он заменил бы. Нужен, когда в списки фильтра добавляют корень: на словаре обычных слов
## сразу видно, что новый корень задел лишнего («блят» — «потреблять», «говн» — «Олеговна»).
##
##   godot --headless --path . --script res://tools/chat_words_check.gd -- --words=<файл> [--out=<файл>]
##
## Файл слов — UTF-8, слово или фраза в строке. Итог — строки «слово → что сработало»
## (ChatFilter.explain) в консоль или в файл --out. Код возврата 0 всегда: это справка,
## а не тест. Словарей в репозитории нет; подойдёт любой список словоформ.

func _initialize() -> void:
	var words_path: String = ""
	var out_path: String = ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--words="):
			words_path = a.substr(8)
		elif a.begins_with("--out="):
			out_path = a.substr(6)
	var src: FileAccess = FileAccess.open(words_path, FileAccess.READ) if words_path != "" else null
	if src == null:
		print("Нужен файл слов: --words=<путь к файлу UTF-8>")
		quit(0)
		return
	var out: FileAccess = FileAccess.open(out_path, FileAccess.WRITE) if out_path != "" else null
	var total: int = 0
	var flagged: int = 0
	var t0: int = Time.get_ticks_msec()
	while not src.eof_reached():
		var line: String = src.get_line().strip_edges()
		if line == "":
			continue
		total += 1
		var r: Dictionary = ChatFilter.clean(line, 200)
		if int(r["hits"]) == 0:
			continue
		flagged += 1
		var why: PackedStringArray = ChatFilter.explain(line)
		var row: String = "%s\t%s\t%s" % [line, "личное" if bool(r["personal"]) else "грубое",
				"; ".join(why) if not why.is_empty() else "фраза, ссылка или число"]
		if out != null:
			out.store_line(row)
		else:
			print(row)
	if out != null:
		out.close()
	print("слов %d, заменено бы %d, %d мс" % [total, flagged, Time.get_ticks_msec() - t0])
	quit(0)
