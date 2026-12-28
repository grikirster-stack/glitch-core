extends SceneTree
## Вышивка на грудке. В runs попадают целые полоски холста, в draw — только
## видимые прямоугольники, в порядке рисования и с исходным цветом Godot.

const OUTPUT := "res://engine/target/atelier_patch.bin"
# Все пятнадцать цветов, пробелы, асимметричные полоски и целый нижний ряд.
const PATCH := "44440555" + "11222330" + "067899aa" + "bbccdde0" + "efffff22" + "50000005" + "ffffffff"
# Шаг, скорость, прыжок, работа лапкой, поза (как в tools/scenarios/atelier.gd).
const POSES := [
	[0.0, 0.0, false, false, Avatar.POSE_STAND],
	[1.3, 1.0, false, false, Avatar.POSE_STAND],
	[2.9, 1.0, false, false, Avatar.POSE_STAND],
	[0.0, 0.6, true, false, Avatar.POSE_STAND],
	[0.0, 0.0, false, true, Avatar.POSE_STAND],
	[0.0, 0.0, false, false, Avatar.POSE_SIT],
	[0.0, 0.0, false, false, Avatar.POSE_BOARD],
	[0.0, 0.0, false, false, Avatar.POSE_BOARD_DOWN],
	[0.0, 0.0, false, false, Avatar.POSE_BOARD_UP],
	[0.0, 0.0, false, false, Avatar.POSE_BOARD_GRAB],
	[0.0, 0.0, false, false, Avatar.POSE_SKI_SPLIT],
]


class Drawing:
	var rectangles: Array = []

	func draw_rect(rect: Rect2, color: Color) -> void:
		rectangles.append([rect, color])


var _atelier: GDScript
var _steps: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Recorder снимает тип CanvasItem в памяти. Код Atelier.draw остаётся игровым.
	var recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_atelier = recorder.open("res://scripts/core/atelier.gd")
	var patch := Atelier.decode(PATCH)
	var full := Atelier.blank()
	full.fill(4)
	for facing: int in [1, -1]:
		for pose: Array in POSES:
			var body := Avatar.layout(Profile.DEFAULT_LOOK, facing, float(pose[0]), 0.3, float(pose[1]),
					bool(pose[2]), bool(pose[3]), int(pose[4]))
			for crouch in [false, true]:
				if crouch:
					body = body.duplicate()
					Avatar.squash(body)
				var torso: Rect2 = body["torso"]
				_record(full, torso, facing, 0, 0, 0.0, 0.0)
				_record(patch, torso, facing, 0, 31, 0.0, 0.375)
				_record(patch, torso, facing, 127, 0, 0.5, 1.04)
				_record(patch, torso, facing, 128, 31, 0.0, 2.6)

	# Каждая маска света, каждая маска блеска, несколько оборотов блика и радуги.
	var idle := Avatar.layout(Profile.DEFAULT_LOOK, 1, 0.0, 0.0, 0.0, false, false)
	var chest: Rect2 = idle["torso"]
	_record(Atelier.blank(), chest, 1, 255, 31, 0.0, 0.0)
	_record(patch, chest, 1, 0, 0, 0.0, 0.0)
	for light in 256:
		var shine: int = (13 * light + 7) & 31
		var flash := float(light % 5) * 0.25
		_record(patch, chest, 1, light, shine, flash, float(light) / 32.0)

	var data := var_to_bytes({"steps": _steps})
	if data.size() > 4 * 1024 * 1024 or _steps.back()["draw"].is_empty():
		printerr("Проверьте размер записи и команды вышивки: ", data.size())
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(data)
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _record(cells: PackedByteArray, torso: Rect2, facing: int, light: int, shine: int, flash: float, t: float) -> void:
	var runs := Atelier.runs(cells, light, shine)
	var pen := Drawing.new()
	# При белом освещении unlit делит каждую компоненту на 1.0.
	_atelier.draw(pen, torso, facing, runs, flash, Color.WHITE, t)
	_steps.append({"cells": cells, "light": light, "shine": shine, "torso": torso, "facing": facing,
			"flash": flash, "t": t, "runs": runs, "draw": pen.rectangles})
