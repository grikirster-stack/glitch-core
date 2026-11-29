extends SceneTree
## Лист котиков для глаз: окрасы, головы, одёжка и позы — PNG в папку --out=.
##   godot --path . --windowed --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/cat_sheet.gd -- --out=res://docs/img/cats.png
## Рисует тот же Avatar.draw, что герой в игре: что на листе — то и в мире.

const CELL: Vector2 = Vector2(30.0, 38.0)
const SCALE: float = 4.0

var _out: String = "res://docs/img/cats.png"
var _vp: SubViewport = null
var _frames: int = 0


class Sheet extends Node2D:
	var items: Array = []

	func _draw() -> void:
		for it in items:
			draw_set_transform(it["pos"], 0.0, Vector2.ONE)
			Avatar.draw(self, it["lay"], it["look"], it.get("state", {}))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	var rows: Array = []
	# Ряд 1: 16 окрасов с ушками. Ряд 2: головы и одёжка. Ряд 3: позы пятныша.
	var coats: Array = []
	for c in 16:
		coats.append({"look": Profile.Look.pack(PackedInt32Array([c, 4, 2, 0]))})
	rows.append(coats)
	var dress: Array = []
	for head in [4, 5, 6, 7]:
		dress.append({"look": Profile.Look.pack(PackedInt32Array([1 if head == 5 else 0, head, 2, 3]))})
	for acc in [0, 1, 3]:
		dress.append({"look": Profile.Look.pack(PackedInt32Array([0, 4, acc, 0]))})
	for pack in [1, 2, 3]:
		dress.append({"look": Profile.Look.pack(PackedInt32Array([2, 4, 2, pack]))})
	dress.append({"look": Profile.DEFAULT_LOOK, "state": {"impostor": true, "lit": true}})
	dress.append({"look": 0})
	rows.append(dress)
	var poses: Array = []
	var hero: int = Profile.DEFAULT_LOOK
	for p in [[1, 0.0, 0.0, false, false], [1, 1.2, 1.0, false, false], [1, 4.3, 1.0, false, false],
			[1, 0.0, 0.0, true, false], [1, 0.0, 0.0, false, true], [-1, 0.0, 0.0, false, false],
			[-1, 1.2, 1.0, false, false], [-1, 0.0, 0.0, false, true]]:
		poses.append({"look": hero, "facing": p[0], "walk": p[1], "move": p[2], "air": p[3], "work": p[4]})
	rows.append(poses)
	var sheet: Sheet = Sheet.new()
	var w: int = 0
	for r in rows.size():
		w = maxi(w, (rows[r] as Array).size())
		for i in (rows[r] as Array).size():
			var it: Dictionary = rows[r][i]
			var lay: Dictionary = Avatar.layout(int(it["look"]), int(it.get("facing", 1)), float(it.get("walk", 0.0)),
					0.0, float(it.get("move", 0.0)), bool(it.get("air", false)), bool(it.get("work", false)))
			sheet.items.append({"pos": Vector2((float(i) + 0.5) * CELL.x, (float(r) + 0.62) * CELL.y),
					"lay": lay, "look": int(it["look"]), "state": it.get("state", {})})
	_vp = SubViewport.new()
	_vp.size = Vector2i(int(float(w) * CELL.x * SCALE), int(float(rows.size()) * CELL.y * SCALE))
	_vp.transparent_bg = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	var bg: ColorRect = ColorRect.new()
	bg.color = Color("#7A6E86")
	bg.size = Vector2(_vp.size)
	_vp.add_child(bg)
	sheet.scale = Vector2(SCALE, SCALE)
	_vp.add_child(sheet)
	root.add_child(_vp)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 4:
		return false
	var img: Image = _vp.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: Error = img.save_png(path)
	print("лист котиков: %s (%s)" % [path, error_string(err)])
	return true
