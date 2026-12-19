class_name PixelFlora
extends RefCounted
## Пиксель-арт флоры Мурры по референсам детей (ноябрь 2026): пышная розовая сакура
## с ветками сквозь крону и ковром лепестков, круглое зелёное дерево с тёмно-бирюзовым
## низом, осеннее дерево в жёлто-оранжево-красном, сакура на ветру, цветочный куст с
## розовыми цветочками, лианы с апельсинами и с цветами.
##
## Крона — «облако» из шариков-клубов: каждый клуб освещён сверху слева (светлая
## макушка, тёмный низ справа), стыки клубов темнее, низ кроны — самый тёмный тон,
## край — неровный блоками 2×2. Цвета — 6 тонов палитры, без сглаживания: 1 пиксель
## картинки = 1 px мира, как у тайлов. Картинки печём один раз на вид и держим в кэше.
##
## Координаты: (0, 0) — земля под стволом; body — ствол, корни, ковёр лепестков;
## crown — крона с ветками (качается отдельно, когда трясут дерево).

## Тона кроны: от блика к самому тёмному низу.
const PAL: Dictionary = {
	"sakura": ["#FFE6F0", "#FCC6DC", "#F6A2C6", "#EA7FAE", "#D45E95", "#AE4479"],
	"green": ["#C4E066", "#8FC94E", "#5BAE4A", "#378F52", "#2A6C55", "#1E4C44"],
	"autumn": ["#FFE88E", "#FFC84A", "#FCA23A", "#F27A34", "#D9543F", "#A63A4A"],
	"bush": ["#7CC25A", "#5BAA48", "#3F8F3A", "#2E7A30", "#226626", "#18501E"],
	# Биом «Снег»: ёлочка (хвоя) и снег на лапах — его тона и для падающих снежинок.
	"spruce": ["#7FBF8A", "#4E9E6A", "#2F8058", "#226A4C", "#18553E", "#103E2E"],
	"snowcap": ["#FFFFFF", "#F2F6FB", "#E2ECF6", "#C9D6E6", "#A9C6E8", "#8EAFD6"],
	# Ёлочный лес (#1245): ели темнее снежной ёлочки и без снега — густая хвоя в тени.
	"fir": ["#6FAE7E", "#46905E", "#2F744C", "#225E40", "#174A34", "#0E3426"],
	# Биом «Грибной лес»: шляпки гигантских грибов — мухомор, сиреневый и янтарный.
	"mush_red": ["#FFB09A", "#F47A62", "#E0483E", "#C23A36", "#A8302E", "#7E2228"],
	"mush_violet": ["#E6C8FF", "#C6A8F0", "#A880E0", "#8C62C8", "#6E48A8", "#523486"],
	"mush_amber": ["#FFE6A0", "#FFC860", "#F2A03A", "#D8802E", "#B05E26", "#84421E"],
	# Каучуковое дерево (docs/rubber.md): нефритовая глянцевая листва — не спутать с яблоней.
	"rubber": ["#C6EDC8", "#86D2A0", "#4AAE80", "#2C8A6C", "#1E685A", "#144A46"],
	# Ножка гриба: блик, середина, тень, край.
	"stalk": ["#FFF8EC", "#F2E6D0", "#D8C8AE", "#AE9C84", "#86765F", "#5E5244"],
}
## Пятна на шляпке: белые у мухомора (Color.WHITE — ночью светятся, Emission),
## бирюзовые m_glow у сиреневого (тоже светятся), кремовые у янтарного (не светятся).
const MUSH_SPOTS: Dictionary = {
	"mush_red": "#FFFFFF", "mush_violet": "#7FE6D2", "mush_amber": "#FFF4D8",
}
## Кора: блик, середина, тень, край.
const BARK: Dictionary = {
	"sakura": ["#A0644E", "#7E4636", "#5E3029", "#3E1F1E"],
	"green": ["#B07650", "#86522F", "#633820", "#3E2418"],
	"autumn": ["#8E4452", "#70343F", "#56262F", "#3A1820"],
	"wind": ["#6A4A44", "#4E3430", "#3A2622", "#261816"],
	# Каучуковое дерево: светлая гладкая кора.
	"rubber": ["#DDD5C6", "#B9AF9E", "#93897A", "#5E574E"],
	# Ель Ёлочного леса: серо-бурая кора.
	"fir": ["#8A6A56", "#664C3E", "#4A362E", "#2E2220"],
}
const W: int = 104
const H: int = 116
const GY: int = 112
const CX: int = 52
## Сколько нижних строк картинки ствола занимает ковёр лепестков (строки GY, GY − 1, …):
## растение рисует их только над землёй (Plant._draw_body).
const CARPET_ROWS: int = 3
## Каучуковое дерево: на какой высоте над землёй нижняя точка надреза и край плошки, px.
## Сок между ними и в плошке рисует растение (Plant._latex_fruit) — сколько его натекло.
const RUBBER_CUT_Y: int = 31
const RUBBER_CUP_Y: int = 17

static var _cache: Dictionary = {}
## Картинок деревьев с ДНК в кэше не больше стольких (вид × ДНК): самая давняя уходит. На
## дерево — две картинки 104 × 116 px; игроков и нашивок в мире обычно несколько.
const DNA_CACHE: int = 48
static var _dna_keys: Array[String] = []


## Печь картинки можно только с рендером (в headless — тесты и сервер — нет).
static func can_bake() -> bool:
	return PixelCanvas.can_draw()


## Хэш клетки в 0..1 (свой поток s): фактура, неровный край, лепестки.
static func h(x: int, y: int, s: int) -> float:
	var n: int = (x * 374761393 + y * 668265263 + s * 982451653 + 1013904223) & 0xFFFFFFFF
	n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
	n = n ^ (n >> 16)
	return float(n & 65535) / 65535.0


static func _cols(a: Array) -> PackedColorArray:
	var out: PackedColorArray = PackedColorArray()
	for c in a:
		out.append(Color(String(c)))
	return out


## Дерево вида v: sakura, sakura_wind, apple, apple_autumn. Итог: body, crown
## (ImageTexture), at — левый верхний угол картинок, crown_c — середина кроны,
## fruit_y — где висят плоды (от середины кроны), pal — тона кроны (для лепестков).
##
## dna — ДНК посадившего (Dna, 0 — обычное дерево вида): листва — в тонах главного цвета
## нашивки, в кроне цветки второго и третьего цвета, у корней — ковёр из них же; крона
## пышнее или скромнее, шире или выше, клонится вбок и с просветами — по генам. У такого
## дерева в итоге ещё petals — чем оно осыпается (Dna.petals). Картинка — одна на вид и
## ДНК; деревьев с разной ДНК в мире немного, но кэш ограничен (DNA_CACHE).
static func tree(v: String, dna: int = 0) -> Dictionary:
	var key: String = v if dna == Dna.NONE else "%s|%d" % [v, dna]
	if _cache.has(key):
		return _cache[key]
	var body: Image = Image.create_empty(W, H, false, Image.FORMAT_RGBA8)
	var crown: Image = Image.create_empty(W, H, false, Image.FORMAT_RGBA8)
	var with_dna: bool = dna != Dna.NONE
	var bloom: PackedColorArray = Dna.bloom(dna) if with_dna else PackedColorArray()
	var lean_x: float = Dna.lean_px(dna) if with_dna else 0.0
	var more_holes: float = Dna.holes(dna) if with_dna else 0.0
	var d: Dictionary = {}
	match v:
		"sakura_wind":
			var bark: PackedColorArray = _bark(dna, "wind")
			var th: int = 46
			var lean: float = 10.0 + lean_x
			for yy in th:
				var t: float = float(yy) / float(th - 1)
				var xc: float = float(CX - 6) + lean * t * t + 1.5 * sin(PI * t * 2.0)
				var w: float = 7.0 - 3.0 * t + (2.5 * float(3 - yy) if yy < 3 else 0.0)
				_bark_row(body, xc, w, GY - yy, bark)
			var tx: int = CX - 6 + int(lean)
			var ty: int = GY - th
			var br: Array = [[tx, ty + 4, tx - 14, ty - 10, 2], [tx, ty + 4, tx + 20, ty - 8, 2],
					[tx, ty + 2, tx + 4, ty - 16, 2]]
			var fit: Array = _crown_fit(dna, Vector2(tx + 4, ty - 14), Vector2(40, 20))
			_canopy(crown, fit[0], fit[1], _leaf(dna, "sakura"), 9,
					{"holes": 0.02 + more_holes, "branches": br, "bark": bark, "wind": 1.0, "scatter": 0.04})
			d = {"crown_c": Vector2(fit[0]) - Vector2(CX, GY), "pal": "sakura", "fruit_y": 12.0}
		"spruce":
			# Ёлочка снежного мира: четыре яруса хвои, на каждом — снежная шапка.
			var bark5: PackedColorArray = _bark(dna, "green")
			_trunk(body, 20, 5.0, 4.0, bark5, 0.0, 1)
			_spruce(crown, _leaf(dna, "spruce"), _cols(PAL["snowcap"]))
			if with_dna:
				_ornaments(crown, bloom)   # у ёлочки с ДНК вместо цветков — шарики
			d = {"crown_c": Vector2(0, -58), "pal": "snowcap", "fruit_y": 22.0}
		"fir", "fir_tall", "fir_low":
			# Ель Ёлочного леса (#1245): ярусы хвои без снега, лапы свисают по краям, макушка —
			# острый шпиль. Три стати, чтобы частокол не был забором из одинаковых ёлок.
			var shape: Array = FIR_SHAPES[v]
			var bark7: PackedColorArray = _bark(dna, "fir")
			_trunk(body, int(shape[0]) + 10, 6.0, 4.0, bark7, 0.0, 2)
			var top: int = _fir(crown, _leaf(dna, "fir"), shape)
			if with_dna:
				_ornaments(crown, bloom)
			var crown_h: int = GY - top
			d = {"crown_c": Vector2(0, -crown_h * 0.55), "pal": "fir", "fruit_y": float(crown_h) * 0.55 - float(shape[0]) - 18.0}
		"mushroom_red", "mushroom_violet", "mushroom_amber":
			# Гигантский гриб грибного леса: ножка с юбочкой, шляпка-купол с пятнами.
			var key2: String = "mush_" + v.get_slice("_", 1)
			var hgt: int = {"mushroom_red": 62, "mushroom_violet": 72, "mushroom_amber": 54}[v]
			var rx: int = {"mushroom_red": 42, "mushroom_violet": 34, "mushroom_amber": 46}[v]
			var spot: Color = Color(String(MUSH_SPOTS[key2]))
			if with_dna:
				rx = clampi(roundi(float(rx) * Dna.crown_scale(dna).x), 26, CX - 5)
				spot = bloom[0]
			_mush_stalk(body, hgt, _cols(PAL["stalk"]))
			_mush_cap(crown, GY - hgt, rx, _leaf(dna, key2), spot, v.length())
			d = {"crown_c": Vector2(0, -hgt - 10), "pal": key2, "fruit_y": float(hgt + 10)}
		"rubber":
			# Каучуковое дерево: высокий прямой светлый ствол с надрезами «ёлочкой» и плошкой,
			# крона — выше и площе яблоневой, нефритовая.
			var bark6: PackedColorArray = _bark(dna, "rubber")
			var th6: int = 66
			_trunk(body, th6, 10.0, 6.0, bark6, 0.0, 2)
			_rubber_tap(body, bark6)
			var ty6: int = GY - th6
			var br6: Array = [[CX, ty6 + 6, CX - 22, ty6 - 10, 2], [CX, ty6 + 6, CX + 22, ty6 - 8, 2],
					[CX, ty6 + 4, CX - 2, ty6 - 22, 2]]
			var fit6: Array = _crown_fit(dna, Vector2(CX, GY - 80), Vector2(36, 19))
			_canopy(crown, fit6[0], fit6[1], _leaf(dna, "rubber"), 13,
					{"branches": br6, "bark": bark6, "holes": 0.02 + more_holes})
			d = {"crown_c": Vector2(fit6[0]) - Vector2(CX, GY), "pal": "rubber", "fruit_y": 0.0}
		"apple":
			var bark2: PackedColorArray = _bark(dna, "green")
			_trunk(body, 50, 6.0, 5.0, bark2, lean_x * 0.5, 2)
			var fit2: Array = _crown_fit(dna, Vector2(CX, GY - 64), Vector2(30, 26))
			_canopy(crown, fit2[0], fit2[1], _leaf(dna, "green"), 5, {"holes": more_holes} if with_dna else {})
			d = {"crown_c": Vector2(fit2[0]) - Vector2(CX, GY), "pal": "green", "fruit_y": 4.0}
		"apple_autumn":
			var bark3: PackedColorArray = _bark(dna, "autumn")
			var th3: int = 44
			_trunk(body, th3, 8.0, 5.0, bark3, -1.5 + lean_x * 0.5, 3)
			var ty3: int = GY - th3
			var br3: Array = [[CX, ty3 + 6, CX - 28, ty3 - 6, 3], [CX, ty3 + 6, CX + 28, ty3 - 8, 3],
					[CX, ty3 + 2, CX - 4, ty3 - 20, 2], [CX, ty3 + 4, CX + 14, ty3 - 18, 2]]
			var fit3: Array = _crown_fit(dna, Vector2(CX, GY - 60), Vector2(46, 24))
			_canopy(crown, fit3[0], fit3[1], _leaf(dna, "autumn"), 5,
					{"holes": 0.03 + more_holes, "branches": br3, "bark": bark3, "scatter": 0.06})
			if not with_dna:
				_carpet(body, 44, _cols(PAL["autumn"]), 7, 0.8)
			d = {"crown_c": Vector2(fit3[0]) - Vector2(CX, GY), "pal": "autumn", "fruit_y": 8.0}
		_:
			var bark4: PackedColorArray = _bark(dna, "sakura")
			var th4: int = 50
			_trunk(body, th4, 9.0, 5.0, bark4, 2.0 + lean_x * 0.5, 4)
			var ty4: int = GY - th4
			var br4: Array = [[CX + 2, ty4 + 6, CX - 24, ty4 - 8, 3], [CX + 2, ty4 + 6, CX + 24, ty4 - 6, 3],
					[CX + 1, ty4 + 4, CX - 8, ty4 - 22, 2], [CX + 2, ty4 + 4, CX + 12, ty4 - 20, 2]]
			var fit4: Array = _crown_fit(dna, Vector2(CX, GY - 66), Vector2(44, 26))
			_canopy(crown, fit4[0], fit4[1], _leaf(dna, "sakura"), 5,
					{"branches": br4, "bark": bark4, "scatter": 0.05, "holes": 0.02 + more_holes})
			if not with_dna:
				_carpet(body, 40, _cols(PAL["sakura"]), 5, 0.7)
			d = {"crown_c": Vector2(fit4[0]) - Vector2(CX, GY), "pal": "sakura", "fruit_y": 14.0}
	if with_dna:
		var fall: PackedColorArray = Dna.petals(dna)
		d["petals"] = fall
		if v != "spruce" and not v.begins_with("fir") and not v.begins_with("mushroom"):
			_blossoms(crown, bloom, dna, Dna.bloom_density(dna))
			# Ковёр у корней — то, чем дерево осыпается: _carpet берёт тона с первого по четвёртый.
			_carpet(body, 38, PackedColorArray([fall[0], fall[0], fall[3], fall[4], fall[5]]), 5, 0.6)
	d["body"] = ImageTexture.create_from_image(body)
	d["crown"] = ImageTexture.create_from_image(crown)
	d["at"] = Vector2(-CX, -GY)
	if with_dna:
		_dna_keys.append(key)
		while _dna_keys.size() > DNA_CACHE:
			_cache.erase(_dna_keys.pop_front())
	_cache[key] = d
	return d


## Тона листвы: у дерева с ДНК — из её главного цвета, иначе — палитра вида.
static func _leaf(dna: int, pal_name: String) -> PackedColorArray:
	return Dna.leaf(dna) if dna != Dna.NONE else _cols(PAL[pal_name])


## Кора дерева: тона вида name, у дерева с геном окраса — тронутые шерстью посадившего (Dna.bark).
static func _bark(dna: int, name: String) -> PackedColorArray:
	return Dna.bark(dna, _cols(BARK[name]))


## Крона дерева с ДНК: [середина, полуоси]. Полуоси — по генам (Dna.crown_scale), но в
## пределах картинки; низ кроны остаётся там же, где у обычного дерева, — на стволе: крона
## растёт и убывает сверху. Середина сдвинута вбок туда же, куда клонится ствол. Без ДНК —
## как задано.
static func _crown_fit(dna: int, c: Vector2, r: Vector2) -> Array:
	if dna == Dna.NONE:
		return [c, r]
	var s: Vector2 = Dna.crown_scale(dna)
	var bottom: float = c.y + r.y * 0.95
	var x: float = clampf(c.x + Dna.lean_px(dna), float(CX) - 8.0, float(CX) + 8.0)
	var rx: float = minf(r.x * s.x, minf(x, float(W) - x) - 5.0)
	var ry: float = minf(r.y * s.y, (bottom - 2.0) / 2.05)
	return [Vector2(x, roundf(bottom - ry * 0.95)), Vector2(rx, ry)]


## Цветки в кроне дерева с ДНК: «плюсики» 3×3 второго и третьего цвета нашивки (bloom —
## Dna.bloom: светлый и свой тон каждого) там, где листва, по сетке 7×7 со сдвигом; dens —
## какая доля мест сетки занята.
static func _blossoms(img: Image, bloom: PackedColorArray, seed: int, dens: float) -> void:
	var iw: int = img.get_width()
	var ih: int = img.get_height()
	for gy in range(0, ih / 7):
		for gx in range(0, iw / 7):
			if h(gx, gy, seed) > dens:
				continue
			var x: int = gx * 7 + 2 + int(h(gx, gy, seed + 1) * 3.0)
			var y: int = gy * 7 + 2 + int(h(gx, gy, seed + 2) * 3.0)
			if x < 1 or y < 1 or x >= iw - 1 or y >= ih - 1:
				continue
			# Цветок целиком на листве: все пять его точек и по соседу с каждой стороны.
			var on_leaf: bool = true
			for o in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1),
					Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
				if img.get_pixel(x + o.x, y + o.y).a < 0.5:
					on_leaf = false
					break
			if not on_leaf:
				continue
			var k: int = 2 if h(gx, gy, seed + 3) < 0.4 else 0
			img.set_pixel(x, y, bloom[k])
			for o in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				img.set_pixel(x + o.x, y + o.y, bloom[k + 1])


## Шарики на ёлочке с ДНК: по три на ярус (на макушке — один), второго и третьего цвета
## нашивки, с бликом. Висят на хвое, не на снегу.
static func _ornaments(img: Image, bloom: PackedColorArray) -> void:
	var tiers: int = 4
	for k in tiers:
		var half: float = (30.0 - float(k) * 6.5) * 0.62
		var y: int = GY - 16 - k * 17 - 8
		var spots: Array = [-0.62, 0.0, 0.62] if k < tiers - 1 else [0.0]
		for j in spots.size():
			var x: int = CX + roundi(float(spots[j]) * half)
			var tone: int = 2 if (k + j) % 2 == 1 else 0
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					img.set_pixel(x + ox, y + oy + (j % 2), bloom[tone + 1])
			img.set_pixel(x - 1, y - 1 + (j % 2), bloom[tone])
			img.set_pixel(x, y - 1 + (j % 2), bloom[tone])


## Подсочка каучукового дерева: два надреза «ёлочкой» (нижний — свежий, тёмный, верхний —
## старый шрам), желобок от нижнего к плошке и сама плошка на стволе.
static func _rubber_tap(img: Image, bark: PackedColorArray) -> void:
	# Ствол в ширину чётный: его середина — пара столбцов CX − 1 и CX.
	var fresh: Color = Color("#6A4636")
	for cut in [[RUBBER_CUT_Y, fresh], [RUBBER_CUT_Y + 13, bark[2]]]:
		var apex: int = GY - int(cut[0])
		for k in 4:
			for row in 2:
				img.set_pixel(CX - 1 - k, apex - k * 2 - row, cut[1])
				img.set_pixel(CX + k, apex - k * 2 - row, cut[1])
	for y in range(GY - RUBBER_CUT_Y + 1, GY - RUBBER_CUP_Y):
		img.set_pixel(CX, y, fresh)
	var bowl: Color = Color("#A9744A")
	var rim: Color = Color("#D6A86E")
	var edge: Color = Color("#5E3A26")
	for row in 7:
		var y2: int = GY - RUBBER_CUP_Y + row
		var half: int = [5, 5, 5, 4, 4, 3, 2][row]
		for x in range(CX - 1 - half, CX + half + 1):
			var c: Color = bowl
			if row == 0:
				c = rim
			elif x == CX - 1 - half or x == CX + half or row == 6:
				c = edge
			elif x <= CX - half + 1:
				c = bowl.lightened(0.2)
			elif x >= CX + half - 2:
				c = bowl.darkened(0.2)
			img.set_pixel(x, y2, c)


## Ярусы ёлочки: снизу широкий, к макушке уже; свет слева, тень справа; край —
## зубчиками 2 px; по верху каждого яруса — снег.
static func _spruce(img: Image, pal: PackedColorArray, snow: PackedColorArray) -> void:
	var s: Array = SPRUCE_SHAPE
	var tiers: int = int(s[1])
	for k in tiers:
		var base_y: int = GY - int(s[0]) - k * int(s[2])
		var half: float = float(s[4]) - float(k) * float(s[5])
		var hgt: int = int(s[3])
		for yy in hgt:
			var y: int = base_y - yy
			var t: float = float(yy) / float(hgt - 1)
			var w: float = half * (1.0 - t)
			# Зубчики края: каждые 2 строки край чуть шире.
			if (yy / 2) % 2 == 0:
				w += 1.5
			var x0: int = int(round(float(CX) - w))
			var x1: int = int(round(float(CX) + w))
			for x in range(x0, x1 + 1):
				if x < 0 or x >= W or y < 0 or y >= H:
					continue
				var u: float = (float(x) - float(CX - w)) / maxf(1.0, 2.0 * w)
				var tone: int = clampi(int(u * 3.2) + (2 if yy < 3 else 0), 0, 5)
				if h(x, y, k) < 0.08:
					tone = mini(tone + 1, 5)
				var c: Color = pal[tone]
				if x == x0 or x == x1:
					c = pal[5]
				img.set_pixel(x, y, c)
			# Снег на лапах: у нижнего края яруса — белые концы веток (по 40 % ширины с
			# каждой стороны), под ними голубая тень; на макушке — шапка.
			var paws: bool = yy >= 2 and yy <= 4
			var cap: bool = k == tiers - 1 and yy >= hgt - 7
			if paws or cap:
				for x in range(x0, x1 + 1):
					if x < 0 or x >= W or y < 0 or y >= H:
						continue
					if paws and absf(float(x - CX)) < w * 0.55:
						continue
					var sc: Color = snow[0] if yy != 2 or cap else snow[4]
					if h(x, y, 77) < 0.12:
						sc = snow[2]
					img.set_pixel(x, y, sc)
	# Звёздочка-макушка.
	var top_y: int = GY - int(s[0]) - (tiers - 1) * int(s[2]) - int(s[3])
	for p in [Vector2i(0, -2), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(0, 0)]:
		img.set_pixel(CX + p.x, top_y + p.y, Color("#FFD84A"))


## Стать елей Ёлочного леса: [видно ствола, px; ярусов; шаг ярусов; высота яруса;
## полуширина нижнего; на сколько уже каждый следующий]. Рамку нажатия (Plant.HIT) считает
## fir_box из тех же чисел.
const FIR_SHAPES: Dictionary = {
	"fir": [12, 5, 17, 24, 30.0, 5.0],
	"fir_tall": [10, 6, 15, 22, 26.0, 3.6],
	"fir_low": [14, 4, 17, 24, 34.0, 7.0],
}


## Стать снежной ёлочки (_spruce) в тех же числах, что FIR_SHAPES: ярусы с третьей клетки над
## землёй, четыре яруса, сужаются на 6,5 px.
const SPRUCE_SHAPE: Array = [16, 4, 17, 24, 30.0, 6.5]


## Ярусы ели вида v — ели Ёлочного леса или снежной ёлочки — от нижнего к верхнему: [где низ
## яруса — ступни того, кто на нём стоит, px от земли под стволом (вверх — меньше нуля);
## полуширина низа яруса, px]. Белка-герой (лесное зелье, ADR-029 § 21) стоит на них, как котик на
## уступе дома; числа — те же, что у картинок (_fir, _spruce). Пусто — у дерева ярусов нет.
static func fir_tiers(v: String) -> Array:
	var s: Array = FIR_SHAPES.get(v, SPRUCE_SHAPE if v == "spruce" else [])
	var out: Array = []
	if s.is_empty():
		return out
	for k in int(s[1]):
		out.append([-float(int(s[0]) + k * int(s[2])) - 1.0, float(s[4]) - float(k) * float(s[5])])
	return out


## Докуда белка-герой лезет по стволу ели вида v: ступни на середине верхнего яруса, у шпиля, px
## от земли под стволом (меньше нуля). 0 — по этому дереву не лазают.
static func fir_climb_top(v: String) -> float:
	var s: Array = FIR_SHAPES.get(v, SPRUCE_SHAPE if v == "spruce" else [])
	if s.is_empty():
		return 0.0
	return -float(int(s[0]) + (int(s[1]) - 1) * int(s[2])) - float(s[3]) * 0.5


## Рамка ели вида v от земли под стволом: ширина по самому широкому ярусу с зубцами и
## лапами, высота — до кончика шпиля (+1 px запаса).
static func fir_box(v: String) -> Rect2:
	var s: Array = FIR_SHAPES[v]
	var half: float = float(s[4]) + 4.0
	var top: int = int(s[0]) + (int(s[1]) - 1) * int(s[2]) + int(s[3]) + FIR_SPIRE + 1
	return Rect2(-half, -float(top), half * 2.0 + 1.0, float(top))


## Шпиль ели над верхним ярусом, px.
const FIR_SPIRE: int = 4


## Ярусы ели: каждый — треугольник хвои, свет слева сверху, низ яруса в тени следующего;
## край зубцами через две строки, концы нижней строки свисают на пиксель (лапы). Возвращает
## строку кончика шпиля.
static func _fir(img: Image, pal: PackedColorArray, s: Array) -> int:
	var trunk: int = int(s[0])
	var tiers: int = int(s[1])
	var step: int = int(s[2])
	var hgt: int = int(s[3])
	for k in tiers:
		var base_y: int = GY - trunk - k * step
		var half: float = float(s[4]) - float(k) * float(s[5])
		for yy in hgt:
			var y: int = base_y - yy
			var t: float = float(yy) / float(hgt - 1)
			var w: float = half * (1.0 - t)
			if (yy / 2) % 2 == 0:
				w += 1.5
			var x0: int = int(round(float(CX) - w))
			var x1: int = int(round(float(CX) + w))
			for x in range(x0, x1 + 1):
				if x < 0 or x >= W or y < 0 or y >= H:
					continue
				var u: float = (float(x) - float(CX - w)) / maxf(1.0, 2.0 * w)
				var tone: int = clampi(int(u * 3.4) + (2 if yy < 3 else 0), 0, 5)
				if h(x, y, 40 + k) < 0.1:
					tone = mini(tone + 1, 5)
				elif h(x, y, 50 + k) < 0.05:
					tone = maxi(tone - 1, 0)
				img.set_pixel(x, y, pal[5] if x == x0 or x == x1 else pal[tone])
			# Лапы: концы нижней строки яруса свисают на пиксель.
			if yy == 0:
				for x in [x0, x0 + 1, x0 + 2, x1 - 2, x1 - 1, x1]:
					if x >= 0 and x < W and y + 1 < H:
						img.set_pixel(x, y + 1, pal[5] if x == x0 or x == x1 else pal[4])
	var top_y: int = GY - trunk - (tiers - 1) * step - hgt
	for k in FIR_SPIRE:
		img.set_pixel(CX, top_y - k, pal[4] if k < FIR_SPIRE - 1 else pal[2])
		if k < 2:
			img.set_pixel(CX - 1, top_y - k, pal[5])
			img.set_pixel(CX + 1, top_y - k, pal[5])
	return top_y - FIR_SPIRE + 1


## Ножка гигантского гриба: снизу шире (12 px), к шляпке уже (8 px), свет слева;
## на двух третях — юбочка с подтёками, у земли — бугорок и корешки мицелия.
static func _mush_stalk(img: Image, hgt: int, st: PackedColorArray) -> void:
	for yy in hgt:
		var t: float = float(yy) / float(maxi(1, hgt - 1))
		var w: float = 6.5 - 2.5 * t + (3.0 * float(4 - yy) / 4.0 if yy < 4 else 0.0)
		var y: int = GY - yy
		var x0: int = int(round(float(CX) - w))
		var x1: int = int(round(float(CX) + w))
		for x in range(x0, x1 + 1):
			var u: float = float(x - x0) / maxf(1.0, float(x1 - x0))
			var tone: int = clampi(int(u * 3.5), 0, 3)
			if h(x, y, 21) < 0.07:
				tone = mini(tone + 1, 4)
			img.set_pixel(x, y, st[5] if x == x0 or x == x1 else st[tone])
	# Юбочка: волнистое кольцо шире ножки, с тенью снизу.
	var ry: int = GY - int(float(hgt) * 0.68)
	for x in range(CX - 9, CX + 10):
		var drop: int = 2 + (1 if (x + 1) % 4 == 0 else 0)
		for k in drop:
			img.set_pixel(x, ry + k, st[1] if k == 0 else st[2])
		img.set_pixel(x, ry + drop, st[4])
	img.set_pixel(CX - 10, ry + 1, st[5])
	img.set_pixel(CX + 10, ry + 1, st[5])
	# Корешки мицелия у земли.
	for k in [-12, -9, 9, 12]:
		img.set_pixel(CX + k, GY, Color("#9A72D0"))
		img.set_pixel(CX + k + (1 if k > 0 else -1), GY, Color("#C6A8F0"))


## Шляпка: купол-полуэллипс с центром основания (CX, base_y), полуширина rx; тон от
## блика слева сверху к тени справа; снизу пластинки; пятна — кружками 2–4 px.
static func _mush_cap(img: Image, base_y: int, rx: int, pal: PackedColorArray, spot: Color, s: int) -> void:
	var ry: float = float(rx) * 0.62
	for yy in range(0, int(ry) + 1):
		var y: int = base_y - yy
		var half: float = float(rx) * sqrt(maxf(0.0, 1.0 - pow(float(yy) / ry, 2.0)))
		var x0: int = int(round(float(CX) - half))
		var x1: int = int(round(float(CX) + half))
		for x in range(x0, x1 + 1):
			if x < 0 or x >= W or y < 0:
				continue
			# Свет слева сверху: тон по наклону к блику.
			var lx: float = (float(x - CX) + float(rx) * 0.35) / float(rx)
			var ly: float = float(yy) / ry
			var lit: float = clampf(0.55 - lx * 0.5 + ly * 0.45, 0.0, 1.0)
			var tone: int = clampi(5 - int(lit * 5.5), 0, 5)
			if h(x, y, 33 + s) < 0.06:
				tone = mini(tone + 1, 5)
			var c: Color = pal[tone]
			if x == x0 or x == x1 or yy == int(ry):
				c = pal[5]
			img.set_pixel(x, y, c)
	# Пластинки снизу: тёмная полоса 3 px с прожилками, уже шляпки.
	for yy in 3:
		var y2: int = base_y + 1 + yy
		var half2: float = float(rx) * (0.92 - 0.12 * float(yy))
		for x in range(int(round(CX - half2)), int(round(CX + half2)) + 1):
			var g: Color = Color("#E8D8C0") if (x % 3 != 0) else Color("#B8A68E")
			img.set_pixel(x, y2, g.darkened(0.12 * float(yy)))
	# Пятна.
	var n: int = 7 + rx / 10
	for k in n:
		var a: float = h(k, s, 91)
		var b: float = h(k, s, 92)
		var px: int = CX + int((a * 2.0 - 1.0) * float(rx) * 0.78)
		var dy: float = b * ry * 0.85 + 3.0
		var py: int = base_y - int(dy)
		# Только внутри купола (с отступом от края).
		var lim: float = float(rx) * sqrt(maxf(0.0, 1.0 - pow(dy / ry, 2.0))) - 3.0
		if absf(float(px - CX)) > lim:
			continue
		var r: int = 1 + int(h(k, s, 93) * 2.2)
		for oy in range(-r, r + 1):
			for ox in range(-r - 1, r + 2):
				if Vector2(float(ox) * 0.8, float(oy)).length() <= float(r) + 0.2:
					var qx: int = px + ox
					var qy: int = py + oy
					if qx >= 0 and qx < W and qy >= 0 and qy < base_y:
						img.set_pixel(qx, qy, spot)


## Цветочный куст (рисунок детей — зелёные плети с розовыми цветочками): кочка листвы.
## flowers — точки цветков от земли (их рисует Plant, сколько цветов сейчас).
static func bush() -> Dictionary:
	if _cache.has("bush"):
		return _cache["bush"]
	var img: Image = Image.create_empty(40, 28, false, Image.FORMAT_RGBA8)
	_canopy(img, Vector2(20, 15), Vector2(16, 10), _cols(PAL["bush"]), 3, {"puffs": 7})
	var d: Dictionary = {"crown": ImageTexture.create_from_image(img), "at": Vector2(-20, -25),
		"flowers": [Vector2(-9, -12), Vector2(5, -18), Vector2(10, -9), Vector2(-2, -6), Vector2(-5, -17), Vector2(1, -12)]}
	_cache["bush"] = d
	return d


## Цветочек с рисунка детей: розовый «плюсик» с персиковой серединкой (3×3).
static func draw_flower(ci: CanvasItem, p: Vector2, pink: Color = Color("#F7B6CF"),
		mid: Color = Color("#FFD39A")) -> void:
	p = p.round()
	ci.draw_rect(Rect2(p + Vector2(-1, -2), Vector2(1, 1)), pink)
	ci.draw_rect(Rect2(p + Vector2(-2, -1), Vector2(3, 1)), pink)
	ci.draw_rect(Rect2(p + Vector2(-1, 0), Vector2(1, 1)), pink)
	ci.draw_rect(Rect2(p + Vector2(-1, -1), Vector2(1, 1)), mid)


# ------------------------------------------------------------------ КРОНА

## Крона-облако в img: центр c, полуоси r, 6 тонов pal. opt: puffs (сколько клубов по
## кругу), holes (доля просветов внизу), branches ([x0, y0, x1, y1, толщина] — ветки
## видны в тени кроны и в просветах), bark (их цвета), wind (полосы ветра), scatter
## (лепестки вокруг кроны).
static func _canopy(img: Image, c: Vector2, r: Vector2, pal: PackedColorArray, seed: int, opt: Dictionary) -> void:
	var iw: int = img.get_width()
	var ih: int = img.get_height()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 17
	var puffs: Array = []
	var np: int = int(opt.get("puffs", 11))
	var m: float = minf(r.x, r.y)
	for k in np:
		var a: float = TAU * float(k) / float(np) + rng.randf_range(-0.2, 0.2)
		var up: bool = sin(a) < 0.0
		puffs.append(Vector3(c.x + cos(a) * r.x * (0.62 if up else 0.58),
				c.y + sin(a) * r.y * (0.55 if up else 0.42),
				rng.randf_range(0.36, 0.5) * m * (1.1 if up else 1.0)))
	for k in maxi(2, np / 2):
		puffs.append(Vector3(c.x + rng.randf_range(-0.45, 0.45) * r.x, c.y + rng.randf_range(-0.3, 0.25) * r.y,
				rng.randf_range(0.45, 0.6) * m))
	var n: int = iw * ih
	var best: PackedFloat32Array = PackedFloat32Array()
	var second: PackedFloat32Array = PackedFloat32Array()
	var bi: PackedInt32Array = PackedInt32Array()
	best.resize(n)
	second.resize(n)
	bi.resize(n)
	best.fill(-1.0e9)
	second.fill(-1.0e9)
	bi.fill(-1)
	for k in puffs.size():
		var p: Vector3 = puffs[k]
		for y in range(maxi(0, int(p.y - p.z) - 3), mini(ih, int(p.y + p.z) + 4)):
			for x in range(maxi(0, int(p.x - p.z) - 3), mini(iw, int(p.x + p.z) + 4)):
				var dd: float = p.z - Vector2(float(x) + 0.5 - p.x, float(y) + 0.5 - p.y).length()
				var i: int = y * iw + x
				if dd > best[i]:
					second[i] = best[i]
					best[i] = dd
					bi[i] = k
				elif dd > second[i]:
					second[i] = dd
	var lv: Vector3 = Vector3(-0.45, -0.75, 0.5).normalized()
	var top: float = c.y - r.y * 1.1
	var bot: float = c.y + r.y * 0.95
	var wind: float = float(opt.get("wind", 0.0))
	var inside: PackedByteArray = PackedByteArray()
	inside.resize(n)
	var val: PackedFloat32Array = PackedFloat32Array()
	val.resize(n)
	for i in n:
		if bi[i] < 0:
			continue
		var x: int = i % iw
		var y: int = i / iw
		if best[i] + (h(x >> 1, y >> 1, seed) - 0.5) * 2.6 <= 0.0:
			continue
		var p2: Vector3 = puffs[bi[i]]
		var lx: float = (float(x) + 0.5 - p2.x) / p2.z
		var ly: float = (float(y) + 0.5 - p2.y) / p2.z
		var lz: float = sqrt(maxf(0.0, 1.0 - lx * lx - ly * ly))
		var sh: float = lx * lv.x + ly * lv.y + lz * lv.z
		var g: float = (float(y) - top) / (bot - top)
		var v: float = 0.62 * (sh + 1.0) * 0.5 + 0.38 * (1.0 - g) + 0.04
		if best[i] - second[i] < 1.4 and second[i] > -0.3 and lx + ly > 0.2:
			v -= 0.12
		if wind > 0.0 and g > 0.2 and sin(float(y) * 0.6 + h(0, y >> 2, seed) * 3.0) > 0.7:
			v -= 0.1 * wind
		v += (h(x >> 1, y >> 1, seed + 7) - 0.5) * 0.1
		inside[i] = 1
		val[i] = v
	# Ветки: где они проходят, в тени кроны и в просветах — кора.
	var bmask: PackedByteArray = PackedByteArray()
	bmask.resize(n)
	for b in opt.get("branches", []):
		var a0: Vector2 = Vector2(float(b[0]), float(b[1]))
		var a1: Vector2 = Vector2(float(b[2]), float(b[3]))
		var steps: int = int(maxf(absf(a1.x - a0.x), absf(a1.y - a0.y))) + 1
		for s in steps:
			var t: float = float(s) / float(maxi(1, steps - 1))
			var q: Vector2 = a0.lerp(a1, t)
			var bw: int = maxi(1, int(round(float(b[4]) * (1.0 - t) + t)))
			for dx in bw:
				var bx: int = int(round(q.x)) + dx - bw / 2
				var by: int = int(round(q.y))
				if bx >= 0 and bx < iw and by >= 0 and by < ih:
					bmask[by * iw + bx] = 1
	var bark: PackedColorArray = opt.get("bark", PackedColorArray())
	var holes: float = float(opt.get("holes", 0.0 if bark.is_empty() else 0.02))
	for i in n:
		if inside[i] == 0:
			continue
		var x: int = i % iw
		var y: int = i / iw
		var v: float = val[i]
		var g: float = (float(y) - top) / (bot - top)
		var hole: bool = holes > 0.0 and g > 0.55 and g < 0.92 and best[i] > 3.0 \
				and h(x >> 1, y >> 1, seed + 3) < holes
		if bmask[i] == 1 and not bark.is_empty() and (v < 0.62 or hole):
			img.set_pixel(x, y, bark[2] if h(x, y, 5) < 0.6 else bark[3])
			continue
		if hole:
			continue
		var idx: int = clampi(int((1.0 - v) * 6.0), 0, 5)
		if g > 0.85:
			idx = mini(5, idx + 1)
		if (y + 1 >= ih or inside[i + iw] == 0) and g > 0.35:
			idx = 5
		if y == 0 or inside[i - iw] == 0:
			idx = mini(idx, 1 if g < 0.5 else 3)
		img.set_pixel(x, y, pal[idx])
	var scatter: float = float(opt.get("scatter", 0.0))
	if scatter <= 0.0:
		return
	for i in n:
		if inside[i] != 0:
			continue
		var x: int = i % iw
		var y: int = i / iw
		var g: float = (float(y) - top) / (bot - top)
		if g < 0.3 or g > 1.6 or h(x, y, seed + 9) >= scatter:
			continue
		for o in [Vector2i(-3, 0), Vector2i(3, 0), Vector2i(0, -3), Vector2i(-3, -3), Vector2i(3, -3)]:
			var xx: int = x + o.x
			var yy: int = y + o.y
			if xx >= 0 and xx < iw and yy >= 0 and yy < ih and inside[yy * iw + xx] != 0:
				img.set_pixel(x, y, pal[1] if h(x, y, 2) < 0.5 else pal[3])
				break


# ------------------------------------------------------------------ СТВОЛ И КОВЁР

## Ствол высотой th: книзу шире (wb), кверху уже (wt), изгиб curve, корни roots рядов.
static func _trunk(img: Image, th: int, wb: float, wt: float, bark: PackedColorArray, curve: float, roots: int) -> void:
	for yy in th:
		var t: float = float(yy) / float(maxi(1, th - 1))
		var w: float = wb + (wt - wb) * t
		if yy < roots:
			w += float(roots - yy) * 2.5
		_bark_row(img, float(CX) + curve * sin(PI * t), w, GY - yy, bark)


## Ряд коры: тёмный край, тень, середина, блик справа, редкие сучки.
static func _bark_row(img: Image, xc: float, w: float, y: int, bark: PackedColorArray) -> void:
	var l: int = int(round(xc - w * 0.5))
	var r: int = int(round(xc + w * 0.5))
	for x in range(l, r):
		if x < 0 or x >= img.get_width() or y < 0 or y >= img.get_height():
			continue
		var rel: float = (float(x - l) + 0.5) / float(maxi(1, r - l))
		var col: Color = bark[1]
		if rel < 0.18 or rel > 0.9:
			col = bark[3]
		elif rel < 0.45:
			col = bark[2]
		elif rel >= 0.75:
			col = bark[0]
		if h(x, y >> 1, 11) < 0.08 and rel > 0.2 and rel < 0.85:
			col = bark[3] if col == bark[2] else bark[2]
		img.set_pixel(x, y, col)


## Ковёр опавших лепестков или листьев у корней, гуще к стволу.
static func _carpet(img: Image, half: int, pal: PackedColorArray, seed: int, dens: float) -> void:
	for x in range(CX - half, CX + half):
		var f: float = 1.0 - absf(float(x - CX)) / float(half)
		for dy in CARPET_ROWS:
			if h(x, dy, seed) < dens * f - float(dy) * 0.25:
				img.set_pixel(x, GY - dy, pal[1 + int(h(x, dy, seed + 1) * 4.0) % 4])


# ------------------------------------------------------------------ ЛИАНЫ

## Звено лианы 12×32 (повторяется вниз): коричневый стебель волной, листва в три тона,
## у вида «orange» — апельсины, у «flower» — розовые цветочки (рисунки детей).
static func liana_segment(kind: String) -> ImageTexture:
	var key: String = "liana_" + kind
	if _cache.has(key):
		return _cache[key]
	var img: Image = Image.create_empty(12, 32, false, Image.FORMAT_RGBA8)
	var leaf: PackedColorArray = _cols(["#A6CF4A", "#78B03A", "#55902E", "#386E24"])
	if kind == "flower":
		leaf = _cols(["#5BA84A", "#3F8F35", "#2E7A2A", "#1F5A1E"])
	var stem: Color = Color("#7A4A2A")
	var stem_d: Color = Color("#55321C")
	for y in 32:
		var sx: int = 5 + int(round(sin(float(y) * TAU / 16.0)))
		img.set_pixel(sx, y, stem)
		img.set_pixel(sx + 1, y, stem_d)
	# Листья: клубки 4×3 по очереди слева и справа, тон — от света сверху слева.
	for k in 8:
		var y0: int = k * 4
		var left: bool = k % 2 == 0
		var x0: int = 1 if left else 7
		for yy in 4:
			for xx in 4:
				if (xx == 0 or xx == 3) and (yy == 0 or yy == 3):
					continue
				var t: int = clampi(xx / 2 + yy / 2 + (0 if left else 1) + int(h(xx, y0 + yy, 31) * 1.5), 0, 3)
				img.set_pixel(x0 + xx, (y0 + yy) % 32, leaf[t])
	if kind == "orange":
		for o in [Vector2i(1, 6), Vector2i(7, 22)]:
			var oc: PackedColorArray = _cols(["#FFE066", "#F7A21B", "#D9780F"])
			for yy in 3:
				for xx in 3:
					img.set_pixel(o.x + xx, o.y + yy, oc[1])
			img.set_pixel(o.x + 1, o.y - 1, oc[1])
			img.set_pixel(o.x + 2, o.y + 2, oc[2])
			img.set_pixel(o.x + 1, o.y + 3, oc[2])
			img.set_pixel(o.x + 1, o.y, oc[0])
	elif kind == "flower":
		var pink: Color = Color("#F7B6CF")
		var mid: Color = Color("#FFD39A")
		for o in [Vector2i(2, 5), Vector2i(8, 13), Vector2i(2, 21), Vector2i(8, 29)]:
			img.set_pixel(o.x, (o.y - 1) % 32, pink)
			img.set_pixel(o.x - 1, o.y % 32, pink)
			img.set_pixel(o.x + 1, o.y % 32, pink)
			img.set_pixel(o.x, (o.y + 1) % 32, pink)
			img.set_pixel(o.x, o.y % 32, mid)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex
