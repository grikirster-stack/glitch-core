extends SceneTree
## Кадр окна обмена с кодом друга (ADR-033, § 3): служба подставная, сеть не нужна.
##   godot --path . --windowed --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/friend_code_shot.gd -- --out=код.png [--state=ok|wait|new|friend] [--touch]
## --state: у отправителя код готов, на проверке или ещё не просили; friend — друг посмотрел работу.

var _out: String = "res://.work/friend_code.png"
var _state: String = "ok"
var _frames: int = 0
var _menu: Node = null
var _panel: Control = null
var _work: Dictionary = {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--state="):
			_state = a.substr(8)
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	_menu = load("res://scenes/menu.tscn").instantiate()
	root.add_child(_menu)


func _serve(what: String, _headers: PackedStringArray, _body: PackedByteArray) -> Dictionary:
	var answer: Dictionary = {"state": _state, "code": "MUR-7H9K-P3W2", "until": 1798700000, "left": 10}
	if what == "look":
		var image: Image = load("res://scripts/ui/friend_share_panel.gd").preview_image(_work)
		answer = {"kind": "patch", "until": 1798700000, "picture": Marshalls.raw_to_base64(image.save_png_to_buffer())}
	return {"http": 200, "data": JSON.stringify(answer).to_utf8_buffer()}


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 12:
		var codes: GDScript = load("res://scripts/net/share_codes.gd")
		codes.service_override = "http://127.0.0.1:1"
		codes.transport = _serve
		_work = load("res://scripts/core/friend_share.gd").patch(Atelier.guide_cells(0))
		_panel = load("res://scripts/ui/friend_share_panel.gd").new()
		_menu.add_child(_panel)
		if _state == "friend":
			_panel.open_receive()
			_panel._edit.text = "MUR-7H9K-P3W2"
			_panel._text_action()
		else:
			_panel.open_send(_work)
			if _state != "new":
				_panel._code_action()
	if _frames < 40:
		return false
	root.get_texture().get_image().save_png(_out)
	print("кадр: ", _out)
	return true
