extends SceneTree
## Эталон пульта световой почты для первого этапа ADR-037.
## По умолчанию только сверяет. Перезапись после изменения правил — с флагом --write.

const Instrument = preload("res://scripts/campaign/flight_instrument.gd")
const FIXTURE := "res://engine/tests/flight_beam.tsv"


func _init() -> void:
	var rows := PackedStringArray()
	for kind in Instrument.RAYS:
		for mask in range(16):
			var path := PackedStringArray()
			for cell: Vector2i in Instrument.trace(kind, mask):
				path.append("%d,%d" % [cell.x, cell.y])
			var solved := Instrument.operate(kind, {"n": mask}, 4)
			rows.append("%s\t%d\t%d\t%s" % [kind, mask, int(solved), " ".join(path)])
	var reference := "\n".join(rows) + "\n"
	if OS.get_cmdline_user_args().has("--write"):
		var file := FileAccess.open(FIXTURE, FileAccess.WRITE)
		if file == null:
			printerr("Не удалось открыть ", FIXTURE, " для записи")
			quit(1)
			return
		file.store_string(reference)
		file.close()
	if FileAccess.get_file_as_string(FIXTURE).replace("\r\n", "\n") != reference:
		printerr("Пути или ответы световой почты расходятся с ", FIXTURE)
		quit(1)
		return
	print("Световая почта — совпали пути и ответы для %d положений" % rows.size())
	quit(0)
