extends SceneTree
## Иконка игры (#141; котики — ноябрь 2026): по рисунку детей — мордочка котика Пятныша
## крупным планом: коричневое ушко, большое ушко с белым, бежевое пятно с полосками на
## лбу, огромные синие глаза с бликами, розовый носик, рыжее и бежевое пятна на щёчках,
## лапка с розовыми подушечками машет, жёлтая звёздочка, красный ошейник с бубенчиком.
## Фон — небо Мурры на закате, бледный газовый гигант и споры.
##
## Рисунок — вектор (SVG ниже, координаты как у рисунка детей 768×504). Скрипт пишет
## icon.svg и рендерит из него все PNG через Image.load_svg_from_string:
##   godot --headless --path . --script res://tools/icon_dump.gd
## Выход:
##   res://icon.svg                                 — иконка проекта, 128×128;
##   res://assets/icon/icon_192.png                 — Android launcher_icons/main_192x192;
##   res://assets/icon/adaptive_foreground_432.png  — Android adaptive: котик и звезда;
##   res://assets/icon/adaptive_background_432.png  — Android adaptive: небо;
##   res://assets/icon/adaptive_monochrome_432.png  — Android 13+ (тематические иконки);
##   res://assets/icon/icon.ico                     — Windows: 16…256 px, PNG внутри;
##   res://docs/img/app_icon.png                    — лист для README: 192/96/48/32 px
##                                                    на тёмном и светлом фоне + adaptive в круге.

const OUT_ICON: String = "res://assets/icon/"
const OUT_SHEET: String = "res://docs/img/app_icon.png"
const ICO_SIZES: Array[int] = [16, 32, 48, 64, 128, 256]
const AD_SIZE: int = 432
## Безопасная зона adaptive-иконки (Android): круг 264 px в центре слоя 432.
const AD_SAFE: int = 264
## Середина рисунка котика (в координатах рисунка детей) и куда её ставим.
const ART_C: Vector2 = Vector2(374.0, 263.0)

## Фон 768×768: закатное небо Мурры, бледный гигант, споры.
const BG: String = """<defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
<stop offset="0" stop-color="#7E5AA8"/><stop offset="0.55" stop-color="#C98BB9"/><stop offset="1" stop-color="#F6C6B0"/>
</linearGradient></defs>
<rect width="768" height="768" fill="url(#sky)"/>
<circle cx="640" cy="120" r="70" fill="#F3D9A8" opacity="0.55"/>
<g fill="#FFF6D8" opacity="0.9"><circle cx="560" cy="60" r="5"/><circle cx="700" cy="250" r="4"/><circle cx="60" cy="640" r="5"/><circle cx="720" cy="690" r="4"/><circle cx="420" cy="40" r="3"/><circle cx="250" cy="720" r="4"/></g>"""

## Котик и звёздочка (координаты рисунка детей 768×504).
const FG: String = """<g stroke="#1A1418" stroke-linecap="round" stroke-linejoin="round">
<!-- голова: белая шёрстка -->
<path d="M170 190 C 200 150, 260 140, 320 128 L 400 112 L 500 125 L 735 100 L 640 260 C 690 320, 690 380, 640 410 C 600 440, 520 440, 450 432 C 400 440, 330 432, 300 410 C 250 380, 205 320, 185 270 C 175 240, 165 215, 170 190 Z" fill="#FFFFFF" stroke="none"/>
<!-- правое ухо: белое внутри, длинная бурая линия -->
<path d="M495 125 L 735 100 L 598 280" fill="none" stroke-width="9"/>
<path d="M528 218 C 580 190, 640 165, 692 140" fill="none" stroke="#8A6A5A" stroke-width="7"/>
<!-- правая щека: бежевое пушистое пятно -->
<path d="M560 285 C 600 260, 640 280, 650 300 L 668 322 L 640 330 L 662 345 L 636 352 C 650 380, 640 395, 615 398 L 600 405 C 560 410, 528 395, 522 365 C 515 330, 528 300, 560 285 Z" fill="#DCC3AA" stroke="none"/>
<!-- лоб: бежево-рыжее пятно с полосками -->
<path d="M368 150 C 372 118, 410 108, 445 112 C 470 118, 480 140, 474 165 C 466 188, 430 196, 402 190 C 380 186, 366 170, 368 150 Z" fill="#E8C9AE" stroke="none"/>
<path d="M376 172 C 400 190, 450 192, 472 168 C 468 186, 440 198, 404 194 C 388 190, 378 182, 376 172 Z" fill="#E59A5C" stroke="none"/>
<path d="M414 104 L 416 130 M 434 114 L 434 134 M 452 120 L 452 136 M 470 124 L 470 134" fill="none" stroke-width="7"/>
<!-- хохолок сверху -->
<path d="M318 112 L 328 84 L 340 106 L 352 92 L 360 110 L 376 82 L 384 100 L 398 108" fill="none" stroke-width="4"/>
<!-- левое ухо: тёмно-коричневое -->
<path d="M205 195 L 203 26 L 318 130 C 290 140, 250 160, 205 195 Z" fill="#6E4636" stroke-width="7"/>
<path d="M222 78 C 228 110, 236 140, 240 160" fill="none" stroke="#B98A84" stroke-width="5"/>
<!-- под ухом рыжее пятно -->
<path d="M205 196 C 230 172, 268 156, 300 150 C 300 175, 280 200, 250 206 C 230 210, 214 206, 205 196 Z" fill="#E8B48C" stroke="none"/>
<!-- левая щека: рыже-коричневое пятно -->
<path d="M222 292 C 245 280, 280 290, 290 315 C 296 340, 288 362, 275 372 C 255 360, 236 335, 222 292 Z" fill="#C9875A" stroke="none"/>
<!-- контур головы слева и бровка -->
<path d="M168 186 C 190 190, 205 200, 218 214" fill="none" stroke-width="6"/>
<path d="M330 146 C 342 142, 356 144, 366 150" fill="none" stroke-width="5"/>
<path d="M495 125 L 500 126" fill="none" stroke-width="9"/>
<!-- усы -->
<path d="M182 226 L 214 236 M 172 242 L 210 250 M 168 258 L 204 262" fill="none" stroke-width="3"/>
<path d="M600 350 C 630 348, 660 352, 682 360 M 604 366 C 636 370, 664 380, 690 392" fill="none" stroke-width="3.5"/>
<path d="M548 404 C 570 396, 590 386, 606 380 M 586 396 C 600 390, 616 384, 632 372" fill="none" stroke-width="5"/>
<!-- глаза -->
<ellipse cx="316" cy="248" rx="56" ry="53" fill="#14101A" stroke="none"/>
<ellipse cx="316" cy="250" rx="45" ry="43" fill="#2E6FD8" stroke="none"/>
<ellipse cx="320" cy="262" rx="38" ry="30" fill="#1C3F9E" stroke="none"/>
<circle cx="322" cy="258" r="20" fill="#0E1330" stroke="none"/>
<circle cx="302" cy="230" r="14" fill="#FFFFFF" stroke="none"/>
<circle cx="338" cy="274" r="5" fill="#FFFFFF" stroke="none"/>
<path d="M283 268 C 290 284, 305 292, 322 292" fill="none" stroke="#6FB6F6" stroke-width="5"/>
<ellipse cx="460" cy="262" rx="56" ry="53" fill="#14101A" stroke="none"/>
<ellipse cx="460" cy="264" rx="45" ry="43" fill="#2E6FD8" stroke="none"/>
<ellipse cx="464" cy="276" rx="38" ry="30" fill="#1C3F9E" stroke="none"/>
<circle cx="466" cy="272" r="20" fill="#0E1330" stroke="none"/>
<circle cx="440" cy="243" r="14" fill="#FFFFFF" stroke="none"/>
<circle cx="482" cy="288" r="5" fill="#FFFFFF" stroke="none"/>
<circle cx="470" cy="262" r="3" fill="#E8584A" stroke="none"/>
<circle cx="452" cy="282" r="2.5" fill="#F2C14A" stroke="none"/>
<path d="M427 282 C 434 298, 449 306, 466 306" fill="none" stroke="#6FB6F6" stroke-width="5"/>
<!-- носик и ротик -->
<path d="M362 298 C 372 290, 392 290, 400 298 C 400 312, 390 322, 381 324 C 372 322, 362 312, 362 298 Z" fill="#F4ABA8" stroke="none"/>
<path d="M372 312 C 378 318, 386 318, 392 312" fill="none" stroke="#E07878" stroke-width="3"/>
<path d="M356 356 L 372 344 L 388 356" fill="none" stroke-width="5"/>
<!-- лапка с подушечками -->
<path d="M268 494 C 220 420, 150 360, 104 310 C 92 292, 104 270, 128 268 C 150 266, 172 268, 186 276 C 230 300, 270 350, 300 402 L 300 408 C 280 440, 275 470, 268 494 Z" fill="#FFFFFF" stroke="none"/>
<path d="M268 494 C 220 420, 150 360, 104 310 C 92 292, 104 270, 128 268 C 150 266, 172 268, 186 276 C 230 300, 270 350, 300 402" fill="none" stroke-width="8"/>
<ellipse cx="152" cy="324" rx="18" ry="16" fill="#F4A7A8" stroke="none"/>
<ellipse cx="124" cy="301" rx="7" ry="6" fill="#F4A7A8" stroke="none"/>
<ellipse cx="138" cy="292" rx="7" ry="6" fill="#F4A7A8" stroke="none"/>
<ellipse cx="154" cy="295" rx="7" ry="6" fill="#F4A7A8" stroke="none"/>
<!-- ошейник с бубенчиком -->
<path d="M318 402 C 335 420, 360 428, 380 428 C 410 428, 432 418, 452 410 L 520 414" fill="none" stroke-width="6"/>
<path d="M322 404 C 338 418, 360 424, 380 424 C 408 424, 430 414, 450 408" fill="none" stroke="#C8302E" stroke-width="12"/>
<circle cx="372" cy="428" r="19" fill="#E8B030" stroke-width="4"/>
<path d="M360 432 L 384 432 M 372 432 L 372 444" fill="none" stroke-width="4"/>
<circle cx="365" cy="420" r="5" fill="#FFF3C0" stroke="none"/>
</g>
<!-- звёздочка -->
<path d="M72 35 L 88 78 L 132 74 L 100 104 L 116 150 L 76 126 L 40 160 L 50 114 L 12 98 L 58 86 Z" fill="#F9D36A" stroke="#1A1418" stroke-width="7" stroke-linejoin="round"/>
<path d="M128 150 L 140 162" stroke="#1A1418" stroke-width="6" stroke-linecap="round"/>"""


func _init() -> void:
	var ok: bool = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_ICON))
	var svg_full: String = _svg(true, true, 1.0, false)
	_write_text("res://icon.svg", _svg(true, true, 1.0, false, 128))
	var icon192: Image = _render(svg_full, 192)
	ok = _save(icon192, OUT_ICON + "icon_192.png") and ok
	# Adaptive: котик ужат так, чтобы целиком лечь в безопасный круг.
	var s: float = 0.55
	var fg: Image = _render(_svg(false, true, s, false), AD_SIZE)
	var bg: Image = _render(_svg(true, false, 1.0, false), AD_SIZE)
	var mono: Image = _mono(fg)
	ok = _save(fg, OUT_ICON + "adaptive_foreground_432.png") and ok
	ok = _save(bg, OUT_ICON + "adaptive_background_432.png") and ok
	ok = _save(mono, OUT_ICON + "adaptive_monochrome_432.png") and ok
	ok = _check_safe_zone(fg) and ok
	var ico_imgs: Array[Image] = []
	for sz in ICO_SIZES:
		ico_imgs.append(_render(svg_full, sz))
	ok = _write_ico(ico_imgs, OUT_ICON + "icon.ico") and ok
	ok = _save(_sheet(svg_full, fg, bg), OUT_SHEET) and ok
	print("ИТОГ icon_dump: %s" % ("ok" if ok else "ОШИБКИ"))
	quit(0 if ok else 1)


## SVG 768×768 (size — ширина и высота в файле). Котик: середина рисунка в центр,
## масштаб k вокруг центра.
func _svg(with_bg: bool, with_fg: bool, k: float, _mono_unused: bool, size: int = 768) -> String:
	var out: String = '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 768 768">\n' % [size, size]
	out += "<!-- ГЛИТЧ-КОРЕ: котик Пятныш машет лапкой (рисунок детей). Сгенерировано tools/icon_dump.gd — правьте рисунок там. -->\n"
	if with_bg:
		out += BG + "\n"
	if with_fg:
		out += '<g transform="translate(384 384) scale(%.3f) translate(%.1f %.1f)">\n' % [k, -ART_C.x, -ART_C.y]
		out += FG + "\n</g>\n"
	return out + "</svg>\n"


func _render(svg: String, size: int) -> Image:
	var img: Image = Image.new()
	img.load_svg_from_string(svg, float(size) / 768.0)
	img.convert(Image.FORMAT_RGBA8)
	return img


## Монохромный слой Android 13+: контуры — белые, заливки — полупрозрачные.
func _mono(fg: Image) -> Image:
	var m: Image = fg.duplicate()
	for y in m.get_height():
		for x in m.get_width():
			var c: Color = m.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var dark: bool = c.get_luminance() < 0.35
			m.set_pixel(x, y, Color(1, 1, 1, c.a * (1.0 if dark else 0.38)))
	return m


## Лист для README: тёмная и светлая полоса, иконка 192/96/48/32 и adaptive в круге.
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
		var back: Color = Color("#1E1719") if i == 0 else Color("#F3E2C8")
		sheet.fill_rect(Rect2i(0, band * i, w, band), back)
		var x: int = pad
		for s in sizes:
			var icon: Image = _render(svg_full, s)
			sheet.blend_rect(icon, Rect2i(0, 0, s, s), Vector2i(x, band * i + pad + 192 - s))
			x += s + pad
		sheet.blend_rect(round_icon, Rect2i(0, 0, 192, 192), Vector2i(x, band * i + pad))
	return sheet


## Как лаунчер покажет adaptive-иконку: видимые 288 px из 432 под круглой маской.
func _adaptive_preview(fg: Image, bg: Image, size: int) -> Image:
	var comp: Image = bg.duplicate()
	comp.blend_rect(fg, Rect2i(0, 0, AD_SIZE, AD_SIZE), Vector2i.ZERO)
	var vis: int = 288
	var o: int = (AD_SIZE - vis) / 2
	var crop: Image = comp.get_region(Rect2i(o, o, vis, vis))
	crop.resize(size, size, Image.INTERPOLATE_LANCZOS)
	var r: float = size * 0.5
	for y in size:
		for x in size:
			if Vector2(x + 0.5 - r, y + 0.5 - r).length() > r:
				crop.set_pixel(x, y, Color(0, 0, 0, 0))
	return crop


## Котик и звезда adaptive-иконки целиком внутри безопасного круга (264 px в центре).
func _check_safe_zone(fg: Image) -> bool:
	var c: float = float(AD_SIZE) * 0.5
	var r: float = float(AD_SAFE) * 0.5
	var bad: int = 0
	for y in AD_SIZE:
		for x in AD_SIZE:
			if fg.get_pixel(x, y).a8 > 8 and Vector2(x + 0.5 - c, y + 0.5 - c).length() > r:
				bad += 1
	print("БЕЗОПАСНАЯ ЗОНА adaptive (круг %d px): %s" % [AD_SAFE, "ok" if bad == 0 else "%d px снаружи" % bad])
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
	f.store_16(0)
	f.store_16(1)
	f.store_16(imgs.size())
	var offset: int = 6 + 16 * imgs.size()
	for i in imgs.size():
		var s: int = imgs[i].get_width()
		f.store_8(0 if s >= 256 else s)
		f.store_8(0 if s >= 256 else s)
		f.store_8(0)
		f.store_8(0)
		f.store_16(1)
		f.store_16(32)
		f.store_32(datas[i].size())
		f.store_32(offset)
		offset += datas[i].size()
	for d in datas:
		f.store_buffer(d)
	f.close()
	print("записан %s (%s px)" % [path, ", ".join(ICO_SIZES.map(func(v: int) -> String: return str(v)))])
	return true
