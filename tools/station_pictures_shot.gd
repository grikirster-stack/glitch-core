extends SceneTree
## Все картинки станций (scripts/campaign/flight_pictures.gd) одной сеткой — проверить глазами,
## что каждая читается. Headless не рисует — окно за экраном:
##   godot --path . --audio-driver Dummy --windowed --position -10000,-10000 \
##     --resolution 1530x900 --script res://tools/station_pictures_shot.gd [-- --out=res://…png]

const Pictures = preload("res://scripts/campaign/flight_pictures.gd")
const CELL := Vector2(300,140)
const COLS := 4
const ZOOM := 1.25
## Ключ станции, её вид и то, что меняет рисунок (тормоз саней, груз на них).
const SHOTS := [
	["order","order",{}], ["sled","sled",{"brake":true}],
	["@sled","sled",{"brake":false,"found":{"coal":true,"lens":true}}], ["coal","load",{}],
	["lens","load",{}], ["unload","load",{}], ["trial","trial",{}], ["vine","read",{}],
	["manifest","read",{}], ["timber","read",{}], ["gate","read",{}], ["tracks","read",{}],
	["west","read",{}], ["east","read",{}], ["crate","read",{}], ["stove","read",{}],
	["stair","read",{}], ["ridge","read",{}],
]

var _out := "res://docs/img/shots/station_pictures.png"


class Cell extends Control:
	var key := ""
	var kind := ""
	var state := {}

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,size),Color("#171e2b"))
		Pictures.paint(self,key,kind,Vector2(size.x*0.5,8.0+53.0),0.6,state)
		draw_string(ThemeDB.fallback_font,Vector2(8,size.y-8),key,HORIZONTAL_ALIGNMENT_LEFT,-1,14,Color("#f3ecda"))


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
	if DisplayServer.get_name() == "headless":
		print("station_pictures_shot: headless не рендерит — нужен прогон с окном за экраном")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	_build.call_deferred()


func _build() -> void:
	var rows := ceili(SHOTS.size()/float(COLS))
	# Пиксель в пиксель, поверх подсказок и полос HUD (они автозагрузки и рисуются и тут).
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var layer := CanvasLayer.new()
	layer.layer = 200
	root.add_child(layer)
	var board := ColorRect.new()
	board.color = Color("#101523")
	board.size = Vector2(COLS*CELL.x+12,rows*CELL.y+12)
	board.scale = Vector2.ONE*ZOOM
	layer.add_child(board)
	for i in SHOTS.size():
		var cell := Cell.new()
		cell.key = SHOTS[i][0]
		cell.kind = SHOTS[i][1]
		cell.state = SHOTS[i][2]
		cell.position = Vector2(6+(i%COLS)*CELL.x,6+(i/COLS)*CELL.y)
		cell.size = CELL-Vector2(6,6)
		board.add_child(cell)
	for i in 3:
		await process_frame
	var img := root.get_texture().get_image()
	img = img.get_region(Rect2i(Vector2i.ZERO,Vector2i(board.size*ZOOM)))
	img.save_png(ProjectSettings.globalize_path(_out))
	print("station_pictures_shot: ",_out)
	quit(0)
