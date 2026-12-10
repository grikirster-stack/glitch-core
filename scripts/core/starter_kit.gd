class_name StarterKit
extends RefCounted
## Стартовый набор героя — данными: что и сколько. Так набор можно и выдать
## (main.give_starter_kit), и сверить с рюкзаком без героя: сервер не хранит героя, который
## ничего не сделал (NetCoop.untouched, #803).
##
## Набор обычной игры и своего мира сервера (файл мира: rules.starter_kit — вместо обычного,
## rules.starter_extra — добавка). У главы кампании набор свой (Mission.give_kit): здесь его нет.

## [[предмет, штук, в рюкзак ли], …] — в том порядке, в каком вещи ложатся герою. «В рюкзак» —
## мимо хотбара (main._kit_backpack).
static func list() -> Array:
	var out: Array = []
	if WorldPack.active():
		# Свой мир сервера: свой стартовый набор (если задан) и добавка к нему.
		var own = WorldPack.data["rules"]["starter_kit"]
		if own is Array:
			for e in own:
				out.append([int(e[0]), int(e[1]), false])
			for e2 in WorldPack.data["rules"]["starter_extra"]:
				out.append([int(e2[0]), int(e2[1]), false])
			return out
		for e3 in WorldPack.data["rules"]["starter_extra"]:
			out.append([int(e3[0]), int(e3[1]), false])
	out.append([IDs.I.LAMP, 3, false])
	out.append([IDs.I.COAL, 6, false])
	out.append([IDs.I.STONE, 4, false])
	out.append([IDs.I.CLAY, 4, false])
	# Панель, дверь и брёвна — в хотбаре. Бревно и есть дроп
	# копки (IDs.I.LOG): если оно лежит только в рюкзаке, добыча докладывается
	# туда, а цифра выбирает лишь хотбар — клиент не может поставить блок.
	# Обшивка, слиток и стекло — в рюкзак. Девятый слот хотбара пуст: новая
	# добыча идёт в руку. Полный хотбар ломал линзу, разбор и «Сложить всё».
	out.append([IDs.I.PANEL, Balance.ROOM_KIT_PANELS, false])
	out.append([IDs.I.DOOR, Balance.ROOM_KIT_DOORS, false])
	out.append([IDs.I.LOG, Balance.STARTER_LOG, false])
	out.append([IDs.I.SHEATH, Balance.ROOM_KIT_SHEATH, true])
	out.append([IDs.I.COPPER_INGOT, Balance.STARTER_COPPER_INGOT, true])
	out.append([IDs.I.GLASS, Balance.STARTER_GLASS, true])
	# Камень и глина — чтобы горелка открылась, когда предмет появится (C1).
	# Медной руды в наборе нет: слиток открывается первым подбором.
	return out


## Сколько чего в наборе: {предмет: штук}.
static func counts() -> Dictionary:
	var out: Dictionary = {}
	for e in list():
		if int(e[1]) > 0:
			out[int(e[0])] = int(out.get(int(e[0]), 0)) + int(e[1])
	return out
