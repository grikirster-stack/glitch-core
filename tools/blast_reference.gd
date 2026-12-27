extends "res://tools/play_reference.gd"
## Эталон ADR-037: взрывы. В каждом крае — запертая комната с холмами, рудой, прудом, садом и схемами на
## лучах, а по ней расставлены заряды: поодиночке, рядами и кучей. Одни уже горят, другие ждут луча,
## третьи стоят у растений и построек, чью опору взрыв обходит. Котик ставит заряды, поджигает и тушит,
## не успевает отбежать, летит от волны и садится мягко, тени бегут от грохота.
## В engine/target/blast.bin — то же, что в play.bin, а о каждом кадре ещё взрывы и фитили. То же самое
## повторяет engine/examples/verify_blast.rs.
##
##     python3 -B tools/ci_tool.py res://tools/blast_reference.gd --quit-after 2

const BLAST_OUTPUT := "res://engine/target/blast.bin"
const BLAST_SECONDS := 30
const SOURCES: Array[String] = ["Burner", "Ember", "Ember", "Blinker"]
const AIMS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

var _bangs := PackedFloat64Array()
## Сколько взрывов, бросков и мягких посадок было к прошлому кадру.
var _before := [0, 0, 0]


func _run() -> void:
	_seconds = BLAST_SECONDS
	_prepare()
	_play_rooms(BLAST_OUTPUT, "Взрывы")


func _open(file: PackedByteArray) -> bool:
	_before = [_blast.count, 0, 0]
	return super(file)


func _build_room(seed_value: int, biome: String, garden: bool) -> PackedByteArray:
	super(seed_value, biome, garden)
	for i in 4:
		_hero.inv.slots[i * 2] = ItemStack.new(IDs.I.DYNAMITE, _rng.randi_range(3, 10))
	return _save.encode(_save.gather())


func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	for i in 6:
		_build("Dynamite", _inside(room))
	for i in 3:
		var c := _ground(room)
		var step := _rng.randi_range(1, 4)
		for k in _rng.randi_range(3, 6):
			_build("Dynamite", c + Vector2i(k * step, 0))
	# Куча: в одном кадре догорает больше зарядов, чем взрывается.
	var heap := _ground(room)
	for y in 2:
		for x in 4:
			_build("Dynamite", heap + Vector2i(x, -y))
	for i in 6:
		_wire(_inside(room))


## Клетка на полу комнаты.
func _ground(room: Rect2i) -> Vector2i:
	var c := _inside(room)
	while c.y < room.end.y - 1 and not _world.is_solid_cell(c + Vector2i.DOWN):
		c.y += 1
	return c


## Источник света и заряд на его луче, порой за кнопкой, рычагом или дверью.
func _wire(c: Vector2i) -> void:
	var kind := SOURCES[_rng.randi_range(0, SOURCES.size() - 1)]
	_build(kind, c)
	var source: Node = _world.machines.get(c)
	if source == null or source.kind != kind or kind == "Blinker":
		return
	source.dir = _rng.randi_range(0, 3)
	var way := AIMS[source.dir]
	var gap := _rng.randi_range(2, 5)
	if gap > 2:
		_build(["Lever", "Button", "Blinker", "Delay"][_rng.randi_range(0, 3)], c + way)
	_build("Dynamite", c + way * gap)


## Заряды рядом: котик то поджигает, то тушит, а порой бросает всё и ставит новый.
func _decide() -> void:
	super()
	if _rng.randi_range(0, 150) == 0:
		_hero.inv.selected = _rng.randi_range(0, 3) * 2
		_aim_left = 0
	if _rng.randi_range(0, 24) > 0:
		return
	var near: Array = _world.machines.values().filter(func(m: Node2D) -> bool:
		return m.global_position.distance_to(_hero.global_position) < 70.0)
	if near.any(func(m: Node2D) -> bool: return m.kind not in TOUCHABLE):
		return
	for m: Node2D in near:
		if m.kind == "Dynamite" and m.global_position.distance_to(_hero.global_position) < 40.0:
			_aim = m.global_position
			_hero.test_input["mouse"] = _aim
			_held[KEY_E] = true
			return


## Взрывы этого кадра, бросило ли котика, сел ли он мягко, сколько фитилей горит и сколько им осталось.
func _note_frame() -> void:
	var now := [_blast.count, _hero.blast_tosses, _hero.blast_soft_landings]
	var burning := 0
	var left := 0.0
	for m: Node2D in _world.machines.values():
		if m.kind == "Dynamite" and m.lit():
			burning += 1
			left += m.fuse_left
	_bangs.append_array([now[0] - _before[0], int(now[1] > _before[1]), int(now[2] > _before[2]), burning, left])
	_before = now


func _noted() -> Dictionary:
	var out := {"bangs": _bangs.duplicate()}
	_bangs.clear()
	return out
