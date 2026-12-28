extends "res://tools/campaign_reference.gd"
## Эталон рисунков «Первого рейса» для ядра на Rust (ADR-037): картинки и схемы в окне станции, метки в мире,
## стрелки над ними, здания глав и где в главе стоят жители. Сверяет engine/examples/verify_flight_art.rs.
##
##   python3 -B tools/engine_check.py flight_art

const PICTURES := "res://engine/target/flight_art.bin"
const Recorder := preload("res://engine/tools/draw_recorder.gd")
const HERE := 'load("res://tools/flight_art_reference.gd").parts'
const AGES: Array[float] = [0.1, 0.4, 0.61, 1.4, 2.75]
## Что нажимают на приборе перед снимком.
const TOUCHES := {
	"bearing": ["", "0001", "00001001001114222332200433111333314", "00001001001114222332200433111333"],
	"trail": ["", "00001001001114222332200433133314"],
	"stow": ["", "0000011", "000001110132233132213220133"],
	"beam": ["", "0", "02", "123", "0123"],
	"beam_short": ["", "13", "012"],
	"beam_return": ["", "03", "1230"],
	"scope": ["", "4", "44", "433355", "4333322", "43333225", "433332255"],
	"deck": ["", "03", "0112", "00011"],
	"deck_far": ["", "0001123", "112"],
	"gallery": ["", "1", "112", "112112"],
	"gallery_far": ["", "2", "112", "21121111", "2112111122"],
	"card": ["", "0"],
	"probe": ["", "0", "01", "02"],
	"guard": ["", "01", "02"],
	"kit": ["", "0", "1"],
}
## Котиков рисует свой эталон.
const CATS: Array[String] = ["cat", "crew"]

## Скрипты игры, которым вместо узла отдают запись. К ним обращаются переписанные копии.
static var parts := {}

var _canvas: RefCounted
var _count := 0


func _run() -> void:
	if not root.get_node("Game").voyage.is_inside_tree():
		_run.call_deferred()
		return
	_prepare()
	if not _open_campaign():
		quit(1)
		return
	_canvas = Recorder.new()
	Recorder.pen = _canvas
	var view := {"view: Control": "view: Pen"}
	parts = {
		"field": Recorder.open_node("res://scripts/campaign/flight_field.gd", view),
		"scope": Recorder.open_node("res://scripts/campaign/flight_scope.gd", view),
		"crossing": Recorder.open_node("res://scripts/campaign/flight_crossing.gd", view),
		"pictures": Recorder.open("res://scripts/campaign/flight_pictures.gd", {"cv: CanvasItem": "cv"}),
		"rocket": Recorder.open("res://scripts/entities/rocket.gd", {"cab.build_cabin(self)": "pass"}),
	}
	var windows := _windows()
	for id: String in _campaign.CHAPTERS:
		_chapter(id)
	print("Рисунки кампании — %d в окне станции, %d в мире" % [windows, _count - windows])
	quit(0 if not _broken and _canvas.save(PICTURES) else 1)


## Запись о рисунке, а за ней сам рисунок.
func _put(about: Dictionary, draw: Callable) -> void:
	_canvas.out.put_u8(1)
	_canvas.out.put_var(about)
	draw.call()
	_canvas.draw_set_transform(Vector2.ZERO)
	_canvas.end_list()
	_count += 1


# ------------------------------------------------------------------ ОКНО СТАНЦИИ

## Глава, какой её видит рисунок окна.
class Told:
	var opened := ""
	var kind := ""
	var controls := {}
	var brake := true
	var found := {}

	func mechanism(_key: String) -> String:
		return kind


func _windows() -> int:
	var desk: GDScript = Recorder.open_node("res://scripts/campaign/flight_desk.gd", {
		"Tool.Field.paint(self,": HERE + ".field.paint(Pen.pen,",
		"Tool.Scope.paint(self,": HERE + ".scope.paint(Pen.pen,",
		"Tool.Crossing.paint(self,": HERE + ".crossing.paint(Pen.pen,",
		"Pictures.paint(self,": HERE + ".pictures.paint(Pen.pen,",
	})
	var host: CanvasLayer = desk.new()
	var told := Told.new()
	host.mission = told
	var diagram: Control = desk.get_script_constant_map()["Diagram"].new()
	diagram.host = host
	var seen := {}
	for n in range(1, 6):
		for spot: Dictionary in load("res://scripts/campaign/flight_script.gd").chapter(n).spots:
			for kind: String in _devices_of(spot.key, spot.kind):
				if kind in CATS or seen.has([spot.key, kind]):
					continue
				seen[[spot.key, kind]] = true
				for touch: String in TOUCHES.get(kind, [""]):
					_window(diagram, told, spot.key, kind, touch, {})
	for loaded: Array in [[], ["coal"], ["coal", "lens"], ["coal", "lens", "unload"]]:
		for brake in [true, false]:
			told.brake = brake
			_window(diagram, told, "@sled", "sled", "", _campaign_set(loaded))
	diagram.free()
	host.free()
	return _count


func _campaign_set(keys: Array) -> Dictionary:
	var found := {}
	for key: String in keys:
		found[key] = true
	return found


## Какие приборы бывают у станции (`FirstFlight.mechanism`).
func _devices_of(key: String, kind: String) -> Array:
	match key:
		"prints": return ["trail"]
		"shield": return ["guard"]
		"hull": return ["stow"]
		"crate": return ["read", "kit"]
		"cross1": return ["deck", "gallery"]
		"cross2": return ["deck_far", "gallery_far"]
	return [] if kind in ["arcs", "fuel", "land", "defend", "escort", "forge"] else [kind]


func _window(diagram: Control, told: Told, key: String, kind: String, touch: String, found: Dictionary) -> void:
	told.opened = key
	told.kind = kind
	told.found = found
	var state := {}
	for digit in touch:
		_tool.operate(kind, state, int(digit))
	told.controls = {key: state}
	for area: Vector2 in [Vector2(280, 106), Vector2(300, 190), Vector2(236, 118)]:
		_canvas.size = area
		diagram.size = area
		for age in AGES:
			diagram.age = age
			_put({"what": "window", "key": key, "kind": kind, "touch": touch, "size": area, "age": age,
					"brake": told.brake, "found": found.keys()}, diagram._draw)


# ------------------------------------------------------------------ МИР

func _chapter(id: String) -> void:
	var markers: GDScript = Recorder.open_node("res://scripts/campaign/flight_markers.gd", {
		"not visible_rect.has_point(camera*p)": "false",
		"var age := 0.0": "var age := 0.0\nvar cats := []",
		"\tvar visible_rect := get_viewport_rect().grow(80.0)\n\tvar camera := get_canvas_transform()\n\tfor key in mission.stations:":
				"\tfor key in mission.stations:",
		"_cat(mission.look_of(CREW[i]))": "cats.append([CREW[i],mission.pos(\"stove\")+Vector2((i-1)*21,0)])",
		"_cat(mission.look_of(CREW[i%3]))": "cats.append([CREW[i%3],p])",
		"if not _played_by_villager(key): _cat(mission.look_of(key))":
				"if not _played_by_villager(key): cats.append([key,mission.pos(key)])",
		"pins.draw_colored_polygon(": "Pen.pen.draw_colored_polygon(",
	})
	var backdrop: GDScript = Recorder.open_node("res://scripts/campaign/flight_backdrop.gd", {
		"Rocket.paint_hold(self,": HERE + ".rocket.paint_hold(Pen.pen,",
	})
	_walk(id, "bridge", false, func() -> void:
		var marks: Node2D = markers.new()
		marks.mission = _m
		current_scene.add_child(marks)
		marks._cast()
		var villagers: Array = _world.village_npcs.map(func(n: Node2D) -> Array: return [n.home, n.visible])
		var back: Node2D = backdrop.new()
		back.mission = _m
		_shoot(id, "start", marks, back, villagers)
		_do(["go", _m.pos(_m.book.spots[0].key)])
		for stage in _m.book.episodes.size():
			_m.stage = stage
			_shoot(id, "stage", marks, back, [])
		for key: String in _m.stations:
			_m.found[key] = true
		if _m.chapter == 5:
			_m.runners = [_m.pos("ember"), _m.pos("ember") + Vector2(40, 0), _m.pos("ember") + Vector2(80, 0)]
		_m.brake = false
		_shoot(id, "found", marks, back, [])
		_m.result = _m.Result.WON
		_shoot(id, "won", marks, back, [])
		back.free()
		current_scene.remove_child(marks)
		marks.free())


func _shoot(id: String, when: String, marks: Node2D, back: Node2D, villagers: Array) -> void:
	for age in AGES:
		marks.age = age
		back.age = age
		marks.cats = []
		var about := {"id": id, "when": when, "stage": _m.stage, "found": _m.found.keys(), "age": age, "brake": _m.brake,
				"party": _m.runners, "villagers": villagers, "pins": marks.pin_anchors()}
		_put(about.merged({"what": "props"}), marks._draw)
		_canvas.out.put_var(marks.cats)
		_put(about.merged({"what": "scenery"}), back._draw)
	_put({"what": "pin", "at": Vector2(100, 50), "tip": -28.0, "age": 0.3}, func() -> void:
		marks.age = 0.3
		marks._pin(Vector2(100, 50), -28.0))
