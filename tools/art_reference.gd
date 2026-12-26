extends SceneTree
## Эталон картинок тайлов и значков предметов для ядра на Rust (ADR-037): атлас игры до байта,
## узоры своих блоков, фоны клеток и выбор картинки в каждой клетке восьми краёв с текущей водой.
## Сверяет engine/examples/verify_art.rs.
##
##   python3 -B tools/ci_tool.py res://tools/art_reference.gd --quit-after 2

const SEED := 31337
const OUTPUT := "res://engine/target/art.bin"

var world: Node
var db: Node
var file: FileAccess
var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(0 if _write() else 1)


func _write() -> bool:
	world = root.get_node("World")
	db = root.get_node("DB")
	# В режиме --script этот класс обращается к автозагрузкам, поэтому грузим его здесь.
	var biomes := load("res://scripts/world/biomes.gd")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	file = FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		return false
	_atlas()
	_icons()
	for k in biomes.ORDER.size():
		_cells(biomes.ORDER[k], k)
	_own_blocks()
	var ok := file.get_error() == OK
	file.close()
	print("Картинки тайлов — %d в атласе, %d краёв по %d клеток" % [
			db.atlas_cells.size(), biomes.ORDER.size(), world.W * world.H])
	return ok


func _slot(cell: Vector2i) -> int:
	return 0xFFFF if cell.x < 0 else cell.y * db.ATLAS_COLS + cell.x


func _atlas() -> void:
	var img: Image = db.atlas_texture.get_image()
	file.store_16(IDs.TILE_COUNT)
	file.store_16(db.VARIANTS)
	file.store_16(db.atlas_cells.size())
	for cell in db.atlas_var:
		file.store_16(_slot(cell))
	for cell: Vector2i in db.atlas_cells:
		_image(img.get_region(Rect2i(cell * db.TILE_SIZE, Vector2i.ONE * db.TILE_SIZE)))
	for code in db.BACK_CODES:
		_image(db.back_image(code))


## Значок постройки игра снимает с неё самой, а снятые вещи меняются на новые при загрузке мира.
func _icons() -> void:
	var ids: Array = db.item_defs.keys().filter(func(id: int) -> bool:
		return id > 0 and not db.item_def(id).get("legacy", false) and not db.item_place(id).begins_with("machine:"))
	file.store_16(ids.size())
	for id: int in ids:
		file.store_16(id)
		_image(db.item_texture(id).get_image())


func _image(img: Image) -> void:
	assert(img.get_format() == Image.FORMAT_RGBA8 and img.get_data().size() == 1024)
	file.store_buffer(img.get_data())


func _cells(biome: String, k: int) -> void:
	world.biome = biome
	# Полоса мостовой: в городе у неё своя поверхность, на остальных краях её нет.
	world.city_span = Vector2i(200, 330) if biome == "city" else Vector2i(-1, -1)
	world._generate_terrain(SEED)
	world._build_biome_rows()
	world._init_fluid_from_tiles()
	world._init_lava_from_tiles()
	rng.seed = SEED + k
	# В небе вперемешку все тайлы: кромки каждого к каждому.
	for y in range(3, 15):
		for x in range(20, 140):
			var id := rng.randi_range(0, IDs.TILE_COUNT - 1)
			if rng.randf() < 0.75 and id != IDs.T.WATER:
				world.tiles[y * world.W + x] = id
	# Ямы под водоёмами и вёдра на склонах: гладь, струи и плёнка.
	for step in 60:
		var from: int = rng.randi_range(0, world.W * world.H - 1)
		var i: int = maxi(world.tiles.find(IDs.T.WATER, from), 0)
		for depth in rng.randi_range(1, 5):
			if i / world.W + depth < world.H - 4:
				world.set_tile(i % world.W, i / world.W + depth, IDs.T.AIR)
		var x: int = rng.randi_range(1, world.W - 2)
		world.pour_fluid(Vector2i(x, world.surface[x] - 1), rng.randi_range(1, 20))
		# Навес вплотную над полной водой: светлой кромки под ним нет.
		i = maxi(world.tiles.find(IDs.T.WATER, from), world.W)
		if world.tiles[i - world.W] == IDs.T.AIR:
			world.set_tile(i % world.W, i / world.W - 1, IDs.T.STONE)
		for frame in rng.randi_range(0, 9):
			world._process(1.0 / 60.0)
	for y in world.surface:
		file.store_8(y)
	file.store_buffer(world.tiles)
	file.store_buffer(world.fluid)
	for y in world.H:
		for x in world.W:
			file.store_16(_slot(world.cell_atlas(x, y)))


## Свои блоки мира сервера: каждый узор тремя цветами.
func _own_blocks() -> void:
	rng.seed = SEED
	for first in [0, 2]:
		for k in db.CUSTOM_SLOTS:
			var colors: Array = []
			for tone in 3:
				var rgb := rng.randi_range(0, 0xFFFFFF)
				file.store_32(rgb)
				colors.append(Color("#%06x" % rgb))
			var pattern: int = first + k
			file.store_8(pattern)
			db.custom_style[k] = {"colors": colors, "pattern": db.CUSTOM_PATTERNS[pattern]}
		for k in db.CUSTOM_SLOTS:
			_image(db.variant_image(IDs.T.CUSTOM_0 + k, 0, 0, 0))
			_image(db.block_icon(IDs.T.CUSTOM_0 + k))
