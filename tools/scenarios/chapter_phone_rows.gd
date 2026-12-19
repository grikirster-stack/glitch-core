extends "res://tools/scenarios/campaign_common.gd"
## Телефон, глава: строка этапа не ложится на плашку (#830, прогон первой главы на телефоне
## 19.12). Стоя раскладка HUD ставила строку этапа («Бабушка Мурлыка рядом…») под карточку — в
## ряд, оставленный под плашку («[E] — Поговори с Бабушкой Мурлыкой»): плашка встаёт позже и
## рисовалась поверх строки.
##  * пять экранов телефона (как phone_plate), по-русски и по-английски: строка этапа, карточка,
##    плашка и хотбар не накрывают друг друга;
##  * плашка и карточка на месте, а строка этапа на экране стоя есть — над карточкой.

## Экраны телефона: холст, масштаб интерфейса, во сколько раз крупнее кнопки, имя.
const SCREENS: Array = [[Vector2(1280, 720), 1.0, 1.0, "лёжа 16:9"], [Vector2(1600, 720), 1.0, 1.1, "лёжа 20:9"],
		[Vector2(1600, 720), 1.0, 1.3, "лёжа 20:9, маленький телефон"],
		[Vector2(1280, 720), 1.0, 1.3, "лёжа 16:9, маленький телефон"], [Vector2(1280, 2844), 2.5, 1.0, "стоя"]]
const PORTRAIT: String = "стоя"

var tc: TouchControls = null
var hud: HUD = null


func run() -> void:
	tc = get_tree().get_first_node_in_group("touch_controls")
	hud = UI.hud
	if tc == null or hud == null:
		ok("есть сенсорное управление и HUD", false)
		finish()
		return
	var scale0: float = UI.ui_scale
	var k0: float = tc.force_k
	var m: Mission = start_chapter("postcard")
	if m == null:
		ok("первая глава запустилась", false)
		finish()
		return
	tc.set_enabled(true)
	player.global_position = m.action_point("table")
	player.vel = Vector2.ZERO
	for lang in [Tr.SOURCE, "en"]:
		Tr.set_language(lang, false)
		# Подсказка этапа и плашка пересчитываются раз в несколько кадров.
		await wait(0.6)
		ok("%s: у Бабушки — плашка с [E] и строка этапа главы" % lang, hud.tutorial_text != ""
				and hud.hint_text != "", "строка «%s», плашка «%s»" % [hud.tutorial_text, hud.hint_text])
		for screen in SCREENS:
			_check(screen, lang)
	Tr.set_language(Tr.SOURCE, false)
	UI.ui_scale = scale0
	hud.size = get_viewport().get_visible_rect().size / scale0
	tc.force_k = k0
	tc._relayout()
	hud._lay_sig = -1
	finish()


## Раскладка HUD на экране screen: строка этапа ни с чем внизу не пересекается.
func _check(screen: Array, lang: String) -> void:
	var canvas: Vector2 = screen[0]
	var scale: float = float(screen[1])
	UI.ui_scale = scale
	hud.size = canvas / scale
	tc.force_k = float(screen[2])
	tc._layout_team = tc._team_rows()
	tc._layout(canvas)
	hud._lay_sig = -1
	hud.layout_rect("hint")
	var lay: Dictionary = hud._lay
	var status: Rect2 = lay.get("status", Rect2())
	var clash: PackedStringArray = PackedStringArray()
	for key in ["hint", "card", "hotbar"]:
		var r: Rect2 = lay.get(key, Rect2())
		if status.has_area() and r.has_area() and status.intersects(r):
			clash.append(key)
	var what: String = "строка %s, плашка %s, карточка %s, хотбар %s; накрывает: %s" % [str(status),
			str(lay.get("hint", Rect2())), str(lay.get("card", Rect2())), str(lay.get("hotbar", Rect2())),
			", ".join(clash)]
	ok("%s, %s: плашка и карточка на экране, строка этапа их не накрывает" % [screen[3], lang],
			(lay.get("hint", Rect2()) as Rect2).has_area() and (lay.get("card", Rect2()) as Rect2).has_area()
			and clash.is_empty(), what)
	if String(screen[3]) == PORTRAIT:
		ok("%s, %s: строка этапа на экране — над карточкой" % [screen[3], lang], status.has_area()
				and status.end.y <= (lay.get("card", Rect2()) as Rect2).position.y + 0.5, what)
