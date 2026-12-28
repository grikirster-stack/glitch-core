extends SceneTree
## Котик целиком: шапка ателье вместо шапки края, бант и шарф, вышивка под ремнём.
## По три рисунка одной позы: без шапки, в шапке, в шапке и с вышивкой на грудке.

const OUTPUT := "res://engine/target/atelier_hat.bin"
const CHEST := "44440555" + "11222330" + "067899aa" + "bbccdde0" + "efffff22" + "50000005" + "ffffffff"
const THREADS := [[0, 0], [1, 0], [127, 0], [0, 31], [128, 0], [255, 31], [41, 3], [82, 20]]

var _avatar: GDScript
var _atelier: GDScript
var _canvas


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Обе копии работают с одним холстом-записью. В Avatar меняем в памяти
	# только получателя вызовов draw и draw_hat, сами методы остаются игровыми.
	var recorder: GDScript = load("res://engine/tools/draw_recorder.gd")
	_canvas = recorder.new()
	_atelier = recorder.open("res://scripts/core/atelier.gd")
	_avatar = recorder.open("res://scripts/core/avatar.gd", {
		"Atelier.draw(canvas,": 'state["atelier"].draw(canvas,',
		"Atelier.draw_hat(canvas,": 'state["atelier"].draw_hat(canvas,',
	})
	var style: GDScript = load("res://scripts/world/biome_style.gd")
	var biomes: Array = load("res://scripts/world/biomes.gd").ORDER
	var hats: Array[String] = [
		"11223344" + "55667788" + "99aabbcc" + "ddeeff0f",
		"40000000" + "04000080" + "00408800" + "44444448",
		"dddddddd" + "dddddddd" + "dddddddd" + "dddddddd",
	]
	for i in Atelier.hat_guide_count():
		hats.append(Atelier.encode_hat(Atelier.hat_guide_cells(i)))
	var count := (biomes.size() + 1) * 5 * 2 * 3
	_canvas.out.put_u16(count)
	for biome in range(-1, biomes.size()):
		var outfit: Dictionary = style.outfit(biomes[biome]) if biome >= 0 else {}
		for wear in 5:
			# Шарф, бант, без аксессуара, очки и грибная шляпка.
			var n: int = (biome + 1) * 5 + wear
			var hat := hats[(n + biome + 1) % hats.size()]
			for facing: int in [1, -1]:
				_cat(n, wear, facing, biome, outfit, "", CHEST if n % 3 != 0 else "")
				_cat(n, wear, facing, biome, outfit, hat, "")
				_cat(n, wear, facing, biome, outfit, hat, CHEST)
	if _canvas.out.get_size() + 2 > 8 * 1024 * 1024:
		printerr("Слишком большая запись котиков")
		quit(1)
		return
	var ok: bool = _canvas.save(OUTPUT)
	quit(0 if ok else 1)


func _cat(n: int, wear: int, facing: int, biome: int, outfit: Dictionary, hat: String, chest: String) -> void:
	var head := 4 + ((n >> 1) & 3)
	var pack := (n + (n >> 3)) & 3
	var look := (n & 15) | (head << 4) | (wear << 8) | (pack << 12)
	var stance := n % 7
	var walk := float(n) * 0.375
	var breath := float(n) * 0.125
	var speed := float(n % 5) * 0.25
	var hurt: float = [0.0, 0.25, 0.0, 1.0, 0.625, 0.0][n % 6]
	var air := n % 3 == 1
	var work := n % 4 == 2
	var crouch := n % 2 == 1
	var light: int = THREADS[n % THREADS.size()][0]
	var shine: int = THREADS[n % THREADS.size()][1]

	var data: StreamPeerBuffer = _canvas.out
	data.put_u16(look)
	data.put_u8(int(facing > 0))
	for value in [walk, breath, speed, hurt]:
		data.put_double(value)
	for flag in [air, work, crouch]:
		data.put_u8(int(flag))
	data.put_u8(biome + 1)
	data.put_u8(stance)
	data.put_u8(light)
	data.put_u8(shine)
	data.put_utf8_string(hat)
	data.put_utf8_string(chest)

	var body: Dictionary = _avatar.layout(look, facing, walk, breath, speed, air, work, stance)
	if crouch:
		body = body.duplicate()
		_avatar.squash(body)
	var state := {"shadow": false, "outfit": outfit, "breath": breath, "flash": hurt,
			"atelier": _atelier, "amb": Color.WHITE,
			"hat_stitch": Atelier.hat_runs(Atelier.decode_hat(hat), light, shine),
			"stitch": Atelier.runs(Atelier.decode(chest), light, shine)}
	_avatar.draw(_canvas, body, look, state)
	_canvas.end_list()
