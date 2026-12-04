extends SceneTree
## Галерея домиков Мурграда: улицы нескольких миров и краёв на одной картинке — чтобы
## глазами проверить, что дома разные и по каждому видно, чей он (docs/cats.md).
## Окно не нужно: фасад дома запекается в Image (PixelCanvas.baked), его и кладём на лист.
##
##   godot --headless --path . --script res://tools/house_gallery.gd -- \
##       [--out=res://docs/img/shots/house_variety.png] [--biomes=meadow,snow,mountains] \
##       [--seeds=31337,4242,12345] [--scale=2] [--sky] [--signatures]
##
## Ряд — улица одного мира: дома в том же порядке и с теми же чертежами, что ставит
## World._place_street (старейшина, кузнец, герой, садовница, Зелёнчик), справа —
## обсерватория звездочёта (--sky). Кусты и деревья садиков — растения мира, на листе их нет.

const PAD: int = 28
const ROW_H: int = 232
const GROUND: int = 22
const GAP: int = 3

var _out: String = "res://docs/img/shots/house_variety.png"
var _biomes: PackedStringArray = PackedStringArray(["meadow", "snow", "mountains"])
var _seeds: PackedInt64Array = PackedInt64Array([31337, 4242, 12345])
var _scale: int = 2
var _sky: bool = false
## Печатать чертежи (VillageHouse.signature) вместо облика: сверить, что правка рисунка
## не сдвинула двери и окна.
var _signatures: bool = false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a.begins_with("--biomes="):
			_biomes = a.substr(9).split(",", false)
		elif a.begins_with("--seeds="):
			_seeds = PackedInt64Array()
			for s in a.substr(8).split(",", false):
				_seeds.append(int(s))
		elif a.begins_with("--scale="):
			_scale = clampi(int(a.substr(8)), 1, 4)
		elif a == "--sky":
			_sky = true
		elif a == "--signatures":
			_signatures = true
	_run.call_deferred()


func _run() -> void:
	await process_frame   # автозагрузки (DB — фактуры тайлов) готовы
	var house_script: GDScript = load("res://scripts/entities/village_house.gd")
	var village: GDScript = load("res://scripts/world/village.gd")
	var world: Node = root.get_node("World")
	var consts: Dictionary = world.get_script().get_script_constant_map()
	var street: Array = consts["VILLAGE_STREET"]
	var span: int = int(consts["VILLAGE_STREET_X"].y) - int(consts["VILLAGE_STREET_X"].x)
	var cols: int = span + 8 + (14 if _sky else 0)
	var width: int = PAD * 2 + cols * 16
	var rows: int = _biomes.size() * _seeds.size()
	var sheet: Image = Image.create_empty(width, rows * ROW_H, false, Image.FORMAT_RGBA8)
	var row: int = 0
	var listing: PackedStringArray = PackedStringArray()
	for biome in _biomes:
		village.set("biome", biome)
		for seed_value in _seeds:
			var y0: int = row * ROW_H
			sheet.fill_rect(Rect2i(0, y0, width, ROW_H - GROUND), _sky_color(biome))
			sheet.fill_rect(Rect2i(0, y0 + ROW_H - GROUND, width, GROUND), _ground_color(biome))
			sheet.fill_rect(Rect2i(0, y0 + ROW_H - GROUND, width, 2), _ground_color(biome).lightened(0.25))
			var houses: Array = _street(house_script, street, span, consts, int(seed_value))
			if _sky:
				var dome = house_script.new()
				dome.style = int(consts["VILLAGE_SKY"][0])
				dome.generate(int(seed_value) ^ (int(consts["VILLAGE_SALT"]) + dome.style * 7919), int(consts["VILLAGE_SKY_DOME"]))
				houses.append(dome)
			var x: int = PAD
			var names: PackedStringArray = PackedStringArray()
			for h in houses:
				var fp: Vector2i = h.footprint()
				var left: int = x - fp.x * 16
				h._bake_outside(h.pal)
				var img: Image = h.cv.img
				var at: Vector2i = Vector2i(left + h.cv.origin.x, y0 + ROW_H - GROUND + h.cv.origin.y)
				sheet.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), at)
				names.append("%s[%s]" % [String(h.s()["kind"]), h.signature() if _signatures else h.look_line()])
				x += (fp.y - fp.x + GAP) * 16
				h.free()
			listing.append("%s %d: %s" % [biome, int(seed_value), " | ".join(names)])
			row += 1
	if _scale > 1:
		sheet.resize(sheet.get_width() * _scale, sheet.get_height() * _scale, Image.INTERPOLATE_NEAREST)
	var err: int = sheet.save_png(ProjectSettings.globalize_path(_out))
	for line in listing:
		print(line)
	print("house_gallery: %s (%d), %d×%d" % [_out, err, sheet.get_width(), sheet.get_height()])
	quit(0 if err == OK else 1)


## Дома улицы мира seed_value — теми же бросками, что World._place_street.
func _street(house_script: GDScript, street: Array, span: int, consts: Dictionary, seed_value: int) -> Array:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = seed_value ^ int(consts["VILLAGE_SALT"])
	var n: int = street.size()
	var lot_min: int = int(consts["VILLAGE_LOT_MIN"])
	var lot_max: int = int(consts["VILLAGE_LOT_MAX"])
	var lots: Array[int] = []
	for i in n:
		lots.append(lot_min)
	var pool: int = span - (n - 1) - lot_min * n
	var guard: int = 0
	while pool > 0 and guard < 200:
		guard += 1
		var k: int = r.randi_range(0, n - 1)
		if lots[k] < lot_max:
			lots[k] += 1
			pool -= 1
	var houses: Array = []
	for i in n:
		var h = house_script.new()
		h.style = int(street[i])
		h.generate(r.randi(), lots[i])
		houses.append(h)
	return houses


static func _sky_color(biome: String) -> Color:
	return {"snow": Color("#BFD4E6"), "mountains": Color("#A9C2DC"), "hell": Color("#8A4A3A"),
			"mushroom": Color("#B8A8D8"), "city": Color("#E8D2B4")}.get(biome, Color("#EBD3C8"))


static func _ground_color(biome: String) -> Color:
	return {"snow": Color("#DDE6EE"), "mountains": Color("#B89A84"), "hell": Color("#7A3A3E"),
			"mushroom": Color("#8A6AB0"), "city": Color("#C9A583")}.get(biome, Color("#C4937A"))
