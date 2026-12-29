extends SceneTree
## Примерочная рисунков «Звёздного зёрнышка 4»: актёры на ровном фоне без игры, кадры — листом в PNG.
##
##   godot --path . --rendering-method gl_compatibility --script res://tools/video/star4_stage.gd -- план.json
##
## План: {"out": файл, "columns": сколько в ряд, "cell": [ширина, высота],
## "cells": [{"back": цвет, "zoom": крупность, "at": [x, y] середина кадра, "wait": секунд, "do": [приказы]}]}.

const FOLK: String = "res://tools/video/star4_folk.gd"     ## грузится на ходу: до автозагрузок игры его не собрать
const STEP: float = 1.0 / 60.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var size: Vector2i = Vector2i(int(plan["cell"][0]), int(plan["cell"][1]))
	var columns: int = int(plan.get("columns", 4))
	var cells: Array = plan["cells"]
	var rows: int = ceili(float(cells.size()) / float(columns))
	var sheet: Image = Image.create(size.x * columns, size.y * rows, false, Image.FORMAT_RGBA8)
	for k in cells.size():
		var shot: Image = await _cell(cells[k], size)
		sheet.blit_rect(shot, Rect2i(Vector2i.ZERO, size), Vector2i((k % columns) * size.x, (k / columns) * size.y))
	sheet.save_png(String(plan["out"]))
	print("[примерка] %d рисунков → %s" % [cells.size(), plan["out"]])
	quit()


func _cell(cell: Dictionary, size: Vector2i) -> Image:
	var view: SubViewport = SubViewport.new()
	view.size = size
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	root.add_child(view)
	var back: ColorRect = ColorRect.new()
	back.color = Color(String(cell.get("back", "#5A5470")))
	back.position = Vector2(-4000.0, -4000.0)
	back.size = Vector2(8000.0, 8000.0)
	back.z_index = -50
	view.add_child(back)
	var folk: Node2D = (load(FOLK) as GDScript).new()
	view.add_child(folk)
	folk.set_process(false)
	var zoom: float = float(cell.get("zoom", 3.0))
	var at: Array = cell.get("at", [0, 0])
	view.canvas_transform = Transform2D(0.0, Vector2(zoom, zoom), 0.0, Vector2(size) * 0.5 - Vector2(float(at[0]), float(at[1])) * zoom)
	for one in cell["do"]:
		folk.order(one)
	for i in maxi(1, int(float(cell.get("wait", 0.5)) / STEP)):
		folk._process(STEP)
	await process_frame
	await process_frame
	await process_frame
	var shot: Image = view.get_texture().get_image()
	shot.convert(Image.FORMAT_RGBA8)
	view.queue_free()
	return shot
