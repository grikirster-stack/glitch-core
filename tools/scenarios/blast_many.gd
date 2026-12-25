extends ScenarioBase
## Много зарядов разом (docs/adr/0035-blast.md, «Склад зарядов»). Плейтест 25.12: ребёнок залил в
## мастерской прямоугольник из 400 атомных бомб — все они догорали в одном кадре, и игра вставала.
##  * за кадр — не больше одной атомной бомбы и двух динамитов, остальные ждут очереди;
##  * склад бомб взрывается не дольше Balance.BLAST_CHAIN_BOMBS взрывов: лишние сгорают в первом;
##  * склад роет больше чем вдвое против одной бомбы: следующие падают на дно воронки;
##  * полоса бомб через весь мир догорает до края;
##  * после склада часы идут, зарядов не осталось, сохранение посреди очереди её не теряет;
##  * в редакторе карты «Отменить» возвращает и землю, и все заряды.
##  --charges=N — сколько бомб в складе (по умолчанию 60).

const WAIT_MS: int = 120000

var _seed0: int = 0
var _biome0: String = ""
var _longest_ms: float = 0.0
var _most: int = 0
var _frames: int = 0
var _blasts: int = 0


func run() -> void:
	_seed0 = World.world_seed
	_biome0 = World.biome
	Engine.time_scale = 1.0
	Game.feel_in_scenario = true
	var many: int = 60
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--charges="):
			many = int(arg.get_slice("=", 1))
	await _store("AtomBomb", many, 1)
	ok("склад бомб: взрывов не больше %d" % (Balance.BLAST_CHAIN_BOMBS + 1), _blasts <= Balance.BLAST_CHAIN_BOMBS + 1, str(_blasts))
	await _deeper(many)
	await _store("Dynamite", 120, Balance.DYNAMITE_PER_FRAME)
	await _few()
	await _strip()
	await _saved()
	await _undone()
	Blast.finish()
	Game.feel_in_scenario = false
	make_biome(_biome0, _seed0)
	finish()


## Свежий мир и склад из n зарядов вида kind: ряды по двадцать на полу из камня.
func _pile(kind: String, n: int) -> Array[Dynamite]:
	make_biome(Biomes.MEADOW, _seed0)
	await get_tree().process_frame
	await get_tree().process_frame
	var out: Array[Dynamite] = []
	var x: int = _place()
	var top: int = World.surface[x] - 2
	clear_cells(Vector2i(x - 2, top - 24), Vector2i(x + 22, top))
	for i in n:
		out.append(put_machine(kind, Vector2i(x + i % 20, top - i / 20), 0) as Dynamite)
	await get_tree().process_frame
	return out


## Столбец, где широкую бомбу можно взорвать у каждого края склада.
func _place() -> int:
	var r: int = Balance.BOMB_WIDE_RADIUS
	for x in range(r + 12, World.W - r - 32, 15):
		var y: int = World.surface[x] - 2
		if Blast.refusal_pack(Vector2i(x, y), r, 0) == "" and Blast.refusal_pack(Vector2i(x + 20, y), r, 0) == "":
			return x
	return World.W / 2


func _left() -> int:
	var n: int = 0
	for c in World.machines:
		var m = World.machines[c]
		if is_instance_valid(m) and m is Dynamite and not m.is_queued_for_deletion():
			n += 1
	return n


## Ждать, пока все заряды не догорят; попутно — самый долгий кадр и сколько взрывов в одном кадре.
func _burn(wait_ms: int = WAIT_MS) -> int:
	var count0: int = Blast.count
	var start: int = Time.get_ticks_msec()
	_longest_ms = 0.0
	_most = 0
	_frames = 0
	while (_left() > 0 or Blast.busy()) and Time.get_ticks_msec() - start < wait_ms:
		var before: int = Blast.count
		var at: int = Time.get_ticks_usec()
		await get_tree().process_frame
		_longest_ms = maxf(_longest_ms, float(Time.get_ticks_usec() - at) / 1000.0)
		_most = maxi(_most, Blast.count - before)
		_frames += 1
	return Blast.count - count0


func _store(kind: String, n: int, per_frame: int) -> void:
	var pile: Array[Dynamite] = await _pile(kind, n)
	var stood: int = _left()
	var why: String = pile[0].ignite(0, 0.2)
	var start: int = Time.get_ticks_msec()
	var blasts: int = (await _burn()) if why == "" else 0
	var note: String = "зарядов %d, взрывов %d, в одном кадре до %d, кадров %d, самый долгий %d мс, всего %.1f с" % [
			stood, blasts, _most, _frames, int(_longest_ms), float(Time.get_ticks_msec() - start) / 1000.0]
	_blasts = blasts
	print("  СКЛАД %s: %s" % [kind, note])
	ok("%s: склад догорает по очереди, а не одним кадром" % kind, why == "" and stood == n and _most <= per_frame, note + " " + why)
	ok("%s: зарядов не осталось, часы идут" % kind, _left() == 0 and Engine.time_scale == 1.0)


## Сколько твёрдых клеток опустело, если взорвать склад из n бомб.
func _dug(n: int) -> int:
	var pile: Array[Dynamite] = await _pile("AtomBomb", n)
	var was: PackedByteArray = World.tiles.duplicate()
	pile[0].ignite(0, 0.2)
	await _burn()
	var gone: int = 0
	for i in was.size():
		if DB.tile_solid(was[i]) and not DB.tile_solid(World.tiles[i]):
			gone += 1
	return gone


func _deeper(many: int) -> void:
	var one: int = await _dug(1)
	var store: int = await _dug(many)
	ok("склад роет больше чем вдвое против одной бомбы", one > 0 and store > one * 2, "%d против %d" % [store, one])


## Несколько бомб рядом — у каждой свой взрыв: лишних нет.
func _few() -> void:
	var pile: Array[Dynamite] = await _pile("AtomBomb", 4)
	pile[0].ignite(0, 0.2)
	var blasts: int = await _burn()
	ok("четыре бомбы рядом взрываются все четыре", blasts == 4 and _most == 1, "взрывов %d" % blasts)


## Полоса через весь мир: упавшая на дно воронки бомба зажигает соседей оттуда, где стояла.
func _strip() -> void:
	make_biome(Biomes.MEADOW, _seed0)
	await get_tree().process_frame
	Game.creative = true   # в мастерской взрывать можно всюду, и у домов
	var first: Dynamite = null
	for x in range(20, World.W - 20, 24):
		var c := Vector2i(x, maxi(World.surface[x] - 1, 2))
		World.set_tile(c.x, c.y, IDs.T.AIR)
		var bomb: Dynamite = put_machine("AtomBomb", c, 0) as Dynamite
		if first == null:
			first = bomb
	var stood: int = _left()
	first.ignite(0, 0.2)
	var blasts: int = await _burn(60000)   # оборвётся цепь — бомбы останутся целы и не догорят
	Game.creative = false
	ok("полоса бомб через весь мир догорает до края", stood > 20 and _left() == 0 and _most == 1,
			"бомб %d, взрывов %d, осталось %d" % [stood, blasts, _left()])


## Сохранение посреди очереди: непогоревшие заряды в файле горят и после загрузки взрываются.
func _saved() -> void:
	var pile: Array[Dynamite] = await _pile("AtomBomb", 30)
	pile[0].ignite(0, 0.2)
	var count0: int = Blast.count
	for i in 2000:
		if Blast.count > count0:
			break
		await get_tree().process_frame
	var file: Dictionary = Save.decode(Save.encode(Save.gather()))
	var waiting: int = 0
	for rec: Dictionary in file.get("machines", []):
		if String(rec.get("kind", "")) == "AtomBomb" and float(rec.get("fuse", 0.0)) > 0.0:
			waiting += 1
	var left: int = _left()
	ok("сохранение посреди очереди помнит горящие бомбы", waiting == left and left == Balance.BLAST_CHAIN_BOMBS,
			"в файле %d, в мире %d" % [waiting, left])
	Save.apply(file)
	await get_tree().process_frame
	var loaded: int = _left()
	var blasts: int = await _burn()
	ok("после загрузки очередь догорает", loaded == left and blasts == left and _left() == 0 and Engine.time_scale == 1.0,
			"загружено %d, взрывов %d" % [loaded, blasts])


## Редактор карты: «Отменить» возвращает и сгоревшие в первом взрыве бомбы, и землю.
func _undone() -> void:
	var ed: MapEditor = MapEditor.instance
	ok("узел редактора есть", ed != null and is_instance_valid(ed))
	if ed == null:
		return
	var slot0: String = Save.slot
	var title0: String = Save.title
	var strokes0: Array = [ed.strokes, ed.painted, ed._undo.duplicate(true), ed._redo.duplicate(true)]
	var pile: Array[Dynamite] = await _pile("AtomBomb", 60)
	Game.creative = true
	Save.slot = Creative.slot(3)
	Save.title = Creative.title(3)
	ed.open()
	await wait(0.3)
	# Площадка склада могла подкопать пруд: ждём, пока вода стечёт, иначе снимок «до» устареет сам.
	var was: PackedByteArray = World.tiles.duplicate()
	for i in 30:
		await wait(0.5)
		if World.tiles == was:
			break
		was = World.tiles.duplicate()
	pile[0].ignite(0, 0.2)
	var blasts: int = await _burn()
	var dug: bool = World.tiles != was
	var at: int = Time.get_ticks_usec()
	var did: bool = ed.undo()
	var undo_ms: float = float(Time.get_ticks_usec() - at) / 1000.0
	print("  ОТМЕНА: взрывов %d, вернули за %d мс" % [blasts, int(undo_ms)])
	var wrong: Array[String] = _wrong(was)
	ok("в редакторе «Отменить» возвращает землю и весь склад", did and dug and wrong.is_empty() and _left() == 60,
			"зарядов %d, взрывов %d, не вернулось %d: %s" % [_left(), blasts, wrong.size(), ", ".join(wrong.slice(0, 12))])
	ed.redo()
	ok("повтор снова убирает весь склад", _left() == 0 and World.tiles != was)
	ed.close()
	ed.strokes = int(strokes0[0])
	ed.painted = int(strokes0[1])
	ed._undo.assign(strokes0[2])
	ed._redo.assign(strokes0[3])
	Game.creative = false
	Save.slot = slot0
	Save.title = title0
	Save.delete_world(Creative.slot(3))


## Клетки, где порода не та, что в снимке was: «столбец,строка было→стало».
func _wrong(was: PackedByteArray) -> Array[String]:
	var out: Array[String] = []
	if World.tiles == was:
		return out
	for i in was.size():
		if World.tiles[i] != was[i]:
			out.append("%d,%d %d→%d" % [i % World.W, i / World.W, was[i], World.tiles[i]])
	return out
