class_name Motion
extends RefCounted
## Кривые отклика. У действия в игре есть контакт, отклик и затухание, а не мгновенная
## смена кадра: постройка «садится», облачко вырастает, ячейка подпрыгивает.
##
## t везде — доля пути от 0 до 1 (за краями прижимается). Смещения округляй до целых
## пикселей (px): пиксельная сетка — ADR-003. При настройке «Меньше глитча и мерцания»
## (GlitchFx.calm) перелётов и отскоков нет — остаётся спокойное торможение.


## Торможение: быстро в начале, мягко в конце.
static func ease_out(t: float) -> float:
	var k: float = 1.0 - clampf(t, 0.0, 1.0)
	return 1.0 - k * k * k


## Разгон: медленно в начале, быстро в конце.
static func ease_in(t: float) -> float:
	var k: float = clampf(t, 0.0, 1.0)
	return k * k * k


## Перелёт: от 0 чуть за 1 и обратно к 1 (over — насколько заходит за край).
static func back(t: float, over: float = 1.7) -> float:
	if GlitchFx.calm:
		return ease_out(t)
	var k: float = clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + (over + 1.0) * k * k * k + over * k * k


## Посадка: от 1 к 0 с одним небольшим отскоком за ноль (в конце ровно 0).
static func settle(t: float) -> float:
	var k: float = clampf(t, 0.0, 1.0)
	if GlitchFx.calm:
		return (1.0 - k) * (1.0 - k)
	return (1.0 - k) * (1.0 - k) * cos(k * PI * 1.5)


## Подскок: 0 → 1 → 0, вверх быстрее, чем вниз (пик на трети пути).
static func pop(t: float) -> float:
	var k: float = clampf(t, 0.0, 1.0)
	return sin(PI * pow(k, 0.63))


## Целые пиксели: смещение не дробит пиксельную сетку.
static func px(v: float) -> float:
	return roundf(v)
