extends RefCounted
## Мимика из шортсов «Звёздного зёрнышка» для котика Avatar.
## Рисуем поверх мордочки. Если респиратор уже нарисован, передай eyes_only.

enum { NONE, BLINK, HAPPY, WOW, SQUINT, SHINE, SING }


static func draw(c: CanvasItem, lay: Dictionary, fur: Color, facing: int, mood: int,
		eyes_only: bool = false) -> void:
	if mood == NONE or not lay.has("cat"):
		return
	# Не заходим на лоб под шапку, усики и очки. У чёрных котиков
	# сомкнутые веки выделяем светлой кромкой.
	var lid := fur.lightened(0.65) if fur.get_luminance() < 0.1 else Avatar.CAT_EYE
	for key in ["eye_b", "eye_f"]:
		# В раскладке уже учтён поворот. Считаем пиксели на мордочке вправо,
		# затем зеркалим вместе со зрачками, бликами и улыбкой.
		var eye := Avatar.mirror(lay[key], facing)
		var x := eye.position.x
		var y := eye.position.y
		var w := eye.size.x + 1.0
		# Верх фильтра прячет нижний ряд ближнего глаза.
		var h := eye.size.y - (1.0 if eyes_only and key == "eye_f" else 0.0)
		match mood:
			BLINK, HAPPY, SING:
				_dot(c, facing, Rect2(x, y, eye.size.x, h), fur)
				var edge := y + (1.0 if mood == BLINK else 2.0)
				var mid := y + (2.0 if mood == BLINK else 1.0)
				_dot(c, facing, Rect2(x, edge, 1, 1), lid)
				_dot(c, facing, Rect2(x + 1, mid, w - 2, 1), lid)
				_dot(c, facing, Rect2(x + w - 1, edge, 1, 1), lid)
			WOW:
				_dot(c, facing, Rect2(x, y, w, h), Avatar.CAT_EYE)
				_dot(c, facing, Rect2(x - 1, y + 1, w + 2, h - 2), Avatar.CAT_EYE)
				_dot(c, facing, Rect2(x, y + 1, w, h - 2), Color.WHITE)
				_dot(c, facing, Rect2(x + w - 2, y + 1, 1, h - 2), Avatar.CAT_EYE)
			SQUINT:
				# Из-под века выглядывает родная радужка.
				_dot(c, facing, Rect2(x, y, eye.size.x, 2), fur)
				_dot(c, facing, Rect2(x, y + 2, w, 1), lid)
			SHINE:
				_dot(c, facing, Rect2(x, y, w, h), Avatar.CAT_EYE)
				_dot(c, facing, Rect2(x, y, 2, 2), Color.WHITE)
				_dot(c, facing, Rect2(x + w - 1, y + h - 1, 1, 1), Color.WHITE)
	if eyes_only:
		return
	var mouth := Avatar.mirror(lay["mouth"], facing)
	var mx := mouth.position.x
	var my := mouth.position.y
	match mood:
		HAPPY, SHINE:
			_dot(c, facing, Rect2(-3, my - 1, 2, 1), Avatar.CAT_PINK)
			_dot(c, facing, Rect2(2, my - 1, 2, 1), Avatar.CAT_PINK)
			_dot(c, facing, Rect2(mx - 2, my - 1, 1, 1), Avatar.CAT_EYE)
			_dot(c, facing, Rect2(mx - 1, my, 2, 1), Avatar.CAT_EYE)
		WOW:
			_dot(c, facing, Rect2(mx - 1, my - 1, 2, 2), Avatar.CAT_EYE)
		SING:
			_dot(c, facing, Rect2(mx - 2, my - 1, 3, 3), Avatar.CAT_EYE)
			_dot(c, facing, Rect2(mx - 1, my + 1, 2, 1), Avatar.CAT_PINK)


static func _dot(c: CanvasItem, facing: int, r: Rect2, color: Color) -> void:
	c.draw_rect(Avatar.mirror(r, facing), color)
