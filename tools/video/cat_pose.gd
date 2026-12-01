extends SceneTree
## Котики крупно, на прозрачном фоне — для превью и концовок роликов
## (tools/video/youtube_pack.py). Рисует тот же Avatar.draw, что герой в игре.
##   godot --path . --windowed --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/video/cat_pose.gd -- --out=res://videos/brand/cats
## Пишет <out>/<имя>.png для каждой позы из POSES: Тим (вид 73), Кира (вид 67) и Зелёнчик
## (вид 8785), как в роликах; snow — в ушанке, варежках и валенках (одёжка Снежного края).

const CELL: Vector2 = Vector2(44.0, 52.0)
const SCALE: float = 14.0
## Одёжка Снежного края (BiomeStyle.OUTFITS["snow"]; здесь числами: --script не тянет World).
const SNOW: Dictionary = {"hat": "ushanka", "paws": "mittens", "feet": "valenki"}
## имя: [вид, смотрит (1 вправо), фаза шага, движение, в воздухе, работает, снег].
const POSES: Dictionary = {
	"tim_stand": [73, 1, 0.0, 0.0, false, false, false],
	"tim_work": [73, 1, 0.0, 0.0, false, true, false],
	"tim_run": [73, 1, 1.2, 1.0, false, false, false],
	"kira_stand": [67, -1, 0.0, 0.0, false, false, false],
	"kira_jump": [67, -1, 0.0, 0.0, true, false, false],
	"kira_work": [67, -1, 0.0, 0.0, false, true, false],
	"tim_snow": [73, 1, 0.0, 0.0, false, false, true],
	"tim_snow_jump": [73, 1, 0.0, 0.0, true, false, true],
	"kira_snow": [67, -1, 0.0, 0.0, false, false, true],
	"kira_snow_jump": [67, -1, 0.0, 0.0, true, false, true],
	# Зелёнчик в плаще странника (вид 8785) — «Звёздное зёрнышко».
	"zel_stand": [8785, 1, 0.0, 0.0, false, false, false],
	"zel_jump": [8785, -1, 0.0, 0.0, true, false, false],
}

var _out: String = "res://videos/brand/cats"
var _names: Array = []
var _vps: Array = []
var _frames: int = 0


class One extends Node2D:
	var lay: Dictionary = {}
	var look: int = 0
	var state: Dictionary = {}

	func _draw() -> void:
		Avatar.draw(self, lay, look, state)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	for name in POSES.keys():
		var p: Array = POSES[name]
		var one: One = One.new()
		one.look = int(p[0])
		one.lay = Avatar.layout(one.look, int(p[1]), float(p[2]), 0.0, float(p[3]), bool(p[4]), bool(p[5]))
		one.state = {"outfit": SNOW} if bool(p[6]) else {}
		one.scale = Vector2(SCALE, SCALE)
		one.position = Vector2(CELL.x * 0.5, CELL.y * 0.66) * SCALE
		var vp: SubViewport = SubViewport.new()
		vp.size = Vector2i(int(CELL.x * SCALE), int(CELL.y * SCALE))
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
		vp.add_child(one)
		root.add_child(vp)
		_names.append(name)
		_vps.append(vp)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 4:
		return false
	var dir: String = ProjectSettings.globalize_path(_out)
	DirAccess.make_dir_recursive_absolute(dir)
	for i in _names.size():
		var img: Image = (_vps[i] as SubViewport).get_texture().get_image()
		var used: Rect2i = img.get_used_rect()
		if used.size.x > 0:
			img = img.get_region(used)
		var err: Error = img.save_png(dir.path_join("%s.png" % _names[i]))
		print("котик: %s (%s) %s" % [_names[i], error_string(err), str(img.get_size())])
	return true
