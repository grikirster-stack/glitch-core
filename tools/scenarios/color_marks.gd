extends ScenarioBase
## Знаки цвета на лучах (доступность, docs/adr/0030-color-marks.md, ColorMarks).
##
## Знаки: у основ разная форма (черта, палочка, четыре точки), знак смеси — сумма знаков основ,
## все семь разные, штрихи — внутри бусины. Настройка «Знаки цвета на лучах» пишется в профиль
## и читается из него. Бусины: по сетке мира через ColorMarks.STEP клеток вдоль хода луча,
## короткий отрезок — бусина в середине, на перекрёстке — нет, без повторов. На настоящем луче
## горелки: настройка включена — полоса рисует бусины цвета луча; выключена — только линию.
## Лампа и защёлка (#1399): горит лампа — знак её цвета, включена защёлка — знак в окошке; без
## настройки, без луча, выключенная и значок в рюкзаке — без знака; узел знака — над лучом.


func run() -> void:
	player.invuln = 1.0e9
	var was_on: bool = ColorMarks.enabled()
	_glyphs()
	_setting()
	_beads()
	await _world_beam()
	await _logic_marks()
	ColorMarks.set_on(was_on)
	finish()


## Семь знаков: формы основ, сумма для смесей, все разные, в рамке подложки.
func _glyphs() -> void:
	var red: Dictionary = ColorMarks.glyph(Beams.R)
	var green: Dictionary = ColorMarks.glyph(Beams.G)
	var blue: Dictionary = ColorMarks.glyph(Beams.B)
	var line_ok: bool = not red.is_empty()
	for c in red:
		line_ok = line_ok and (c.y == 3 or c.y == 4)
	var stick_ok: bool = not green.is_empty()
	for c in green:
		stick_ok = stick_ok and (c.x == 3 or c.x == 4)
	ok("красный — черта, зелёный — палочка, синий — четыре точки по углам, середина пустая",
			line_ok and stick_ok and red.size() == 12 and green.size() == 12 and blue.size() == 16
			and not blue.has(Vector2i(3, 3)) and blue.has(Vector2i(1, 1)) and blue.has(Vector2i(6, 6)),
			"черта %d, палочка %d, точки %d" % [red.size(), green.size(), blue.size()])
	ok("белый — полный квадрат 6×6", ColorMarks.glyph(Beams.W).size() == 36, "%d" % ColorMarks.glyph(Beams.W).size())
	var sums_ok: bool = true
	for mask in [Beams.Y, Beams.M, Beams.C, Beams.W]:
		var want: Dictionary = {}
		for base in [Beams.R, Beams.G, Beams.B]:
			if mask & base:
				want.merge(ColorMarks.glyph(base))
		sums_ok = sums_ok and _same(ColorMarks.glyph(mask), want)
	ok("знак смеси — сумма знаков её основ (жёлтый «+», пурпурный «H», голубой «I»)", sums_ok)
	var seen: Array = []
	var inside: bool = true
	for mask in range(1, 8):
		var keys: Array = ColorMarks.glyph(mask).keys()
		keys.sort()
		if not seen.has(keys):
			seen.append(keys)
		for c in keys:
			inside = inside and c.x >= 1 and c.y >= 1 and c.x <= ColorMarks.SIZE - 2 and c.y <= ColorMarks.SIZE - 2
	ok("все семь знаков разные", seen.size() == 7, "%d" % seen.size())
	ok("штрихи внутри бусины: по краю — 1 px подложки", inside)
	var atlas: ImageTexture = ColorMarks.atlas()
	var img: Image = atlas.get_image() if atlas != null else null
	ok("атлас бусин 56×8: подложка тёмная, штрих белый",
			img != null and img.get_width() == ColorMarks.SIZE * 7 and img.get_height() == ColorMarks.SIZE
			and _near(img.get_pixel(0, 0), ColorMarks.BG)
			and _near(img.get_pixel(2, 3), Color.WHITE)
			and _near(img.get_pixel(ColorMarks.SIZE + 3, 3), Color.WHITE),
			"%s" % (str(img.get_size()) if img != null else "нет"))


## Цвета совпадают с точностью до восьми бит канала.
static func _near(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01 and absf(a.a - b.a) < 0.01


static func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k):
			return false
	return true


## Настройка в профиле: нет поля — «нет»; записали — читается; битое — «нет». Номер настройки
## растёт при смене и стоит на месте, когда ничего не поменялось.
func _setting() -> void:
	var path: String = TestEnv.file("user://scenario_color_marks.cfg")
	DirAccess.remove_absolute(path)
	var empty: bool = Profile.read_color_marks(path)
	Profile.write_color_marks(true, path)
	var on: bool = Profile.read_color_marks(path)
	Profile.write_color_marks(false, path)
	var off: bool = Profile.read_color_marks(path)
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(path)
	cfg.set_value("access", "color_marks", "да")
	cfg.save(path)
	var broken: bool = Profile.read_color_marks(path)
	DirAccess.remove_absolute(path)
	ok("«Знаки цвета на лучах» в профиле: нет поля — нет, да — да, нет — нет, битое — нет",
			not empty and on and not off and not broken)
	ColorMarks.set_on(false)
	var rev0: int = ColorMarks.rev
	ColorMarks.set_on(true)
	var rev1: int = ColorMarks.rev
	ColorMarks.set_on(true)
	ok("включили — знаки включены, номер настройки вырос; то же ещё раз — не растёт",
			ColorMarks.enabled() and rev1 == rev0 + 1 and ColorMarks.rev == rev1, "%d → %d → %d" % [rev0, rev1, ColorMarks.rev])


## Расстановка бусин на отрезках без мира: сетка, середина короткого, перекрёсток, повтор.
func _beads() -> void:
	var step: int = ColorMarks.STEP
	var row: Dictionary = _seg(Vector2i(10, 5), 0, Beams.R, 12)
	var cells: Dictionary = _cells([row])
	ok("вдоль строки — бусины по сетке мира через %d клеток" % step,
			_at(ColorMarks.beads([row], cells)) == [Vector2i(15, 5), Vector2i(20, 5)],
			str(_at(ColorMarks.beads([row], cells))))
	var column: Dictionary = _seg(Vector2i(7, 2), 1, Beams.G, 9)
	ok("вдоль столбца — по y", _at(ColorMarks.beads([column], _cells([column]))) == [Vector2i(7, 5), Vector2i(7, 10)],
			str(_at(ColorMarks.beads([column], _cells([column])))))
	var back: Dictionary = _seg(Vector2i(20, 3), 2, Beams.M, 7)
	ok("луч влево — та же сетка", _at(ColorMarks.beads([back], _cells([back]))) == [Vector2i(15, 3)],
			str(_at(ColorMarks.beads([back], _cells([back])))))
	var diagonal: Dictionary = _seg(Vector2i(0, 0), 4, Beams.C, 10)
	ok("по диагонали — по x", _at(ColorMarks.beads([diagonal], _cells([diagonal]))) == [Vector2i(5, 5), Vector2i(10, 10)],
			str(_at(ColorMarks.beads([diagonal], _cells([diagonal])))))
	var short: Dictionary = _seg(Vector2i(11, 8), 0, Beams.B, 3)
	ok("короткий отрезок без клетки сетки — бусина в середине",
			_at(ColorMarks.beads([short], _cells([short]))) == [Vector2i(13, 8)],
			str(_at(ColorMarks.beads([short], _cells([short])))))
	# Зелёный сверху вниз через (15, 5): его клетка сетки — перекрёсток, бусина уходит в середину
	# свободных клеток отрезка.
	var cross: Dictionary = _seg(Vector2i(15, 0), 1, Beams.G, 9)
	var both: Array = [row, cross]
	var crossed: Array = ColorMarks.beads(both, _cells(both))
	ok("на перекрёстке красного и зелёного (клетка жёлтая) бусины нет; у зелёного — в середине свободных",
			_at(crossed) == [Vector2i(20, 5), Vector2i(15, 4)], str(_at(crossed)))
	var twice: Array = ColorMarks.beads([row, row], _cells([row]))
	ok("два одинаковых отрезка — бусины без повторов", _at(twice) == [Vector2i(15, 5), Vector2i(20, 5)], str(_at(twice)))
	var colors_ok: bool = true
	for b in crossed:
		colors_ok = colors_ok and int(b["mask"]) == (Beams.R if int(b["cell"].y) == 5 else Beams.G)
	ok("у бусины цвет своего отрезка", colors_ok)


func _seg(from: Vector2i, dir: int, color: int, air: int) -> Dictionary:
	return {"from": from, "to": from + Beams.DIR[dir] * air, "dir": dir, "color": color, "air": air}


## Клетки луча, как у Beams: маска — ИЛИ всех отрезков в клетке.
func _cells(segs: Array) -> Dictionary:
	var out: Dictionary = {}
	for s in segs:
		var step: Vector2i = Beams.DIR[int(s["dir"])]
		for k in range(1, int(s["air"]) + 1):
			var c: Vector2i = s["from"] + step * k
			out[c] = int(out.get(c, 0)) | int(s["color"])
	return out


func _at(beads: Array) -> Array:
	var out: Array = []
	for b in beads:
		out.append(b["cell"])
	return out


## Настоящий луч: горелка бьёт красным вправо, герой рядом (полоса рисуется в кадре камеры).
func _world_beam() -> void:
	var fx: WorldFX = UI.world_fx
	var floor_y: int = stand_in_corridor(2)
	await wait(0.3)
	var origin: Vector2i = Vector2i(World.beacon_cell.x + 4, floor_y - 1)
	for x in range(origin.x - 1, origin.x + 28):
		for y in range(origin.y - 2, origin.y + 3):
			if World.in_bounds(x, y):
				World.set_tile(x, y, IDs.T.AIR)
	var burner: Burner = put_burner(origin, IDs.I.COAL, 0)
	World.beams.note_machines()
	if fx == null or burner == null:
		ok("горелка и WorldFX есть", false)
		return
	player.global_position = World.cell_to_world(origin + Vector2i(6, -1))
	player.vel = Vector2.ZERO
	if player.camera != null:
		player.camera.reset_smoothing()
	ColorMarks.set_on(true)
	World.beams.rebuild()
	await wait(0.3)
	var want: Array = ColorMarks.beads(World.beams.segments, World.beams.cells)
	var mine: Array = []
	for b in want:
		var c: Vector2i = b["cell"]
		if c.y == origin.y and c.x > origin.x and c.x <= origin.x + 24:
			mine.append(b)
	var grid_ok: bool = not mine.is_empty()
	for b in mine:
		grid_ok = grid_ok and int(b["mask"]) == Beams.R and posmod(int(b["cell"].x), ColorMarks.STEP) == 0
	ok("на красном луче горелки — красные бусины по сетке", grid_ok and mine.size() >= 4, "%d бусин" % mine.size())
	ok("полоса рисует бусины поверх линии", fx.beads_painted > 0 and fx.beam_painted > 0,
			"бусин %d, отрезков %d" % [fx.beads_painted, fx.beam_painted])
	# Стена на 8-й клетке: луч короче — бусины только до неё.
	var wall: Vector2i = origin + Vector2i(8, 0)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	World.beams.rebuild()
	await wait(0.2)
	var far: int = 0
	for b in fx._beads:
		var c: Vector2i = b["cell"]
		if c.y == origin.y and c.x > wall.x and c.x <= origin.x + 24:
			far += 1
	ok("стена укоротила луч — за ней бусин нет", far == 0, "%d" % far)
	World.set_tile(wall.x, wall.y, IDs.T.AIR)
	World.beams.rebuild()
	ColorMarks.set_on(false)
	await wait(0.2)
	ok("настройка выключена — полоса рисует линию без бусин", fx.beads_painted == 0 and fx.beam_painted > 0,
			"бусин %d, отрезков %d" % [fx.beads_painted, fx.beam_painted])
	drop_machine(burner)
	World.beams.rebuild()


## Лампа и защёлка (#1399): цвет на них — выход схемы, и знак у них тот же, что у луча.
func _logic_marks() -> void:
	var floor_y: int = stand_in_corridor(2)
	await wait(0.2)
	var origin: Vector2i = Vector2i(World.beacon_cell.x + 4, floor_y - 1)
	for x in range(origin.x - 1, origin.x + 10):
		for y in range(origin.y - 2, origin.y + 3):
			if World.in_bounds(x, y):
				World.set_tile(x, y, IDs.T.AIR)
	var burner: Burner = put_burner(origin, IDs.I.COAL, 0)
	var lamp: SignalLamp = put_machine("SignalLamp", origin + Vector2i(5, 0), 0) as SignalLamp
	World.beams.note_machines()
	if burner == null or lamp == null:
		ok("горелка и лампа стоят", false)
		return
	ColorMarks.set_on(true)
	World.beams.rebuild()
	await wait(0.3)
	var node: Node2D = lamp.get("_mark") as Node2D
	ok("горелка бьёт в лампу красным — на лампе знак красного «−», узел знака над лучом",
			lamp.lit_color == Beams.R and lamp.mark_mask() == Beams.R and node != null and node.z_index > 20
			and not node.z_as_relative, "цвет %d, знак %d" % [lamp.lit_color, lamp.mark_mask()])
	ColorMarks.set_on(false)
	ok("настройка выключена — лампа горит без знака", lamp.lit_color == Beams.R and lamp.mark_mask() == 0)
	ColorMarks.set_on(true)
	drop_machine(burner)
	World.beams.rebuild()
	await wait(0.3)
	ok("луча нет — лампа тёмная и без знака", lamp.lit_color == 0 and lamp.mark_mask() == 0)
	var icon: SignalLamp = SignalLamp.new()
	icon.set_meta("icon", true)
	icon.lit_color = Beams.G
	ok("значок лампы в рюкзаке — без знака", icon.mark_mask() == 0)
	icon.free()
	drop_machine(lamp)
	var latch: BeamLatch = put_machine("Latch", origin + Vector2i(3, 0), 0) as BeamLatch
	if latch == null:
		ok("защёлка стоит", false)
		return
	latch.set_state(true, Beams.Y, 0)
	ok("защёлка включена жёлтым — в окошке знак «+» (красный и зелёный вместе)", latch.mark_mask() == Beams.Y,
			"знак %d" % latch.mark_mask())
	latch.set_state(false, Beams.Y, 0)
	ok("защёлка выключена — знака нет", latch.mark_mask() == 0)
	ColorMarks.set_on(false)
	drop_machine(latch)
	World.beams.rebuild()
