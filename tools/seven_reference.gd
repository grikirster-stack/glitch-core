extends SceneTree
## Партитуры Радужного ядра: все 128 составов круга, с двойником и без, и все длины настоящей песни.
## Записываем именно score_of из игры, не копию её правил. Читает examples/verify_seven.rs.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fx: GDScript = load("res://scripts/entities/roll_call_fx.gd")
	var stream := FileAccess.open("res://engine/target/seven.bin", FileAccess.WRITE)
	if stream == null:
		quit(1)
		return
	var cases := 0
	for bits in 128:
		for twin in range(-1, 7):
			for size in ([0, 2, 3] if bits == 127 else [0]):
				var song: Array[int] = []
				song.resize(size)
				song.fill(2)
				var score: Array = fx.score_of(bits, song, twin)
				stream.store_8(bits)
				stream.store_8(twin + 1)
				stream.store_8(size)
				stream.store_8(score.size())
				for step in score:
					stream.store_double(step[0])
					stream.store_8(step[1])
					stream.store_8(step[2])
				cases += 1
	stream.close()
	print("Партитур из игры: ", cases)
	quit(0)
