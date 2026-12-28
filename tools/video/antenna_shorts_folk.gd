extends "res://tools/video/capital_shorts_folk.gd"
## Актёры шортсов «Антенны с котиками» (tools/video/antenna_shorts_director.py) по книге Карла Ротхаммеля
## «Антенны»: те же котики Тим и Кир с прямыми лапками, что в шортсах физики, информатики, робототехники и
## «Капитала», и реквизит радиолюбителя. Нарисовано тем же контуром и в тех же тонах, что реквизит прошлых шортсов:
## провод — медь катушек из выпусков, корпуса — металл построек игры (DB.PAL), столбики и ящики — дерево ярмарки,
## тучка — тот же пушистый рисунок, что у облаков «Звёздного зёрнышка», только серая, а большой пунктирный Кир —
## тем же пунктиром, что котик без имени. Земля на глобусе — та же, что на экране лунохода.

const RADIO_T: Array = [Color("#F48A7A"), Color("#D9483B"), Color("#A8322A")]     ## приёмничек Кира: свет, тело, тень
const COAX: Color = Color("#4E5464")                                                ## кабель в чёрной оплётке
const FERRITE: Color = Color("#3A3440")                                             ## ферритовый стержень пеленгатора
const FOX_T: Array = [Color("#FFB066"), Color("#E8743B"), Color("#B8521E")]         ## «лиса» — рыжий передатчик
const FOX_EAR: Color = Color("#FFC2A8")
const BAG_T: Array = [Color("#C49A68"), Color("#99693E"), Color("#6E4A2A")]         ## рюкзачок «лисы»: кожа
const FINDER_T: Array = [Color("#FFE49A"), Color("#E9B949"), Color("#B0802E")]      ## пеленгатор — жёлтый пластик
const COPPER_T: Array = [Color("#F2A066"), Color("#D9783C"), Color("#9C4F22")]      ## обмотка: свет, медь, щель
const WAVE_RIM: Color = Color("#2F7E86")     ## тень под точками волн: видно и на светлом небе
const DISH_FOCUS: float = 11.0               ## фокус тарелки, px перед мачтой
const RAIN_T: Array = [Color("#F2F4F8"), Color("#D2D7E0"), Color("#A9B0BE"), Color("#858DA0")]   ## тучка
const ZONE_OK: Color = Color("#3FA35B")      ## КСВ в порядке — тот же зелёный, что «да» на табло
const ZONE_MID: Color = Color("#E3B341")
const ZONE_BAD: Color = Color("#D9483B")
## Волновой канал (антенна Яги — Уда) сбоку: [x вдоль траверсы, полудлина элемента], px. Сзади рефлектор (длиннее
## всех), за ним активный вибратор (с коробочкой питания), впереди директоры — чем дальше, тем короче.
const YAGI: Array = [[-24.0, 13.0], [-14.0, 12.0], [-4.0, 11.0], [6.0, 10.0], [15.0, 9.0], [23.0, 8.0]]
## Тучка: кружки [x, y, радиус] в рамке RAIN_BOX; низ плоский.
const RAIN_PUFFS: Array = [[7, 10, 6], [14, 7, 7], [22, 8, 7], [27, 11, 4]]
const RAIN_BOX: Vector2i = Vector2i(32, 15)
const SOUL_KEYS: Array = ["torso", "head_v", "head_h", "snout", "leg_back", "boot_back", "leg_front", "boot_front",
		"arm", "glove", "backpack"]

var _souls: Dictionary = {}


# ------------------------------------------------------------------ ПРИЁМНИК, ТРАНСИВЕР, МИКРОФОН

## Приёмничек в лапке: at — середина корпуса; spin — поворот, ° (0 — антенна торчит вверх, 90 — лежит); rod —
## длина телескопической антенны, px; noise 0…1 — шипит: у динамика мельтешат серые точки; play 1 — играет: шкала
## светится.
func _paint_radio(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face),
			Vector2(float(a.face), 1.0) * a.v("zoom", 1.0))
	var rod: float = roundf(a.v("rod", 12.0))
	if rod >= 1.0:
		_part(cv, [Rect2(3.0, -4.0 - rod, 1.0, rod)], STEEL)
		_part(cv, [Rect2(2.0, -6.0 - rod, 3.0, 2.0)], STEEL)
	_part(cv, [Rect2(-6.0, -4.0, 12.0, 8.0)], RADIO_T[1])
	_fill(cv, [Rect2(-6.0, -4.0, 12.0, 1.0)], RADIO_T[0])
	_fill(cv, [Rect2(-6.0, 3.0, 12.0, 1.0)], RADIO_T[2])
	_fill(cv, [Rect2(-5.0, -2.0, 5.0, 5.0)], CREAM_HI)
	_fill(cv, [Rect2(-4.0, -1.0, 1.0, 1.0), Rect2(-2.0, -1.0, 1.0, 1.0), Rect2(-3.0, 0.0, 1.0, 1.0),
			Rect2(-4.0, 1.0, 1.0, 1.0), Rect2(-2.0, 1.0, 1.0, 1.0)], OUT)
	var play: bool = a.v("play") > 0.5
	_fill(cv, [Rect2(1.0, -2.0, 4.0, 2.0)], AMBER if play else AMBER.darkened(0.45))
	_fill(cv, [Rect2(2.0 + roundf(a.v("tune", 1.0)), -2.0, 1.0, 2.0)], OUT)
	_fill(cv, [Rect2(2.0, 1.0, 2.0, 2.0)], RADIO_T[2].darkened(0.3))
	var noise: float = clampf(a.v("noise"), 0.0, 1.0)
	if noise > 0.01:
		var f: int = int(a.age * 18.0)
		for i in 7:
			var p: Vector2 = Vector2(-9.0 + floorf(_rnd(i + f * 7, 91.0) * 4.0), -5.0 + floorf(_rnd(i + f * 7, 92.0) * 11.0))
			cv.draw_rect(Rect2(p, Vector2.ONE), Color(STEAM[i % 3], noise * (0.55 + 0.45 * _rnd(i + f, 93.0))))


## Трансивер: at — середина низа корпуса. on 1 — включён: в окошке частота (freq, знаков после запятой — dec) и
## шкала сигнала level 0…1 (восемь делений, два последних красные); tx 1 — горит красная лампочка «передача»,
## ok 1 — зелёная. Справа большая ручка настройки: tune — её поворот, °. Не отражается: цифры читаются.
func _paint_rig(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var on: bool = a.v("on", 1.0) > 0.5
	_part(cv, [Rect2(-13.0, -13.0, 26.0, 13.0)], R_METAL)
	_fill(cv, [Rect2(-13.0, -13.0, 26.0, 1.0)], R_HI)
	_fill(cv, [Rect2(-13.0, -1.0, 26.0, 1.0)], R_SHADE)
	_part(cv, [Rect2(-12.0, -12.0, 17.0, 9.0)], R_SCREEN, R_FRAME)
	var lit: int = roundi(clampf(a.v("level"), 0.0, 1.0) * 8.0) if on else 0
	for i in 8:
		var col: Color = (LAMP_PLAY if i < 6 else LAMP_REC) if i < lit else R_SCREEN.lightened(0.12)
		_fill(cv, [Rect2(-11.0 + 2.0 * float(i), -5.0, 1.0, 1.0)], col)
	if on and a.v("freq") > 0.0:
		PixelCanvas.draw_glyphs(cv, Vector2(-11.0, -11.0), _rig_digits(a), AMBER)
	_fill(cv, [Rect2(-11.0, -2.0, 2.0, 1.0), Rect2(-8.0, -2.0, 2.0, 1.0), Rect2(-5.0, -2.0, 2.0, 1.0)], R_SHADE)
	_fill(cv, [Rect2(7.0, -12.0, 2.0, 1.0)], LAMP_REC if a.v("tx") > 0.5 else LAMP_OFF)
	_fill(cv, [Rect2(10.0, -12.0, 2.0, 1.0)], LAMP_PLAY if a.v("ok") > 0.5 else LAMP_OFF)
	var knob: Vector2 = Vector2(9.0, -6.0)
	_disc(cv, knob, 4.0, 4.0, OUT)
	_disc(cv, knob, 3.0, 3.0, R_FRAME)
	_fill(cv, [Rect2(7.0, -8.0, 2.0, 1.0)], R_FRAME.lightened(0.35))
	var mark: Vector2 = knob + Vector2.from_angle(deg_to_rad(a.v("tune") - 90.0)) * 2.0
	_fill(cv, [Rect2(mark.floor(), Vector2.ONE)], R_HI)


func _rig_digits(a: Actor) -> String:
	return String.num(a.v("freq"), int(a.v("dec", 1.0))).left(4)


func _glow_rig(cv: CanvasItem, a: Actor) -> void:
	if a.v("on", 1.0) < 0.5:
		return
	_place(cv, a.at)
	cv.draw_rect(Rect2(-12.0, -12.0, 17.0, 9.0), Color(AMBER, 0.1))
	if a.v("freq") > 0.0:
		PixelCanvas.draw_glyphs(cv, Vector2(-11.0, -11.0), _rig_digits(a), Color(AMBER, 0.45))
	if a.v("tx") > 0.5:
		cv.draw_rect(Rect2(6.0, -13.0, 4.0, 3.0), Color(LAMP_REC, 0.35))
	if a.v("ok") > 0.5:
		cv.draw_rect(Rect2(9.0, -13.0, 4.0, 3.0), Color(LAMP_PLAY, 0.35))


## Ручной микрофон на шнуре: at — середина микрофона (в лапке); шнур — до (x1, y1) px мира, провисает на sag px.
func _paint_mic(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var pts: PackedVector2Array = _sag(a.at.round() + Vector2(0.0, 3.0), Vector2(a.v("x1"), a.v("y1")), a.v("sag", 6.0), 14)
	pc.draw_polyline(pts, OUT, 3.0)
	pc.draw_polyline(pts, COAX, 1.0)
	_place(cv, a.at, a.face)
	_part(cv, [Rect2(-2.0, -3.0, 4.0, 6.0)], R_FRAME)
	_fill(cv, [Rect2(-2.0, -3.0, 4.0, 2.0)], STEEL_D)
	_fill(cv, [Rect2(-1.0, -3.0, 1.0, 1.0), Rect2(1.0, -2.0, 1.0, 1.0)], OUT)
	_fill(cv, [Rect2(2.0, -1.0, 1.0, 2.0)], R_KEY)


## Кабель в чёрной оплётке от at к (x1, y1) px мира, провисает на sag px: от антенны к трансиверу.
func _paint_coax(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var pts: PackedVector2Array = _sag(a.at.round(), Vector2(a.v("x1"), a.v("y1")), a.v("sag", 3.0), 12)
	pc.draw_polyline(pts, OUT, 3.0)
	pc.draw_polyline(pts, COAX, 1.0)


# ------------------------------------------------------------------ ДИПОЛЬ, КСВ, КУСАЧКИ

## Проволочный диполь между двумя столбиками: at — земля посередине; span — между столбиками, px; high — высота
## провода; left, right — длина левой и правой половинок от изолятора в середине (от конца до столбика —
## верёвочка). Кабель — от изолятора вниз к (fx, fy) px мира (fx 0 — без кабеля), провисает на sag px.
func _paint_dipole(cv: CanvasItem, a: Actor) -> void:
	var span: float = roundf(a.v("span", 90.0))
	var high: float = roundf(a.v("high", 34.0))
	var half: float = roundf(span * 0.5)
	var left: float = roundf(a.v("left", half - 6.0))
	var right: float = roundf(a.v("right", half - 6.0))
	var root: Vector2 = a.at.round()
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	if a.v("fx") != 0.0:
		var pts: PackedVector2Array = _sag(root + Vector2(0.0, -high + 2.0), Vector2(a.v("fx"), a.v("fy")), a.v("sag", 5.0), 14)
		pc.draw_polyline(pts, OUT, 3.0)
		pc.draw_polyline(pts, COAX, 1.0)
	_place(cv, root)
	for x in [-half, half]:
		_part(cv, [Rect2(x - 1.0, -high - 4.0, 2.0, high + 4.0)], WOOD[1])
		_fill(cv, [Rect2(x - 1.0, -high - 4.0, 1.0, high + 4.0)], WOOD[0])
	_fill(cv, [Rect2(-half + 1.0, -high, half - left - 3.0, 1.0), Rect2(right + 2.0, -high, half - right - 3.0, 1.0)], TWINE)
	_pc_stroke(pc, PackedVector2Array([Vector2(-left, -high), Vector2(right, -high)]), COPPER)
	_part(cv, [Rect2(-left - 2.0, -high - 1.0, 2.0, 3.0), Rect2(right + 1.0, -high - 1.0, 2.0, 3.0)], CREAM_HI)
	_part(cv, [Rect2(-2.0, -high - 1.0, 4.0, 3.0)], STEEL_D)


## Обрезок провода: at — середина; len — длина, px; spin — поворот, °.
func _paint_scrap(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")), Vector2.ONE)
	var n: float = maxf(1.0, roundf(a.v("len", 3.0)))
	_part(cv, [Rect2(-floorf(n * 0.5), 0.0, n, 1.0)], COPPER)


## Измеритель КСВ — стрелочный прибор: at — низ середины; needle 0…1 — стрелка слева направо (режиссёр ставит
## 1 − 1/КСВ: 0 — идеально). Деления шкалы: зелёные, жёлтые, красные.
func _paint_swr(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	_pc_box(pc, Rect2(-8.0, -2.0, 3.0, 2.0), STEEL_D)
	_pc_box(pc, Rect2(5.0, -2.0, 3.0, 2.0), STEEL_D)
	_pc_box(pc, Rect2(-10.0, -16.0, 20.0, 14.0), STEEL_D)
	pc.draw_rect(Rect2(-9.0, -15.0, 18.0, 10.0), CREAM_HI)
	var pivot: Vector2 = Vector2(0.0, -6.0)
	for i in 7:
		var u: float = float(i) / 6.0
		var p: Vector2 = pivot + Vector2.from_angle(deg_to_rad(-90.0 + (u - 0.5) * 110.0)) * 7.5
		pc.draw_rect(Rect2(p.floor(), Vector2.ONE), ZONE_OK if u < 0.4 else (ZONE_MID if u < 0.7 else ZONE_BAD))
	var k: float = clampf(a.v("needle"), 0.0, 1.0)
	var tip: Vector2 = pivot + Vector2.from_angle(deg_to_rad(-90.0 + (k - 0.5) * 110.0)) * 8.0
	pc.draw_line(pivot, tip, OUT)
	pc.draw_rect(Rect2(-1.0, -7.0, 2.0, 2.0), OUT)
	pc.draw_rect(Rect2(-8.0, -4.0, 2.0, 2.0), COPPER)
	pc.draw_rect(Rect2(6.0, -4.0, 2.0, 2.0), COPPER)


## Кусачки в лапке: at — шарнир; snip 0…1 — сжаты (1 — губки сомкнулись); spin — наклон, °. Ручки — назад
## (против взгляда), губки — вперёд.
func _paint_cutters(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	var open: float = deg_to_rad(30.0 * (1.0 - clampf(a.v("snip"), 0.0, 1.0)))
	var base: Transform2D = Transform2D(deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0), 0.0, a.at.round())
	for s in [-1.0, 1.0]:
		cv.draw_set_transform_matrix(base * Transform2D(s * open * 0.5, Vector2.ZERO))
		_part(cv, [Rect2(-8.0, -1.0, 7.0, 2.0)], RADIO_T[1])
		_part(cv, [Rect2(-1.0, -1.0 if s < 0.0 else 0.0, 5.0, 1.0)], STEEL)
	cv.draw_set_transform_matrix(base)
	_fill(cv, [Rect2(-1.0, -1.0, 2.0, 2.0)], STEEL_D)


# ------------------------------------------------------------------ ОХОТА НА ЛИС

## Пеленгатор в лапках: at — середина коробочки; yaw — поворот ферритовой антенны, ° (0 — стержень поперёк кадра,
## виден во всю длину; 90 — смотрит на зрителя: виден торец); level 0…1 — громкость (четыре огонька мигают с
## морзянкой). На стержне — медная обмотка виток к витку: это антенна.
func _paint_finder(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at, a.face)
	var half: float = roundf(8.0 * absf(cos(deg_to_rad(a.v("yaw")))))
	_part(cv, [Rect2(-1.0, -6.0, 2.0, 3.0)], STEEL_D)
	if half >= 3.0:
		_part(cv, [Rect2(-half, -9.0, half * 2.0, 3.0)], FERRITE)
		var wind: float = half - 1.0
		_fill(cv, [Rect2(-wind, -9.0, wind * 2.0, 3.0)], COPPER_T[1])
		for i in int(wind):
			_fill(cv, [Rect2(-wind + 2.0 * float(i) + 1.0, -9.0, 1.0, 3.0)], COPPER_T[2])
		_fill(cv, [Rect2(-wind, -9.0, wind * 2.0, 1.0)], COPPER_T[0])
	else:
		_part(cv, [Rect2(-2.0, -10.0, 4.0, 4.0)], COPPER_T[1])
		_fill(cv, [Rect2(-2.0, -10.0, 4.0, 1.0)], COPPER_T[0])
		_fill(cv, [Rect2(-1.0, -9.0, 2.0, 2.0)], FERRITE)
	_part(cv, [Rect2(-6.0, -3.0, 12.0, 7.0)], FINDER_T[1])
	_fill(cv, [Rect2(-6.0, -3.0, 12.0, 1.0)], FINDER_T[0])
	_fill(cv, [Rect2(-6.0, 3.0, 12.0, 1.0)], FINDER_T[2])
	var lit: int = roundi(clampf(a.v("level"), 0.0, 1.0) * 4.0)
	_fill(cv, [Rect2(-5.0, -1.0, 6.0, 3.0)], OUT)
	for i in 4:
		var on: Color = LAMP_PLAY if i < 3 else LAMP_REC
		_fill(cv, [Rect2(-4.0 + float(i), 1.0 - float(i) * 0.5, 1.0, 1.0)], on if i < lit else LAMP_OFF)
	_fill(cv, [Rect2(2.0, -1.0, 1.0, 1.0), Rect2(4.0, -1.0, 1.0, 1.0), Rect2(3.0, 0.0, 1.0, 1.0),
			Rect2(2.0, 1.0, 1.0, 1.0), Rect2(4.0, 1.0, 1.0, 1.0)], FINDER_T[2])


func _glow_finder(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5 or a.v("level") < 0.2:
		return
	_place(cv, a.at, a.face)
	cv.draw_rect(Rect2(-5.0, -2.0, 4.0 + 6.0 * clampf(a.v("level"), 0.0, 1.0), 3.0), Color(LAMP_PLAY, 0.25))


## «Лиса» — рыжий передатчик для охоты на лис — в рюкзачке Кира: коробочка с ушками, мордочкой и антенной-прутиком.
## at — середина низа рюкзачка; rise 0…9 — на сколько «лиса» высунулась (0 — торчит только прутик); lamp 1 — горит
## красная лампочка между ушками (лиса в эфире); bag 0 — без рюкзачка; zoom — крупность.
func _paint_fox(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	var y: float = -roundf(clampf(a.v("rise", 9.0), 0.0, 9.0))
	_part(cv, [Rect2(4.0, y - 16.0, 1.0, 9.0)], STEEL)
	_part(cv, [Rect2(3.0, y - 18.0, 3.0, 2.0)], STEEL)
	_part(cv, [Rect2(-5.0, y - 9.0, 3.0, 2.0), Rect2(2.0, y - 9.0, 3.0, 2.0), Rect2(-5.0, y - 7.0, 10.0, 7.0)], FOX_T[1])
	_fill(cv, [Rect2(-4.0, y - 9.0, 1.0, 1.0), Rect2(3.0, y - 9.0, 1.0, 1.0)], FOX_EAR)
	_fill(cv, [Rect2(-5.0, y - 7.0, 10.0, 1.0)], FOX_T[0])
	_fill(cv, [Rect2(-5.0, y - 1.0, 10.0, 1.0)], FOX_T[2])
	_fill(cv, [Rect2(-2.0, y - 3.0, 4.0, 2.0)], CREAM_HI)
	_fill(cv, [Rect2(-3.0, y - 5.0, 1.0, 1.0), Rect2(2.0, y - 5.0, 1.0, 1.0), Rect2(0.0, y - 3.0, 1.0, 1.0)], OUT)
	_fill(cv, [Rect2(-1.0, y - 8.0, 2.0, 1.0)], LAMP_REC if a.v("lamp") > 0.5 else LAMP_OFF)
	if a.v("bag", 1.0) < 0.5:
		return
	_part(cv, [Rect2(-5.0, -9.0, 10.0, 9.0)], BAG_T[1])
	_fill(cv, [Rect2(-5.0, -9.0, 10.0, 2.0)], BAG_T[0])
	_fill(cv, [Rect2(-5.0, -7.0, 10.0, 1.0), Rect2(-5.0, -1.0, 10.0, 1.0)], BAG_T[2])
	_fill(cv, [Rect2(-3.0, -5.0, 6.0, 3.0)], BAG_T[2])
	_fill(cv, [Rect2(-3.0, -5.0, 6.0, 1.0)], BAG_T[0])
	_fill(cv, [Rect2(-1.0, -8.0, 2.0, 2.0)], CREAM_HI)


func _glow_fox(cv: CanvasItem, a: Actor) -> void:
	var y: float = -roundf(clampf(a.v("rise", 9.0), 0.0, 9.0))
	if a.v("hide") > 0.5 or a.v("lamp") < 0.5 or y > -6.0:
		return
	_place(cv, a.at, a.face, a.v("zoom", 1.0))
	cv.draw_rect(Rect2(-2.0, y - 9.0, 4.0, 3.0), Color(LAMP_REC, 0.4))
	cv.draw_rect(Rect2(-1.0, y - 8.0, 2.0, 1.0), LAMP_REC.lightened(0.35))


# ------------------------------------------------------------------ НЕБО: МЕТЕОР, ЛУЧ, ВОЛНЫ

## Метеор: огненная точка летит от at к (x1, y1) (k 0…1 — сколько пролетела) и оставляет след; trail 0…1 —
## ионизированный след ещё светится (от него отражается радио) и гаснет.
func _glow_meteor(cv: CanvasItem, a: Actor) -> void:
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var end: Vector2 = Vector2(a.v("x1"), a.v("y1"))
	var k: float = clampf(a.v("k"), 0.0, 1.0)
	var trail: float = clampf(a.v("trail"), 0.0, 1.0)
	var flying: bool = k > 0.0 and k < 1.0
	var n: int = maxi(1, int(ceilf(a.at.distance_to(end))))
	for i in n + 1:
		var u: float = float(i) / float(n)
		if u > k:
			break
		var hot: float = clampf(1.0 - (k - u) * 4.0, 0.0, 1.0) if flying else 0.0
		var lit: float = maxf(trail * 0.6, hot)
		if lit > 0.02:
			cv.draw_rect(Rect2(a.at.lerp(end, u).round(), Vector2.ONE), Color(WAVE.lerp(Color.WHITE, hot), lit))
	if flying:
		var head: Vector2 = a.at.lerp(end, k).round()
		cv.draw_rect(Rect2(head - Vector2(2.0, 2.0), Vector2(5.0, 5.0)), Color(1.0, 0.93, 0.7, 0.35))
		cv.draw_rect(Rect2(head - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), Color(1.0, 0.97, 0.85, 0.8))
		cv.draw_rect(Rect2(head, Vector2.ONE), Color.WHITE)


## Радиолуч: бегущий пунктир от at к (x1, y1) и дальше к (x2, y2) (x2 0 — одним отрезком); k 0…1 — яркость.
func _glow_beam(cv: CanvasItem, a: Actor) -> void:
	var k: float = clampf(a.v("k", 1.0), 0.0, 1.0)
	if k <= 0.01:
		return
	cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var pts: Array = [a.at, Vector2(a.v("x1"), a.v("y1"))]
	if a.v("x2") != 0.0:
		pts.append(Vector2(a.v("x2"), a.v("y2")))
	var run: float = a.age * a.v("speed", 26.0)
	var dots: PackedVector2Array = PackedVector2Array()
	var walked: float = 0.0
	for j in pts.size() - 1:
		var p0: Vector2 = pts[j]
		var p1: Vector2 = pts[j + 1]
		var n: int = maxi(1, int(ceilf(p0.distance_to(p1))))
		for i in n:
			if fposmod(walked + float(i) - run, 6.0) < 3.0:
				dots.append(p0.lerp(p1, float(i) / float(n)).round())
		walked += float(n)
	_wave_dots(cv, dots, k)


## Точки волны или луча: под каждой — тёмная, чтобы их было видно и на светлом дневном небе.
static func _wave_dots(cv: CanvasItem, dots: PackedVector2Array, k: float) -> void:
	for p in dots:
		cv.draw_rect(Rect2(p + Vector2(0.0, 1.0), Vector2.ONE), Color(WAVE_RIM, k * 0.8))
	for p in dots:
		cv.draw_rect(Rect2(p, Vector2.ONE), Color(WAVE, k))


## Волны от антенны: дужки бегут от at в сторону face (dir — ещё и вверх на столько °), расходятся на ±spread °,
## до reach px; power 0…1 — сила; rate — дужек в секунду на каждую из трёх.
func _glow_waves(cv: CanvasItem, a: Actor) -> void:
	var power: float = clampf(a.v("power", 1.0), 0.0, 1.0)
	if power <= 0.01:
		return
	cv.draw_set_transform(a.at.round(), 0.0, Vector2.ONE)
	var reach: float = a.v("reach", 40.0)
	var spread: float = deg_to_rad(a.v("spread", 30.0))
	var dir: float = (0.0 if a.face > 0 else PI) - deg_to_rad(a.v("dir")) * float(a.face)
	for i in 3:
		var k: float = fposmod(a.age * a.v("rate", 1.6) - float(i) / 3.0, 1.0)
		var r: float = 3.0 + (reach - 3.0) * k
		var steps: int = maxi(3, int(r * spread * 2.0))
		var dots: PackedVector2Array = PackedVector2Array()
		for j in steps + 1:
			var t: float = dir - spread + 2.0 * spread * float(j) / float(steps)
			dots.append((Vector2.from_angle(t) * r).round())
		_wave_dots(cv, dots, power * (1.0 - k * k))


# ------------------------------------------------------------------ АНТЕННЫ

## Волновой канал (антенна Яги — Уда) на мачте, сбоку: at — низ мачты; high — высота траверсы, px; tilt — траверса
## задрана вперёд на столько °; zoom — крупность; face — куда смотрят директоры. Элементы — YAGI.
func _paint_yagi(cv: CanvasItem, a: Actor) -> void:
	var high: float = roundf(a.v("high", 32.0))
	_place(cv, a.at)
	_part(cv, [Rect2(-1.0, -high, 2.0, high)], STEEL_D)
	cv.draw_set_transform_matrix(Transform2D(-deg_to_rad(a.v("tilt")) * float(a.face),
			Vector2(float(a.face), 1.0) * a.v("zoom", 1.0), 0.0, (a.at + Vector2(0.0, -high)).round()))
	var rods: Array = [Rect2(-26.0, -1.0, 51.0, 2.0)]
	for e in YAGI:
		rods.append(Rect2(float(e[0]), -float(e[1]), 1.0, float(e[1]) * 2.0))
	_part(cv, rods, STEEL)
	_fill(cv, [Rect2(-26.0, -1.0, 51.0, 1.0)], CREAM_HI)
	var drv: float = float(YAGI[1][0])
	_part(cv, [Rect2(drv - 1.0, -2.0, 3.0, 4.0)], R_FRAME)
	_part(cv, [Rect2(-2.0, -2.0, 4.0, 4.0)], STEEL_D)


## Параболическая антенна на мачте: at — земля под мачтой; aim — куда смотрит, ° над горизонтом (вперёд по face).
## Зеркало видно сбоку, чашей к цели: толстое посередине, тонкое к краям; облучатель на растяжках — в фокусе,
## перед чашей (DISH_FOCUS px от мачты).
func _paint_parabola(cv: CanvasItem, a: Actor) -> void:
	var root: Transform2D = Transform2D(0.0, Vector2(float(a.face), 1.0) * a.v("zoom", 1.0), 0.0, a.at.round())
	cv.draw_set_transform_matrix(root)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	_pc_stroke(pc, PackedVector2Array([Vector2(0.0, -6.0), Vector2(-6.0, -1.0)]), STEEL_D)
	_pc_stroke(pc, PackedVector2Array([Vector2(0.0, -6.0), Vector2(6.0, -1.0)]), STEEL_D)
	_part(cv, [Rect2(-1.0, -15.0, 2.0, 15.0)], STEEL_D)
	_fill(cv, [Rect2(-1.0, -15.0, 1.0, 15.0)], STEEL)
	cv.draw_set_transform_matrix(root * Transform2D(-deg_to_rad(a.v("aim")), Vector2(0.0, -16.0)))
	var back: PackedVector2Array = PackedVector2Array()
	var bowl: PackedVector2Array = PackedVector2Array()
	for i in 21:
		var y: float = -10.0 + float(i)
		back.append(Vector2(y * y * 0.055 + 1.0, y))
		bowl.append(Vector2(y * y * 0.035 + 4.0, y))
	var shell: PackedVector2Array = back.duplicate()
	for i in 21:
		shell.append(bowl[20 - i])
	_pc_stroke(pc, PackedVector2Array([bowl[1], Vector2(DISH_FOCUS, 0.0)]), STEEL_D)
	_pc_stroke(pc, PackedVector2Array([bowl[19], Vector2(DISH_FOCUS, 0.0)]), STEEL_D)
	_pc_face(pc, shell, DISH_T[1])
	pc.draw_polyline(back.slice(2, 19), DISH_T[2], 1.0)
	pc.draw_polyline(bowl.slice(1, 20), DISH_T[0], 1.0)
	_pc_box(pc, Rect2(-3.0, -2.0, 4.0, 4.0), R_METAL)
	_pc_box(pc, Rect2(DISH_FOCUS - 1.0, -2.0, 3.0, 4.0), R_FRAME)


## Антенна-верша (по-немецки Reusenantenne — «верша»): провода расходятся от изолятора внизу, идут клеткой
## с обручами и сходятся наверху. at — земля под подставкой; high — высота, px; r — радиус клетки; ribs —
## проводов; rings — обручей. Дальние провода темнее и рисуются первыми.
func _paint_cage(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	var high: float = roundf(a.v("high", 40.0))
	var r: float = a.v("r", 7.0)
	var ribs: int = int(a.v("ribs", 6.0))
	var rings: int = int(a.v("rings", 4.0))
	var y0: float = -7.0
	var y1: float = y0 - 8.0
	var y3: float = -high
	var y2: float = y3 + 6.0
	_part(cv, [Rect2(-4.0, -2.0, 8.0, 2.0)], R_FRAME)
	_part(cv, [Rect2(-1.0, -7.0, 2.0, 5.0)], CREAM_HI)
	for layer in 2:
		var front: bool = layer == 1
		for j in rings:
			var y: float = roundf(lerpf(y1, y2, float(j) / float(maxi(1, rings - 1))))
			var arc: PackedVector2Array = _pc_ellipse(Vector2(0.0, y), Vector2(r, maxf(1.0, roundf(r * 0.3))), 0.0,
					0.0 if front else PI, PI if front else TAU)
			pc.draw_polyline(arc, STEEL if front else STEEL_D)
		for i in ribs:
			var t: float = TAU * (float(i) + 0.25) / float(ribs)
			if (sin(t) > 0.0) != front:
				continue
			var x: float = roundf(r * cos(t))
			pc.draw_polyline(PackedVector2Array([Vector2(0.0, y0), Vector2(x, y1), Vector2(x, y2), Vector2(0.0, y3)]),
					COPPER if front else COPPER.darkened(0.4))
	_part(cv, [Rect2(-1.0, y3 - 2.0, 2.0, 2.0)], STEEL_D)


## Штырь на подставке: at — низ подставки; len — длина штыря, px; coil 0…1 — вставлена удлиняющая катушка (штырь
## поднимается на её высоту); ghost — на сколько px выше кончика бежит пунктир «электрической длины».
func _paint_whip(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var rod: float = roundf(a.v("len", 28.0))
	var lift: float = roundf(8.0 * clampf(a.v("coil"), 0.0, 1.0))
	var top: float = -3.0 - lift
	_part(cv, [Rect2(0.0, top - rod, 1.0, rod)], STEEL)
	_part(cv, [Rect2(-1.0, top - rod - 2.0, 3.0, 2.0)], STEEL)
	if lift >= 1.0:
		_spool_draw(cv, Vector2(0.0, -3.0), lift)
	_part(cv, [Rect2(-3.0, -3.0, 6.0, 3.0)], R_FRAME)
	_fill(cv, [Rect2(-3.0, -3.0, 6.0, 1.0)], R_FRAME.lightened(0.3))


func _glow_whip(cv: CanvasItem, a: Actor) -> void:
	var ghost: float = roundf(a.v("ghost"))
	if ghost < 1.0:
		return
	_place(cv, a.at)
	var lift: float = roundf(8.0 * clampf(a.v("coil"), 0.0, 1.0))
	var tip: float = -3.0 - lift - roundf(a.v("len", 28.0)) - 2.0
	var run: float = floorf(a.age * 12.0)
	for i in int(ghost):
		if fposmod(float(i) + run, 4.0) < 2.0:
			cv.draw_rect(Rect2(0.0, tip - 1.0 - float(i), 1.0, 1.0), PLAN)


## Удлиняющая катушка в лапке: at — середина низа; spin — наклон, °.
func _paint_spool(cv: CanvasItem, a: Actor) -> void:
	if a.v("hide") > 0.5:
		return
	cv.draw_set_transform(a.at.round(), deg_to_rad(a.v("spin")) * float(a.face), Vector2(float(a.face), 1.0))
	_spool_draw(cv, Vector2.ZERO, 8.0)


## Катушка высотой h px над base: тёмный каркас и витки меди.
func _spool_draw(cv: CanvasItem, base: Vector2, h: float) -> void:
	_part(cv, [Rect2(base.x - 3.0, base.y - h, 7.0, h)], COIL_BOX)
	var y: float = base.y - h + 1.0
	while y < base.y - 0.5:
		_fill(cv, [Rect2(base.x - 3.0, y, 7.0, 1.0)], COPPER)
		y += 2.0
	_fill(cv, [Rect2(base.x - 3.0, base.y - h, 1.0, h)], Color(1.0, 1.0, 1.0, 0.3))


## Тарелка для 10 ГГц ищет дождь — тучка: at — середина низа; zoom — крупность (растёт, пока тучка собирается);
## rain 0…1 — льёт: капли падают на floor px ниже тучки.
func _paint_raincloud(cv: CanvasItem, a: Actor) -> void:
	var zoom: float = a.v("zoom", 1.0)
	if zoom <= 0.02:
		return
	var rain: float = clampf(a.v("rain"), 0.0, 1.0)
	if rain > 0.01:
		cv.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var floor_y: float = a.v("floor", 40.0)
		var w: float = float(RAIN_BOX.x) * zoom * 0.8
		for i in int(roundf(18.0 * rain)):
			var x: float = a.at.x - w * 0.5 + w * _rnd(i, 61.0)
			var fall: float = fposmod(a.age * 80.0 + _rnd(i, 62.0) * floor_y, floor_y)
			cv.draw_rect(Rect2(Vector2(x, a.at.y - 2.0 + fall).round(), Vector2(1.0, 3.0)), DROP[1])
	_place(cv, a.at + Vector2(0.0, roundf(sin(a.age * 1.3))), 1, zoom)
	cv.draw_texture(_rain_cloud(), Vector2(-float(RAIN_BOX.x) * 0.5, -float(RAIN_BOX.y)))


func _rain_cloud() -> ImageTexture:
	if not _arts.has("raincloud"):
		var img: Image = Image.create(RAIN_BOX.x, RAIN_BOX.y, false, Image.FORMAT_RGBA8)
		for y in RAIN_BOX.y - 1:
			for x in RAIN_BOX.x:
				var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
				var deep: int = 0
				for puff in RAIN_PUFFS:
					var c: Vector2 = Vector2(float(puff[0]), float(puff[1]))
					var r: float = float(puff[2])
					if p.distance_to(c) < r:
						deep = maxi(deep, 1)
					if p.distance_to(c + Vector2(-1.0, -2.0)) < r - 2.0:
						deep = maxi(deep, 2)
					if p.distance_to(c + Vector2(-2.0, -3.0)) < r - 4.0:
						deep = 3
				if deep > 0:
					var tone: int = 3 - deep
					if y >= RAIN_BOX.y - 4:
						tone = 3
					img.set_pixel(x, y, RAIN_T[tone])
		_arts["raincloud"] = ImageTexture.create_from_image(img)
	return _arts["raincloud"]


# ------------------------------------------------------------------ ГЛОБУС

## Глобус на подставке: at — середина низа; spin — поворот, ° (материки бегут); orbit 0…1 — вокруг виден пунктир
## кругосветной дороги сигнала; lap — где на ней сигнал (целые — круги; светится, за шаром прячется).
func _paint_globe(cv: CanvasItem, a: Actor) -> void:
	_place(cv, a.at)
	var r: float = 7.0
	var c: Vector2 = Vector2(0.0, -13.0)
	var orbit: float = clampf(a.v("orbit"), 0.0, 1.0)
	if orbit > 0.01:
		_orbit_dots(cv, c, r, orbit, true)
	_part(cv, [Rect2(-5.0, -2.0, 10.0, 2.0), Rect2(-1.0, -5.0, 2.0, 3.0)], GOLD_D)
	var pc: PixelCanvas = PixelCanvas.live(cv)
	pc.draw_arc(c, r + 2.0, PI * 0.5, PI * 1.5, 18, GOLD, 1.0)
	_disc(cv, c, r + 1.0, r + 1.0, OUT)
	var turn: float = deg_to_rad(a.v("spin"))
	for y in range(-int(r), int(r)):
		for x in range(-int(r), int(r)):
			var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
			if p.length() >= r:
				continue
			var ring: float = sqrt(maxf(0.01, r * r - p.y * p.y))
			var lon: float = asin(clampf(p.x / ring, -1.0, 1.0)) + turn
			var lat: float = p.y / r
			var land: float = sin(lon * 2.0 + 0.6) + 0.7 * sin(lon * 3.0 + lat * 4.0 + 1.0)
			var col: Color = EARTH[1] if land > 0.55 else EARTH[0]
			if absf(lat) > 0.82:
				col = EARTH[2]
			if p.distance_to(Vector2(-r * 0.4, -r * 0.4)) < r * 0.3:
				col = col.lightened(0.25)
			cv.draw_rect(Rect2(c + Vector2(float(x), float(y)), Vector2.ONE), col)
	if orbit > 0.01:
		_orbit_dots(cv, c, r, orbit, false)


func _orbit_dots(cv: CanvasItem, c: Vector2, r: float, alpha: float, back: bool) -> void:
	for i in 24:
		var t: float = TAU * float(i) / 24.0
		if (sin(t) < 0.0) != back:
			continue
		var p: Vector2 = c + _orbit_at(t, r)
		cv.draw_rect(Rect2(p.round(), Vector2.ONE), Color(PLAN, alpha))


func _orbit_at(t: float, r: float) -> Vector2:
	return Vector2(cos(t) * (r + 9.0), sin(t) * 3.5).rotated(-0.25)


func _glow_globe(cv: CanvasItem, a: Actor) -> void:
	if a.v("orbit") <= 0.01 or a.v("dot") < 0.5:
		return
	_place(cv, a.at)
	var r: float = 7.0
	var t: float = PI * 0.5 + TAU * a.v("lap")
	var p: Vector2 = _orbit_at(t, r)
	if sin(t) < 0.0 and absf(p.x) < r + 1.0:
		return
	var at: Vector2 = (Vector2(0.0, -13.0) + p).round()
	cv.draw_rect(Rect2(at - Vector2(2.0, 2.0), Vector2(5.0, 5.0)), Color(WAVE, 0.35))
	cv.draw_rect(Rect2(at - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), WAVE)
	cv.draw_rect(Rect2(at, Vector2.ONE), Color.WHITE)


# ------------------------------------------------------------------ «В ДУШЕ БОЛЬШОЙ»

## Большой пунктирный Кир: силуэт котика (Avatar.layout, look) в zoom раз крупнее — лиловая обводка, едва заметная
## заливка, по краю бежит светлый пунктир. at — ступни; lit 0…1 — яркость. Добавляется раньше Кира: он стоит перед
## своей большой душой.
func _paint_soul(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit", 1.0)
	if lit <= 0.01:
		return
	var zoom: float = roundf(a.v("zoom", 3.0))
	_place(cv, a.at + Vector2(0.0, -11.0 * zoom), a.face)
	var cells: Dictionary = _soul_cells(int(a.v("look", 67.0)))
	for c in cells:
		var o: Vector2 = Vector2(c) * zoom
		cv.draw_rect(Rect2(o, Vector2(zoom, zoom)), Color(GHOST_INK, 0.14 * lit))
		if cells[c]:
			for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				if not cells.has(c + d):
					cv.draw_rect(_side(o, d, zoom), Color(GHOST_INK, lit))
	var lay: Dictionary = Avatar.layout(int(a.v("look", 67.0)), 1, 0.0, 0.0, 0.0, false, false, Avatar.POSE_STAND)
	if fmod(a.age, 2.8) > 0.14:
		for key in ["eye_b", "eye_f"]:
			var e: Rect2 = lay[key]
			cv.draw_rect(Rect2(e.position * zoom, e.size * zoom), Color(GHOST_EYE, lit))


func _glow_soul(cv: CanvasItem, a: Actor) -> void:
	var lit: float = a.v("lit", 1.0)
	if lit <= 0.01:
		return
	var zoom: float = roundf(a.v("zoom", 3.0))
	_place(cv, a.at + Vector2(0.0, -11.0 * zoom), a.face)
	var cells: Dictionary = _soul_cells(int(a.v("look", 67.0)))
	var run: float = floorf(a.age * 8.0)
	for c in cells:
		if cells[c] and fposmod(float(c.x + c.y) - run, 4.0) < 2.0:
			var o: Vector2 = Vector2(c) * zoom
			for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				if not cells.has(c + d):
					cv.draw_rect(_side(o, d, zoom), Color(PLAN, lit))


## Сторона клетки o (размер zoom) со стороны d: полоска в пиксель.
static func _side(o: Vector2, d: Vector2i, zoom: float) -> Rect2:
	if d == Vector2i.UP:
		return Rect2(o, Vector2(zoom, 1.0))
	if d == Vector2i.DOWN:
		return Rect2(o + Vector2(0.0, zoom - 1.0), Vector2(zoom, 1.0))
	if d == Vector2i.LEFT:
		return Rect2(o, Vector2(1.0, zoom))
	return Rect2(o + Vector2(zoom - 1.0, 0.0), Vector2(1.0, zoom))


## Клетки силуэта котика: true — край (по нему бежит пунктир), false — внутри.
func _soul_cells(look: int) -> Dictionary:
	if _souls.has(look):
		return _souls[look]
	var lay: Dictionary = Avatar.layout(look, 1, 0.0, 0.0, 0.0, false, false, Avatar.POSE_STAND)
	var rects: Array = []
	for key in SOUL_KEYS:
		if lay.has(key):
			rects.append(lay[key])
	for key in ["tail", "ear_back", "ear_front"]:
		if lay.has(key):
			rects.append_array(lay[key])
	var inside: Dictionary = {}
	for r in rects:
		for y in range(int((r as Rect2).position.y), int((r as Rect2).end.y)):
			for x in range(int((r as Rect2).position.x), int((r as Rect2).end.x)):
				inside[Vector2i(x, y)] = true
	var cells: Dictionary = {}
	for c in inside:
		var edge: bool = false
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if not inside.has(c + d):
				edge = true
		cells[c] = edge
	_souls[look] = cells
	return cells
