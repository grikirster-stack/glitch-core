class_name Dna
extends RefCounted
## ДНК котика. Владелец, 12.12.2026: «когда ты садишь дерево, оно берёт твоё ДНК, пусть это
## будет пока нашивка, и дерево как-то растёт в зависимости от нашивки посадившего его».
##
## ДНК — одно число: гены лежат в его битах. Гены читаются с нашивки на грудке (Atelier:
## холст 8 × 7, палитра 16 цветов) — from_patch, и с окраса котика — with_coat (#955: «ДНК не
## только с нашивки»). Откуда бы ДНК ни бралась, растению нужно только это число: оно пишется в
## запись растения (сохранение, сеть) и остаётся с деревом, даже когда котик перешил нашивку
## или сменил окрас.
##
## Гены (младшие биты первыми):
##   биты 0–3   главный цвет нашивки — которого вышито больше всех (1…15);
##   биты 4–7   второй цвет (нашивка в один цвет — тот же, что главный);
##   биты 8–11  третий цвет (нет — тот же, что второй);
##   биты 12–17 сколько клеток вышито (1…56);
##   биты 18–20 ширина рисунка в клетках, без единицы (0…7);
##   биты 21–23 высота рисунка, без единицы (0…6);
##   биты 24–26 куда рисунок сдвинут от середины холста: −3…3 клетки, плюс три;
##   биты 27–29 просветы: доля пустых клеток в рамке рисунка, восьмыми (0…7);
##   биты 30–32 пестрота: доля клеток не главного цвета, восьмыми (0…7);
##   биты 33–37 окрас посадившего: номер окраса котика (Avatar.CAT_COATS) плюс один, 0 — гена
##              нет (ДНК записана до гена окраса).
## Ноль — ДНК нет (нашивки нет): растение растёт обычным. Окрас без нашивки ДНК не даёт.
##
## Что гены значат для дерева (PixelFlora.tree, Plant): главный цвет — листва, второй и
## третий — цветки в кроне, опавшие лепестки и ковёр у корней, и цветков тем больше, чем
## пестрее нашивка; чем больше вышито — тем пышнее крона; широкий рисунок — раскидистая
## крона, высокий — вытянутая; рисунок сбоку — дерево клонится в ту же сторону; рисунок с
## дырками — крона с просветами; окрас посадившего — кора (bark).
##
## Класс грузят и тесты в режиме --script: к автозагрузкам он не обращается (Avatar и Atelier —
## не автозагрузки).

const NONE: int = 0
const COLOR_MASK: int = 15
const MASS_SHIFT: int = 12
const WIDE_SHIFT: int = 18
const TALL_SHIFT: int = 21
const LEAN_SHIFT: int = 24
const AIR_SHIFT: int = 27
const VARY_SHIFT: int = 30
const COAT_SHIFT: int = 33
const COAT_MASK: int = 31
## Сколько бит занимают гены: больше — уже не ДНК.
const BITS: int = 38
## Кора дерева с геном окраса: столько от тонов шерсти, остальное — от обычной коры: дерево
## остаётся деревом, а не мелком.
const COAT_BARK: float = 0.55
const LEAN_MID: int = 3
## Крона пышнее или скромнее обычной на столько: от нашивки в одну клетку до вышитой целиком.
const MASS_SCALE: Vector2 = Vector2(0.86, 1.12)
## И шире или уже, выше или ниже — по рамке рисунка.
const BOX_SCALE: Vector2 = Vector2(0.9, 1.1)
## На сколько px клонится крона за клетку сдвига рисунка.
const LEAN_PX: float = 3.0
## Просветов в кроне не больше такой доли (PixelFlora._canopy, holes).
const HOLES_MAX: float = 0.07
## Цветков в кроне: доля занятых мест сетки — у нашивки в один цвет и у самой пёстрой.
const BLOOM_DENS: Vector2 = Vector2(0.24, 0.55)
## В какую сторону темнеет листва: тёмный холодный тон (к нему идут три тени).
const SHADE_V: float = 0.13


## ДНК с нашивки: клетки холста ателье (Atelier.CELLS, 0 — пусто). Пустая нашивка или чужая
## длина — NONE.
static func from_patch(cells: PackedByteArray) -> int:
	if cells.size() != Atelier.CELLS:
		return NONE
	var count: PackedInt32Array = PackedInt32Array()
	count.resize(16)
	var n: int = 0
	var x0: int = Atelier.W
	var x1: int = -1
	var y0: int = Atelier.H
	var y1: int = -1
	var sum_x: float = 0.0
	for i in Atelier.CELLS:
		var v: int = int(cells[i]) & COLOR_MASK
		if v == 0:
			continue
		var x: int = i % Atelier.W
		var y: int = i / Atelier.W
		count[v] += 1
		n += 1
		sum_x += float(x) + 0.5
		x0 = mini(x0, x)
		x1 = maxi(x1, x)
		y0 = mini(y0, y)
		y1 = maxi(y1, y)
	if n == 0:
		return NONE
	# Три самых частых цвета; поровну — раньше тот, что раньше в палитре.
	var top: Array[int] = []
	for _k in 3:
		var best: int = 0
		for v in range(1, 16):
			if not top.has(v) and count[v] > 0 and (best == 0 or count[v] > count[best]):
				best = v
		if best == 0:
			break
		top.append(best)
	while top.size() < 3:
		top.append(top[top.size() - 1])
	var wide: int = x1 - x0 + 1
	var tall: int = y1 - y0 + 1
	var lean: int = clampi(roundi(sum_x / float(n) - float(Atelier.W) * 0.5), -LEAN_MID, LEAN_MID)
	var air: int = clampi(roundi(float(wide * tall - n) / float(wide * tall) * 8.0), 0, 7)
	var vary: int = clampi(roundi(float(n - count[top[0]]) / float(n) * 8.0), 0, 7)
	return top[0] | (top[1] << 4) | (top[2] << 8) | (n << MASS_SHIFT) | ((wide - 1) << WIDE_SHIFT) \
			| ((tall - 1) << TALL_SHIFT) | ((lean + LEAN_MID) << LEAN_SHIFT) | (air << AIR_SHIFT) \
			| (vary << VARY_SHIFT)


## Запись растения с чужой или битой ДНК не принимаем: главный цвет обязан быть, клеток — от
## одной до полного холста. Что не ДНК — NONE.
static func clean(dna: int) -> int:
	if dna <= 0 or dna >= (1 << BITS) or (dna & COLOR_MASK) == 0:
		return NONE
	if color_index(dna, 1) == 0 or color_index(dna, 2) == 0:
		return NONE
	if ((dna >> COAT_SHIFT) & COAT_MASK) > Avatar.CAT_COATS.size():
		return NONE
	var n: int = mass(dna)
	if n < 1 or n > Atelier.CELLS or tall(dna) > Atelier.H or lean(dna) < -LEAN_MID or lean(dna) > LEAN_MID:
		return NONE
	return dna


## ДНК с геном окраса: окрас посадившего (номер в Avatar.CAT_COATS) ложится в биты 33–37.
## ДНК нет (нашивки нет) — и окрасу некуда лечь: NONE. Чужой номер окраса — ген не ставится.
static func with_coat(dna: int, coat_index: int) -> int:
	if dna == NONE:
		return NONE
	var base: int = dna & ~(COAT_MASK << COAT_SHIFT)
	if coat_index < 0 or coat_index >= Avatar.CAT_COATS.size():
		return base
	return base | ((coat_index + 1) << COAT_SHIFT)


## Окрас посадившего (номер в Avatar.CAT_COATS); −1 — гена окраса нет.
static func coat(dna: int) -> int:
	if dna == NONE:
		return -1
	return ((dna >> COAT_SHIFT) & COAT_MASK) - 1


## Кора дерева с этой ДНК: тона обычной коры base (светлый → тёмный), тронутые шерстью
## посадившего — рыжий котик сажает рыжеватое дерево, белый — светлоствольное, как берёзка.
## Гена окраса нет — кора обычная.
static func bark(dna: int, base: PackedColorArray) -> PackedColorArray:
	var c: int = coat(dna)
	if c < 0 or base.is_empty():
		return base
	var fur: Color = Avatar.CAT_COATS[c]["base"]
	var mark: Color = Avatar.CAT_COATS[c]["p1"]
	var out: PackedColorArray = PackedColorArray()
	var n: int = base.size()
	for i in n:
		# Светлые тона коры — от шерсти, тёмные — от её рисунка (полосок, пятен), всё темнее
		# шерсти: ствол в тени кроны.
		var t: float = float(i) / float(maxi(1, n - 1))
		var furry: Color = fur.lerp(mark, t).darkened(0.12 + 0.42 * t)
		out.append(base[i].lerp(furry, COAT_BARK))
	return out


## Номер цвета палитры ателье: k = 0 — главный, 1 — второй, 2 — третий.
static func color_index(dna: int, k: int) -> int:
	return (dna >> (4 * clampi(k, 0, 2))) & COLOR_MASK


static func color(dna: int, k: int) -> Color:
	return Atelier.PALETTE[color_index(dna, k)]


## Сколько клеток вышито.
static func mass(dna: int) -> int:
	return (dna >> MASS_SHIFT) & 63


## Ширина и высота рисунка, клеток.
static func wide(dna: int) -> int:
	return ((dna >> WIDE_SHIFT) & 7) + 1


static func tall(dna: int) -> int:
	return ((dna >> TALL_SHIFT) & 7) + 1


## Сдвиг рисунка от середины холста, клеток: минус — влево.
static func lean(dna: int) -> int:
	return ((dna >> LEAN_SHIFT) & 7) - LEAN_MID


## Доля просветов в рамке рисунка, 0…1.
static func air(dna: int) -> float:
	return float((dna >> AIR_SHIFT) & 7) / 8.0


## Пестрота нашивки: доля клеток не главного цвета, 0…1.
static func vary(dna: int) -> float:
	return float((dna >> VARY_SHIFT) & 7) / 8.0


## Шесть тонов листвы от блика к самой тёмной тени — как палитры PixelFlora.PAL, только из
## одного цвета: два светлее него, он сам и три темнее, к холодной тени.
static func tones(base: Color) -> PackedColorArray:
	var shade: Color = Color.from_hsv(fposmod(base.h + 0.06, 1.0), minf(1.0, base.s * 0.8 + 0.25), SHADE_V)
	var light: Color = Color.from_hsv(base.h, base.s * 0.25, 1.0)
	return PackedColorArray([base.lerp(light, 0.66), base.lerp(light, 0.36), base,
			base.lerp(shade, 0.24), base.lerp(shade, 0.46), base.lerp(shade, 0.66)])


## Тона листвы дерева с этой ДНК.
static func leaf(dna: int) -> PackedColorArray:
	return tones(color(dna, 0))


## Цветки в кроне: второй и третий цвет, каждый — светлый (серединка) и свой (лепестки).
static func bloom(dna: int) -> PackedColorArray:
	var out: PackedColorArray = PackedColorArray()
	for k in [1, 2]:
		var c: Color = color(dna, k)
		out.append(c.lerp(Color.from_hsv(c.h, c.s * 0.25, 1.0), 0.45))
		out.append(c)
	return out


## Сколько цветков в кроне: доля занятых мест сетки (PixelFlora._blossoms) — по пестроте.
static func bloom_density(dna: int) -> float:
	return lerpf(BLOOM_DENS.x, BLOOM_DENS.y, vary(dna))


## Что падает с кроны и лежит ковром у корней: больше листвы (два светлых тона), меньше
## цветков — второго и третьего цвета.
static func petals(dna: int) -> PackedColorArray:
	var leaves: PackedColorArray = leaf(dna)
	return PackedColorArray([leaves[1], leaves[0], leaves[1], color(dna, 1), leaves[2], color(dna, 2)])


## Во сколько раз полуоси кроны больше или меньше обычных: по числу вышитых клеток и по
## рамке рисунка.
static func crown_scale(dna: int) -> Vector2:
	var full: float = float(mass(dna) - 1) / float(Atelier.CELLS - 1)
	var size: float = lerpf(MASS_SCALE.x, MASS_SCALE.y, full)
	var sx: float = lerpf(BOX_SCALE.x, BOX_SCALE.y, float(wide(dna) - 1) / float(Atelier.W - 1))
	var sy: float = lerpf(BOX_SCALE.x, BOX_SCALE.y, float(tall(dna) - 1) / float(Atelier.H - 1))
	return Vector2(size * sx, size * sy)


## На сколько px крона сдвинута вбок (и ствол клонится туда же).
static func lean_px(dna: int) -> float:
	return float(lean(dna)) * LEAN_PX


## Доля просветов в кроне.
static func holes(dna: int) -> float:
	return air(dna) * HOLES_MAX


## ДНК словами — цвета нашивки по убыванию: «красный, жёлтый и белый».
static func words(dna: int) -> String:
	return Tr.shown(words_pack(dna))


## То же для Tr.pack: дерево посадил друг, и цвета он прочтёт на своём языке.
static func words_pack(dna: int) -> String:
	var names: Array = []
	for k in 3:
		var name: String = Tr.word(Atelier.PALETTE_NAMES[color_index(dna, k)])
		if not names.has(name):
			names.append(name)
	if names.size() == 1:
		return names[0]
	if names.size() == 2:
		return Tr.pack("{a} и {b}", {"a": names[0], "b": names[1]})
	return Tr.pack("{a}, {b} и {c}", {"a": names[0], "b": names[1], "c": names[2]})


# ------------------------------------------------------------------ СКРЕЩИВАНИЕ (§ 4.6, #955)

## Гены одним списком для скрещивания: [сдвиг, маска] — в порядке таблицы § 2.
const GENES: Array = [[0, COLOR_MASK], [4, COLOR_MASK], [8, COLOR_MASK], [MASS_SHIFT, 63], [WIDE_SHIFT, 7],
		[TALL_SHIFT, 7], [LEAN_SHIFT, 7], [AIR_SHIFT, 7], [VARY_SHIFT, 7], [COAT_SHIFT, COAT_MASK]]


## Росток из семечка, которое помнит дерево (ItemStack.dna), — помесь дерева tree и посадившего
## planter. Листва (главный цвет) — от одного из них, цветки (второй цвет) — от другого: помесь
## видна сразу. Остальные гены — каждый от кого выпадет. Жребий — salt (клетка посадки): одно
## семечко в одной клетке — то же дерево у хоста и в записи. Одной ДНК нет — вся от другой.
static func cross(tree: int, planter: int, salt: int) -> int:
	tree = clean(tree)
	planter = clean(planter)
	if tree == NONE or planter == NONE or tree == planter:
		return tree if tree != NONE else planter
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([tree, planter, salt])
	var leaf_from_tree: bool = rng.randi() % 2 == 0
	var out: int = 0
	for k in GENES.size():
		var shift: int = int(GENES[k][0])
		var mask: int = int(GENES[k][1])
		var from_tree: bool = rng.randi() % 2 == 0
		if k == 0:
			from_tree = leaf_from_tree
		elif k == 1:
			from_tree = not leaf_from_tree
		out |= (((tree if from_tree else planter) >> shift) & mask) << shift
	var child: int = clean(out)
	return child if child != NONE else tree


## Значок памяти семечка в правом верхнем углу ячейки r (ItemStack.dna, § 4.6): квадратик цвета
## листвы дерева и квадратик цвета его цветков в тёмной рамке — видно, что это семечко «того
## самого» дерева и что оно не сложится с обычными. k — размер пикселя значка.
static func draw_mark(canvas: CanvasItem, r: Rect2, dna: int, k: float = 2.0) -> void:
	if clean(dna) == NONE:
		return
	var at: Vector2 = Vector2(r.end.x - 6.0 * k - 2.0, r.position.y + 2.0).floor()
	canvas.draw_rect(Rect2(at, Vector2(6.0 * k, 4.0 * k)), Color(0.05, 0.06, 0.08, 0.9))
	canvas.draw_rect(Rect2(at + Vector2(k, k * 0.5), Vector2(2.0 * k, 3.0 * k)), color(dna, 0))
	canvas.draw_rect(Rect2(at + Vector2(3.0 * k, k), Vector2(2.0 * k, 2.0 * k)), color(dna, 1))
