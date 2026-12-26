extends RefCounted
## Полосы препятствий для сверок ядра на Rust: пол с перепадами, горки, стенки, бассейны и лава, а для
## санок и лыж — снежная трасса. По ним ходит герой (tools/hero_reference.gd) и на них копают и строят
## (tools/paws_reference.gd).

## Из чего сложен пол. Чаще всего — обычный камень.
const FLOORS: Array[int] = [IDs.T.STONE, IDs.T.STONE, IDs.T.GRASS, IDs.T.ICE, IDs.T.MUSH_CAP, IDs.T.RUBBER, IDs.T.SNOW,
		IDs.T.SNOW_HALF]

var world: Node
var rng: RandomNumberGenerator


func _init(p_world: Node, p_rng: RandomNumberGenerator) -> void:
	world = p_world
	rng = p_rng


## Пол с перепадами до deep клеток, сверху — потолки, стенки, бассейны, лава и горки.
func build(deep: int) -> PackedByteArray:
	var tiles: PackedByteArray = world.tiles
	tiles.fill(IDs.T.AIR)
	var top := 66
	var x := 0
	while x < world.W:
		var length := rng.randi_range(3, 14)
		var ground: int = FLOORS[rng.randi_range(0, FLOORS.size() - 1)]
		var layers := rng.randi_range(1, 4)
		var pool := rng.randi_range(0, 9)
		for k in range(x, mini(x + length, world.W)):
			for y in range(top, world.H):
				tiles[y * world.W + k] = ground if y < top + layers and (ground != IDs.T.SNOW_HALF or y == top) else IDs.T.STONE
			# Бассейн или лава между бортиками.
			if pool < 3 and k > x and k < x + length - 1:
				for y in range(top, top + 2 + layers * 2):
					tiles[y * world.W + k] = IDs.T.LAVA if pool == 0 else IDs.T.WATER
		if pool >= 3:
			_obstacle(tiles, x, length, top)
		x += length
		if rng.randi_range(0, 2) == 0:
			top = _ramp(tiles, x, top)
			x += 8
		else:
			top = clampi(top + rng.randi_range(-3, 3), 66 - deep / 2, 66 + deep)
			if rng.randi_range(0, 7) == 0:
				top = 66 + rng.randi_range(-deep / 2, deep)
	return tiles


## Трасса через весь мир: спуски горкой и лесенкой, выкаты, трамплины над пропастью и подъёмы.
func piste() -> PackedByteArray:
	var tiles: PackedByteArray = world.tiles
	tiles.fill(IDs.T.AIR)
	var tops: Array[Vector2i] = []   # ряд верхней клетки столбца и сама клетка
	var top := 40
	while tops.size() < world.W:
		var length := rng.randi_range(3, 12)
		match 4 if top > 100 else rng.randi_range(0, 4):
			0, 1:
				for k in length:
					tops.append(Vector2i(top, IDs.T.SNOW_RAMP_L))
					top += 1
			2:
				for k in length:
					for step in rng.randi_range(1, 4):
						tops.append(Vector2i(top, IDs.T.SNOW))
					if rng.randi_range(0, 3) == 0:
						tops.append(Vector2i(top, IDs.T.SNOW_HALF))
					top += rng.randi_range(1, 2)
			3:
				for k in length / 2:
					tops.append(Vector2i(top, IDs.T.SNOW if k < 2 else [IDs.T.SNOW, IDs.T.ICE, IDs.T.STONE][rng.randi_range(0, 2)]))
				for k in rng.randi_range(1, 3):
					top -= 1
					tops.append(Vector2i(top, IDs.T.SNOW_RAMP_R))
				for k in rng.randi_range(0, 6):
					tops.append(Vector2i(top + rng.randi_range(6, 20), IDs.T.SNOW))
				top = maxi(30, top + rng.randi_range(-4, 12))
			4:
				for k in length:
					if top > 30:
						top -= 1
						tops.append(Vector2i(top, IDs.T.SNOW_RAMP_R))
				tops.append(Vector2i(top, IDs.T.SNOW))
	for x: int in world.W:
		put(tiles, x, tops[x].x, tops[x].y)
		for y in range(tops[x].x + 1, world.H):
			put(tiles, x, y, IDs.T.SNOW)
	return tiles


## Клетка воздуха над полом, с которой герой начинает путь.
func start() -> Vector2i:
	var cell := Vector2i(8, 0)
	while not world.is_solid_cell(cell + Vector2i(0, 2)):
		cell.y += 1
	return cell


## Стенка, ступенька, потолок, колодец из резины или открытая дверь.
func _obstacle(tiles: PackedByteArray, x: int, length: int, top: int) -> void:
	var at := x + rng.randi_range(0, length - 1)
	var tile: int = [IDs.T.STONE, IDs.T.RUBBER, IDs.T.STONE, IDs.T.ICE][rng.randi_range(0, 3)]
	match rng.randi_range(0, 5):
		0:
			for y in rng.randi_range(1, 7):
				put(tiles, at, top - 1 - y, tile)
		1:
			put(tiles, at, top - 1, tile)
		2:
			for k in length:
				put(tiles, x + k, top - rng.randi_range(2, 5), tile)
		3:
			for y in range(2, 14):
				put(tiles, at, top - y, IDs.T.RUBBER)
				put(tiles, at + 3, top - y, IDs.T.RUBBER)
		4:
			put(tiles, at, top - 1, IDs.T.DOOR_OPEN)
			put(tiles, at, top - 3, IDs.T.SNOW_HALF)


## Горка вверх или вниз из снега, иногда с полублоком на стыке. Возвращает новую высоту.
func _ramp(tiles: PackedByteArray, x: int, top: int) -> int:
	var up := rng.randi_range(0, 1) == 1 and top > 40
	for k in 8:
		var y := top - 1 - k if up else top + k
		for row in range(y + 1, world.H):
			put(tiles, x + k, row, IDs.T.SNOW if row < y + 3 else IDs.T.STONE)
		put(tiles, x + k, y, IDs.T.SNOW_RAMP_R if up else IDs.T.SNOW_RAMP_L)
		if rng.randi_range(0, 9) == 0:
			put(tiles, x + k, y, IDs.T.SNOW_HALF)
	return top - 8 if up else top + 8


func put(tiles: PackedByteArray, x: int, y: int, tile: int) -> void:
	if x >= 0 and x < world.W and y >= 0 and y < world.H:
		tiles[y * world.W + x] = tile
