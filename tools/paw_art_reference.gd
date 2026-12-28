extends SceneTree
## Эталон ADR-037: рисунки у озера с лапой. Сама лапа, поющие головы, песенка над пианино, солнечный зайчик, Гость с
## цветами, голоса над берегом и всё, что вырастает за озером, — роща, островки вокруг неё и каждое место отдельно
## (scripts/world/star_echo_art.gd, _guest, _glint, _choir и scripts/ui/echo_horizon.gd).
## В engine/target/paw_art.bin — случайные позы с командами рисования, а за ними картинки горизонта по точкам. То же
## самое повторяет engine/examples/verify_paw_art.rs.
##
##     python3 -B tools/ci_tool.py res://tools/paw_art_reference.gd --quit-after 2

const OUTPUT := "res://engine/target/paw_art.bin"
const HERE := "res://scripts/world/star_echo_"

var _rng := RandomNumberGenerator.new()
var _canvas: RefCounted
var _game: Node
## Классы игры обращаются к автозагрузкам: в режиме --script они есть только в `_run`.
var _bud: GDScript
var _songs: GDScript
var _sky: GDScript
var _islands: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_rng.seed = 31337
	_game = root.get_node("Game")
	_bud = load("res://scripts/machines/light_bud.gd")
	_songs = load(HERE + "song.gd")
	_sky = load("res://scripts/ui/sky_backdrop.gd")
	_islands = load("res://scripts/ui/echo_horizon.gd")
	var Recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_canvas = Recorder.new()
	var paper := {"c: Node2D": "c", "not PixelCanvas.can_draw()": "false"}
	var art: GDScript = Recorder.open(HERE + "art.gd", paper)
	var guest: GDScript = Recorder.open(HERE + "guest.gd", paper)
	var glint: GDScript = Recorder.open(HERE + "glint.gd", {"c: Node2D": "c", "StarEchoArt._ring(": "Art._ring(",
			"static var _art: ImageTexture": "static var _art: ImageTexture\nstatic var Art"})
	var choir: GDScript = Recorder.open(HERE + "choir.gd", {"c: Node2D": "c", "StarEchoArt.singer(": "Art.singer(",
			"var shape: int = 0": "static var Art\nvar shape: int = 0"})
	glint.Art = art
	choir.Art = art
	for i in 80:
		_paw(art)
	for i in 30:
		_keys(art)
	for i in 60:
		_glint(glint)
	for i in 40:
		_guest(guest)
	for i in 60:
		_choir(choir)
	for i in 20:
		_star(art)
	_horizon()
	print("Лапа из озера — рисунки записаны")
	quit(0 if _canvas.save(OUTPUT) else 1)


func _number(from: float, to: float) -> float:
	var x := _rng.randf_range(from, to)
	_canvas.out.put_double(x)
	return x


func _flag() -> bool:
	return _whole(0, 1) == 1


func _whole(from: int, to: int) -> int:
	var x := _rng.randi_range(from, to)
	_canvas.out.put_u8(x)
	return x


## Голос звучит не всегда: в тишине рисунок другой.
func _pulse() -> float:
	return _number(0.0, 1.0) if _flag() else 0.0


func _paw(art: GDScript) -> void:
	var t := _number(0.0, 900.0)
	var pulse := _pulse()
	var color := _whole(0, 7)
	var solo := _flag()
	var named := _flag()
	var lean := _number(-28.0, 28.0) if _flag() else 0.0
	var dip := _number(0.0, 1.0) if _flag() else 0.0
	art.draw_paw(_canvas, _bud.tone_of(color), t, pulse, color != 0 and solo, named, lean, dip)
	_canvas.end_list()


func _keys(art: GDScript) -> void:
	_game.game_time = _number(0.0, 900.0)
	var beats := _whole(2, 3)
	var keys := _whole(1, beats)
	var color := _whole(1, 7)
	art.draw_keys(_canvas, keys, beats, _bud.tone_of(color), _pulse())
	_canvas.end_list()


func _glint(script: GDScript) -> void:
	var glint: RefCounted = script.new()
	_game.game_time = _number(0.0, 900.0)
	glint.mask = _whole(1, 7)
	glint.at = Vector2(_whole(0, 16) * 16 - 128, 0)
	glint.pos = Vector2(_number(-120.0, 120.0), _number(-90.0, 0.0))
	glint.phase = _whole(0, 3)
	glint._t = _number(0.0, 1.3)
	glint.draw(_canvas)
	_canvas.end_list()


func _guest(script: GDScript) -> void:
	var at := Vector2(_number(-300.0, 300.0), _number(-300.0, 300.0))
	var t := _number(0.0, 8.0)
	script.draw_guest(_canvas, at, t, _pulse(), _bud.tone_of(_whole(1, 7)))
	script.draw_flowers(_canvas, at, t, _whole(1, 2))
	_canvas.end_list()


## Песенка за озером: цвет рощи и сколько имён дали вокруг неё.
func _song() -> RefCounted:
	var song: RefCounted = _songs.new()
	song.color = _whole(1, 7)
	song.beats = _whole(2, 3)
	song.worked = _songs.ALL_WORK
	for i in _whole(0, 6):
		var fresh: Array = range(1, 8).filter(func(mask: int) -> bool: return song.shape_for(mask) < 0)
		var color: int = fresh[_rng.randi_range(0, fresh.size() - 1)]
		var shape: int = song.next_shape(_rng.randi_range(0, 8))
		_canvas.out.put_u8(shape)
		_canvas.out.put_u8(color)
		song.learn(shape, color, _songs.compose(color, song.color, 3))
	return song


func _choir(script: GDScript) -> void:
	var song := _song()
	_game.star_song = song
	var choir: RefCounted = script.new()
	var t := _number(0.0, 900.0)
	_game.game_time = t
	var preview := 0
	var trying := _flag()
	if trying and song.words.size() < _songs.EXTRA:
		preview = range(1, 8).filter(func(mask: int) -> bool: return song.shape_for(mask) < 0)[0]
		choir.begin(preview)
		if _flag():
			choir.second = preview
	choir.draw(_canvas, preview, _whole(1, 7), _pulse())
	_canvas.end_list()


## Звёздочка, а за ней — она же в полёте, со следом.
func _star(art: GDScript) -> void:
	var at := Vector2(_number(-90.0, 90.0), _number(-90.0, 90.0))
	art.draw_star(_canvas, at, _number(-0.1, 1.3))
	_canvas.end_list()
	var from := Vector2(_number(-300.0, 300.0), _number(-300.0, 0.0))
	_canvas.draw_line(at, at + from.normalized() * 58.0, Color("#FFF3A994"), 2.0)
	art.draw_star(_canvas, at, 1.2)
	_canvas.end_list()


func _horizon() -> void:
	for i in 30:
		var song := _song()
		var image: Image = _sky._bake_grove(_bud.tone_of(song.color))
		if not song.words.is_empty():
			image = _islands.new().panorama(image, song.words)
		_image(image)
	for shape in range(1, 9):
		for color in range(1, 8):
			_image(_islands.new().icon(shape, _bud.tone_of(color)))


func _image(image: Image) -> void:
	_canvas.out.put_u16(image.get_width())
	_canvas.out.put_u16(image.get_height())
	_canvas.out.put_data(image.get_data())
