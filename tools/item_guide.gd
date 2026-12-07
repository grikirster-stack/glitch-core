extends SceneTree
## Справочник предметов в docs/blocks.md — из данных игры:
##   godot --headless --path . --script res://tools/item_guide.gd
## Переписывает три таблицы между метками. Предметы (<!-- items:begin --> … end): имя,
## «что это и зачем» (ItemNotes — те же строки, что в подсказке рюкзака), как ставится,
## откуда берётся, куда идёт, стопка. Блоки (<!-- blocks:begin --> … end): копка, проход,
## что даёт, свет, где встречается. Разделы крафта (<!-- crafts:begin --> … end): что в
## разделе и его рецепты (CraftCats). Заодно печатает, чего не хватает: предмет без
## описания или без источника, рецепт без раздела. Автотест «Данные» сверяет документ с
## игрой — после правки предметов, рецептов, заданий или груза котолёта запусти этот
## инструмент ещё раз.
## Код выхода 1 — есть замечания или в документе нет меток.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame   # автозагрузки (DB) готовы
	var lib: GDScript = load("res://tools/item_guide_lib.gd")
	var problems: Array = lib.problems()
	for p in problems:
		print("  ! %s" % String(p))
	var text: String = FileAccess.get_file_as_string(lib.DOC)
	# Переводы строк остаются как в файле: git на Windows отдаёт его с CRLF.
	var out: String = lib.rebuilt(text)
	if out == "":
		push_error("item_guide: в %s нет меток таблиц (%s, %s, %s)" % [lib.DOC, lib.BEGIN, lib.BLOCKS_BEGIN,
				lib.CRAFTS_BEGIN])
		quit(1)
		return
	if out != text:
		var f: FileAccess = FileAccess.open(lib.DOC, FileAccess.WRITE)
		f.store_string(out)
		f.close()
	print("item_guide: предметов %d, замечаний %d, документ %s" % [lib.live_items().size(), problems.size(),
			"обновлён" if out != text else "без изменений"])
	quit(0 if problems.is_empty() else 1)
