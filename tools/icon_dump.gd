extends SceneTree
## Иконка игры (#141; котики — ноябрь 2026) — ПИКСЕЛЬ-АРТ по рисунку детей: мордочка
## котика Пятныша крупным планом — коричневое ушко и большое светлое ушко, хохолок,
## бежевое пятно на лбу с полосками, огромные синие глаза с бликами, розовый носик,
## ротик «уголком», рыжее и бежевое пятна на щёчках, усы, лапка с розовыми подушечками,
## жёлтая звёздочка, красный ошейник с золотым бубенчиком. Фон — закатное небо Мурры
## ступенями с дизерингом, бледный газовый гигант и споры.
##
## Единственный источник рисунка — карта 64×64 ниже (1 символ = 1 пиксель иконки).
## Скрипт пишет из неё icon.svg (только <rect> по сетке) и рендерит все PNG из SVG:
##   godot --headless --path . --script res://tools/icon_dump.gd
## Выход:
##   res://icon.svg                                 — иконка проекта, 128×128 (2 px на клетку);
##   res://assets/icon/icon_192.png                 — Android launcher_icons/main_192x192;
##   res://assets/icon/adaptive_foreground_432.png  — Android adaptive: котик и звёздочка;
##   res://assets/icon/adaptive_background_432.png  — Android adaptive: небо;
##   res://assets/icon/adaptive_monochrome_432.png  — Android 13+ (тематические иконки);
##   res://assets/icon/icon.ico                     — Windows: 16…256 px, PNG внутри;
##   res://docs/img/app_icon.png                    — лист для README;
##   res://store/icon_512.png                       — значок для карточки магазина, 512×512.
## Края чёткие (целое число пикселей на клетку); скрипт проверяет, что в PNG нет цветов
## вне палитры — то есть нет размытых краёв.

## Сторона сетки рисунка в клетках.
const N: int = 64

const OUT_ICON: String = "res://assets/icon/"
const OUT_SHEET: String = "res://docs/img/app_icon.png"
const OUT_STORE: String = "res://store/icon_512.png"

const PAL: Dictionary = {
	"k": "#1E1719",
	"W": "#FFFFFF",
	"B": "#2E6FD8",
	"D": "#1C3F9E",
	"P": "#0E1330",
	"L": "#6FB6F6",
	"s": "#6E4636",
	"i": "#B98A84",
	"o": "#E8B48C",
	"O": "#C9875A",
	"t": "#DCC3AA",
	"f": "#E8C9AE",
	"r": "#E59A5C",
	"n": "#F4ABA8",
	"m": "#E07878",
	"c": "#C8302E",
	"Y": "#E8B030",
	"y": "#FFF3C0",
	"S": "#F9D36A",
	"e": "#8A6A5A",
	"x": "#14101A",
	"1": "#6B4C9A",   # небо, ступень 1
	"2": "#7E5AA8",   # небо, ступень 2
	"3": "#9367B2",   # небо, ступень 3
	"4": "#AC76B8",   # небо, ступень 4
	"5": "#C487B9",   # небо, ступень 5
	"6": "#DA9FB8",   # небо, ступень 6
	"7": "#EDB6B3",   # небо, ступень 7
	"8": "#F6C6B0",   # небо, ступень 8
	"M": "#F3D9A8",   # газовый гигант (бледный, на закате)
	"N": "#DDBB8E",   # его тень
	"*": "#FFF6D8",   # споры
}

## Котик и звёздочка (пробел — прозрачно, там видно небо).
const FG: Array[String] = [
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"               kk                                               ",
	"               kkk                                              ",
	"               kkskk                                            ",
	"               kksskk                                           ",
	"       k       kkssskk                                          ",
	"      kSk      kkissskk    k    k                               ",
	"      kSk   kk kksissskk   kkkkkk                               ",
	"   kkkSSSkkkk  kksisssskk kkkkkk kkk                   kkkkkkkkk",
	"    kSSSSSk    kksissssskkk     WWfkkkkk     kkkkkkkkkkkkkkkkkkk",
	"     kSSSk     kksisssssskkWWWWWWffkkkkkkkkkkkkkkkkkWWWWWWWWWkk ",
	"    kSSkSSk    kksiisssskkkWWWWWffffkkkkkkWWWWWWWWWWWWWWWWWWWek ",
	"    kSk kSk    kkssisskkkWWkkkkkfffffffffWWWWWWWWWWWWWWWWWWeee  ",
	"    kk   kk    kkssikkkooWWWWWWffffffffffWWWWWWWWWWWWWWWWeeekk  ",
	"    kk    kkkk kksskoooooWWWWWWWfffffffffWWWWWWWWWWWWWeeeeWkk   ",
	"    k        kWWkkkoooooWWWWWWWWWfffffffWWWWWWWWWWWWeeeWWWkkW   ",
	"            kkkkkooooooWWWWWWWWWWWrrrrrWWWWWWWWWWWeeeWWWWWkk    ",
	"             WWkkoooooWWxkkkkkWWWWWWWWWWWWWWWWWWeeeWWWWWWkkW    ",
	"             WWWkkWWWWWkkBBBBBkkWWWWWWkkkkkWWWeeeWWWWWWWkkW     ",
	"             WkWWWWWWWxkWWBBBBBkWWWWkkBBBBBkkWeWWWWWWWWWkkW     ",
	"             WkkkWWWWWkBWWBBPPBBkWWWkWWBBBBBkWWWWWWWWWWkkW      ",
	"             kkkkWWWWxkBBBBPPPPBkWWkBWWBBPPBBkWWWWWWWWkkWW      ",
	"             kkkkWWWWxkBBBDPPPPDkWWkBBBBPPPPBkWWWWWWWWkkW       ",
	"       kkkkkkkkkkWWWWWkBBDDDPPDDkWWkBBBDPPPPDkWWWWWWWkkWW       ",
	"      kkkkkkkkkkWWWWWWkLBDDDDDWDkWWkBBDDDPPDDkWWWWWWtktWWW      ",
	"      kWWWWWWWWkkWWWWWWkLLDDDDDkWWWkLBDDDDDWDkWWWttttttttWW     ",
	"      kWnnnnnWWWkkOOOOOkkLLLLDkknnWWkLLDDDDDkWWWttttttttttW     ",
	"      kkWnWnWnWWWkkOOOOOWkkkkkWmnnmWkkLLLLDkkWWtttttttttttWW    ",
	"       kkWnnnWWWWWkkOOOOWWWWWWWWnnWWWWkkkkkWWWtttttttttttttW    ",
	"       kkknnnWWWWWWkkOOOWWWWWWWWWWWWWWWWWWWWWWtttttttttttWWW    ",
	"        kkknWWWWWWWWkkOOWWWWWWWkWWWWWWWWWWWWWWttttttttttttWW    ",
	"         kkkWWWWWWWWWkkOWWWWWWkkkkWWWWWWWWWWWWtttttttkkkkkkkW   ",
	"          kkkWWWWWWWWWkkWWWWWWkkWkWWWWWWWWWWWWtttttttkkttWWkk   ",
	"           kkWWWWWWWWWkkWWWWWWkWWWkWWWWWWWWWWWtttttttkkkkkWW    ",
	"            kkWWWWWWWWWkkWWWWWWWWWWWWWWWWWWWWWWtttttkkkktWkkk   ",
	"             kkWWWWWWWWWkWccWWWWWWWWWWWWWWWWWWWWtkkkkkttWWW kk  ",
	"              kkWWWWWWWWkkccccWkkWWWWccckWWWWWWWkktttWWWWW      ",
	"               kkWWWWWWWW WccccckkcccccckkkkkkWWWWWWWWWW        ",
	"                kkWWWWWW    ccckkkcccWWWWWWWWWWWWWWWWW          ",
	"                 kkWWWWW     kkYyYkcccc  WWWWWWWWW              ",
	"                  kkWWWW      kYYYk                             ",
	"                   kkWW       kkYkk                             ",
	"                    kWW        kkk                              ",
	"                    kkW                                         ",
	"                     kk                                         ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
	"                                                                ",
]

## Споры в небе (клетки; за пределами 0..63 — только для фона adaptive-иконки).
const SPORES: Array[Vector2i] = [
	Vector2i(8, 4), Vector2i(28, 5), Vector2i(60, 27), Vector2i(4, 52), Vector2i(60, 58),
	Vector2i(22, 60), Vector2i(46, 59), Vector2i(-10, 20), Vector2i(74, 40), Vector2i(30, -12),
]
## Газовый гигант: центр и радиус в клетках.
const GIANT_C: Vector2 = Vector2(53.5, 9.5)
const GIANT_R: float = 6.5

## Adaptive-иконка Android: 432 px, безопасная зона — круг 264 в центре. Котик — 3 px
## на клетку: сетка 64×64 занимает 192 px с отступом 120 (120..312).
const AD_SIZE: int = 432
const AD_CELL: int = 3
const AD_ORIGIN: int = 120
## Размеры Windows .ico.
const ICO_SIZES: Array[int] = [16, 32, 48, 64, 128, 256]


func _init() -> void:
	var ok: bool = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_ICON))

	# 1) icon.svg — полная иконка N×N клеток, 128×128 px.
	var svg_full: String = _svg(Rect2i(0, 0, N, N), 128, true, true, false)
	_write_text("res://icon.svg", svg_full)

	# 2) Android: обычная 192 и слои adaptive 432.
	var icon192: Image = _render(svg_full, 192)
	ok = _save(icon192, OUT_ICON + "icon_192.png") and ok
	var ad_view: Rect2i = _adaptive_view()
	var fg: Image = _render(_svg(ad_view, AD_SIZE, false, true, false), AD_SIZE)
	var bg: Image = _render(_svg(ad_view, AD_SIZE, true, false, false), AD_SIZE)
	var mono: Image = _render(_svg(ad_view, AD_SIZE, false, true, true), AD_SIZE)
	ok = _save(fg, OUT_ICON + "adaptive_foreground_432.png") and ok
	ok = _save(bg, OUT_ICON + "adaptive_background_432.png") and ok
	ok = _save(mono, OUT_ICON + "adaptive_monochrome_432.png") and ok
	ok = _check_safe_zone(fg) and ok

	# 3) Windows .ico — PNG внутри (так умеет и Windows Vista+, и экспорт Godot).
	var ico_imgs: Array[Image] = []
	for s in ICO_SIZES:
		ico_imgs.append(_render(svg_full, s))
	ok = _write_ico(ico_imgs, OUT_ICON + "icon.ico") and ok

	# 4) Лист предпросмотра для README.
	ok = _save(_sheet(svg_full, fg, bg), OUT_SHEET) and ok

	# 5) Значок для карточки магазина: 512×512, восемь пикселей на клетку (ADR-017, § 3.5).
	var store_icon: Image = _render(svg_full, 512)
	ok = _save(store_icon, OUT_STORE) and ok

	# Проверка: в каждом PNG только цвета палитры (края не размыты).
	var checks: Dictionary = {"icon_192": icon192, "fg": fg, "bg": bg, "mono": mono, "store_512": store_icon}
	for s in [16, 32, 48, 96]:
		checks["icon_%d" % s] = _render(svg_full, s)
	for key in checks:
		var bad: int = _off_palette(checks[key])
		print("ПАЛИТРА %s: %s" % [key, "ok" if bad == 0 else "%d пикселей вне палитры" % bad])
		ok = ok and bad == 0
	print("ИТОГ icon_dump: %s" % ("ok" if ok else "ОШИБКИ"))
	quit(0 if ok else 1)


# ------------------------------------------------------------------ РИСУНОК

## Символ переднего плана в клетке (x, y); ниже сетки плечи продолжаются гладкой
## строкой 13 (без нагрудника) — для adaptive-иконки, где видно больше вниз.
func _fg_at(x: int, y: int) -> String:
	if x < 0 or x >= N or y < 0 or y >= N:
		return ""
	var ch: String = FG[y][x]
	return "" if ch == " " else ch


## Символ фона в клетке: закатное небо ступенями (дизеринг Байера 2×2 на стыках),
## бледный газовый гигант, споры. Определён на любой клетке (и за краем — для adaptive).
func _bg_at(x: int, y: int) -> String:
	if SPORES.has(Vector2i(x, y)):
		return "*"
	var p: Vector2 = Vector2(x + 0.5, y + 0.5)
	var d: Vector2 = p - GIANT_C
	if d.length() < GIANT_R:
		return "N" if d.x + d.y > 3.0 else "M"
	var t: float = clampf(float(y + 4) / float(N + 8), 0.0, 1.0) * 7.0
	var base: int = int(floor(t))
	var bayer: Array = [0.125, 0.625, 0.875, 0.375]
	if t - float(base) > bayer[(y & 1) * 2 + (x & 1)]:
		base += 1
	return str(clampi(base, 0, 7) + 1)


## SVG из <rect> на сетке клеток: view — какие клетки, size — сторона в px.
## mono — силуэт для монохромной иконки: всё белым, визор (с глитчем) и ворот вырезаны.
func _svg(view: Rect2i, size: int, with_bg: bool, with_fg: bool, mono: bool) -> String:
	var lines: PackedStringArray = []
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%d %d %d %d" shape-rendering="crispEdges">' % [
		size, size, view.position.x, view.position.y, view.size.x, view.size.y])
	lines.append("<!-- Мур-Глитч: котик Пятныш машет лапкой (пиксель-арт по рисунку детей). Сгенерировано tools/icon_dump.gd — правьте карту там. -->")
	for y in range(view.position.y, view.end.y):
		var x: int = view.position.x
		while x < view.end.x:
			var ch: String = _cell(x, y, with_bg, with_fg, mono)
			var run: int = 1
			while x + run < view.end.x and _cell(x + run, y, with_bg, with_fg, mono) == ch:
				run += 1
			if ch != "":
				var col: String = "#FFFFFF" if mono else PAL[ch]
				lines.append('<rect x="%d" y="%d" width="%d" height="1" fill="%s"/>' % [x, y, run, col])
			x += run
	lines.append("</svg>")
	return "\n".join(lines) + "\n"


func _cell(x: int, y: int, with_bg: bool, with_fg: bool, mono: bool) -> String:
	if with_fg:
		var f: String = _fg_at(x, y)
		if mono and f in ["k", "x", "P", "D", "B", "L"]:
			f = ""
		if f != "":
			return f
	return _bg_at(x, y) if with_bg else ""


## Вид adaptive-иконки в клетках: 432 px при 16 px на клетку, клетка (0,0) — на 88 px.
## Начало вида дробное (−5.5), поэтому берём целые клетки с запасом (28 клеток = 448 px),
## а _render обрезает по 8 px с каждой стороны.
func _adaptive_view() -> Rect2i:
	var o: int = AD_ORIGIN / AD_CELL
	return Rect2i(-o, -o, AD_SIZE / AD_CELL, AD_SIZE / AD_CELL)


## Рендер SVG в PNG стороной size. Полная иконка (128 px, 16 клеток) масштабируется
## в size/128 — при size, кратном 16, это целое число пикселей на клетку.
## Adaptive-слой (вид 28 клеток) рендерится в 448 px и обрезается до 432: клетка 0 → 88 px.
func _render(svg: String, size: int) -> Image:
	var img: Image = Image.new()
	if size == AD_SIZE:
		# Вид adaptive — целые клетки по AD_CELL px: рендер один к одному.
		img.load_svg_from_string(svg, 1.0)
		img.convert(Image.FORMAT_RGBA8)
		return img
	# Целое число пикселей на клетку: размер не кратен N (16, 48 px) — рисуем
	# в ближайшем кратном и уменьшаем nearest: края чёткие, цвета — палитры.
	var base: int = maxi(N, int(ceil(float(size) / float(N))) * N)
	img.load_svg_from_string(svg, float(base) / 128.0)
	img.convert(Image.FORMAT_RGBA8)
	if base != size:
		img.resize(size, size, Image.INTERPOLATE_NEAREST)
	return img


# ------------------------------------------------------------------ ЛИСТ ПРЕДПРОСМОТРА

## Две полосы (тёмная #1E1719 и светлая #F3E2C8): иконка 192, 96, 48, 32 px и
## adaptive-иконка Android под круглой маской (видимая область 288 px → 192).
func _sheet(svg_full: String, fg: Image, bg: Image) -> Image:
	var sizes: Array[int] = [192, 96, 48, 32]
	var pad: int = 32
	var w: int = pad
	for s in sizes:
		w += s + pad
	w += 192 + pad
	var band: int = 192 + pad * 2
	var sheet: Image = Image.create_empty(w, band * 2, false, Image.FORMAT_RGBA8)
	var round_icon: Image = _adaptive_preview(fg, bg, 192)
	for i in 2:
		var back: Color = Color(PAL["k"]) if i == 0 else Color("#F3E2C8")   # уголь / горизонт дня
		sheet.fill_rect(Rect2i(0, band * i, w, band), back)
		var x: int = pad
		for s in sizes:
			var icon: Image = _render(svg_full, s)
			sheet.blend_rect(icon, Rect2i(0, 0, s, s), Vector2i(x, band * i + pad + 192 - s))
			x += s + pad
		sheet.blend_rect(round_icon, Rect2i(0, 0, 192, 192), Vector2i(x, band * i + pad))
	return sheet


## Как лаунчер покажет adaptive-иконку: фон + передний план, видимые 288 px из 432,
## уменьшение до size (nearest, только для предпросмотра) и круглая маска.
func _adaptive_preview(fg: Image, bg: Image, size: int) -> Image:
	var comp: Image = bg.duplicate()
	comp.blend_rect(fg, Rect2i(0, 0, AD_SIZE, AD_SIZE), Vector2i.ZERO)
	var vis: int = 288
	var o: int = (AD_SIZE - vis) / 2
	var crop: Image = comp.get_region(Rect2i(o, o, vis, vis))
	crop.resize(size, size, Image.INTERPOLATE_NEAREST)
	var r: float = size * 0.5
	for y in size:
		for x in size:
			if Vector2(x + 0.5 - r, y + 0.5 - r).length() > r:
				crop.set_pixel(x, y, Color(0, 0, 0, 0))
	return crop


# ------------------------------------------------------------------ ПРОВЕРКИ И ЗАПИСЬ

## Сколько пикселей не совпадают ни с одним цветом палитры (или полупрозрачны).
func _off_palette(img: Image) -> int:
	var allowed: Dictionary = {}
	for ch in PAL:
		allowed[Color(PAL[ch]).to_rgba32() | 0xFF] = true
	allowed[Color.WHITE.to_rgba32()] = true
	var bad: int = 0
	for y in img.get_height():
		for x in img.get_width():
			var c: Color = img.get_pixel(x, y)
			if c.a8 == 0:
				continue
			if c.a8 != 255 or not allowed.has(c.to_rgba32()):
				bad += 1
	return bad


## Передний план adaptive-иконки весь внутри центральных 264 px, кроме плеч,
## которые нарочно уходят вниз за край (их может срезать маска — так и задумано).
func _check_safe_zone(fg: Image) -> bool:
	var lo: int = (AD_SIZE - 264) / 2
	var hi: int = lo + 264
	var shoulders_y: int = AD_ORIGIN + N * AD_CELL
	var bad: int = 0
	for y in shoulders_y:
		for x in AD_SIZE:
			if fg.get_pixel(x, y).a8 > 0 and (x < lo or x >= hi or y < lo):
				bad += 1
	print("БЕЗОПАСНАЯ ЗОНА adaptive (котик и звезда в %d..%d px): %s" % [lo, hi, "ok" if bad == 0 else "%d px снаружи" % bad])
	return bad == 0


func _save(img: Image, path: String) -> bool:
	var err: Error = img.save_png(path)
	print("%s %s (%d×%d)" % ["записан" if err == OK else "ОШИБКА %d" % err, path, img.get_width(), img.get_height()])
	return err == OK


func _write_text(path: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	print("записан %s" % path)


## ICO с PNG-кадрами: ICONDIR + ICONDIRENTRY на каждый размер + данные PNG.
func _write_ico(imgs: Array[Image], path: String) -> bool:
	var datas: Array[PackedByteArray] = []
	for img in imgs:
		datas.append(img.save_png_to_buffer())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("ОШИБКА записи %s" % path)
		return false
	f.store_16(0)               # зарезервировано
	f.store_16(1)               # тип: иконка
	f.store_16(imgs.size())
	var offset: int = 6 + 16 * imgs.size()
	for i in imgs.size():
		var s: int = imgs[i].get_width()
		f.store_8(0 if s >= 256 else s)   # ширина (0 = 256)
		f.store_8(0 if s >= 256 else s)   # высота
		f.store_8(0)            # цветов в палитре
		f.store_8(0)            # зарезервировано
		f.store_16(1)           # плоскостей
		f.store_16(32)          # бит на пиксель
		f.store_32(datas[i].size())
		f.store_32(offset)
		offset += datas[i].size()
	for d in datas:
		f.store_buffer(d)
	f.close()
	print("записан %s (%s px)" % [path, ", ".join(ICO_SIZES.map(func(v: int) -> String: return str(v)))])
	return true
