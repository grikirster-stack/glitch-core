extends ScenarioBase
## Плашки «Новый цвет» и волны на телефоне — над головой котика (#1466). Глава 4 на телефоне лёжа
## (1600 × 720, «Размер интерфейса» ×2,5): плашка «Пробная тень» на 33 % высоты и «НОВЫЙ ЦВЕТ» на
## 20 % ложились на котика и тень рядом с ним. На мониторе плашки стоят где стояли.
##  * телефон лёжа ×2,5 и ×2: обе плашки кончаются над головой героя и не заходят под полосу сверху;
##  * монитор 1920 × 1080 ×1: плашки на прежних местах и прежней высоты.

const TITLE := "НОВЫЙ ЦВЕТ: КРАСНЫЙ"
const LINE := "Маяк под красным жжёт теней"
const COUNT := "Цветов найдено: 1 из 7"
const WAVE := "Пробная тень"
const WAVE_SUB := "Тень идёт слева! Свет её гонит. Удар лапой — тоже."


func run() -> void:
	var hud: HUD = UI.hud
	if hud == null:
		ok("есть HUD", false)
		finish()
		return
	var root: Window = get_tree().root
	var size0: Vector2i = root.size
	var scale0: float = UI.ui_scale
	player.invuln = 1.0e9
	stand_in_corridor(3)
	for screen in [[Vector2i(1600, 720), 2.5, "телефон лёжа ×2,5"], [Vector2i(1600, 720), 2.0, "телефон лёжа ×2"]]:
		await _screen(screen[0], screen[1])
		var top: float = hud.hero_top()
		var w: float = hud.size.x
		var disc: Rect2 = hud.discovery_rect(w, TITLE, LINE, COUNT)
		var wave: Rect2 = hud.wave_rect(WAVE, WAVE_SUB, w)
		ok("%s: «Новый цвет» над головой котика" % screen[2], disc.end.y <= top - 2.0 and disc.position.y >= HUD.BANNER_TOP,
				"%s, голова %.0f" % [disc, top])
		ok("%s: плашка волны над головой котика" % screen[2], wave.end.y <= top + 2.0 and wave.position.y >= HUD.BANNER_TOP,
				"%s, голова %.0f" % [wave, top])
	await _screen(Vector2i(1920, 1080), 1.0)
	var w1: float = hud.size.x
	var d1: Rect2 = hud.discovery_rect(w1, TITLE, LINE, COUNT)
	var v1: Rect2 = hud.wave_rect(WAVE, WAVE_SUB, w1)
	var ft: float = round(float(UI.FONT["title"]) * 1.4)
	ok("монитор: «Новый цвет» на прежнем месте и в три строки", is_equal_approx(d1.position.y, hud.size.y * 0.2) and d1.size.y == 92.0, str(d1))
	ok("монитор: плашка волны на прежнем месте", is_equal_approx(v1.position.y, hud.size.y * 0.33 - ft - 6.0), str(v1))
	root.size = size0
	UI.set_ui_scale(scale0, false)
	finish()


func _screen(px: Vector2i, scale: float) -> void:
	get_tree().root.size = px
	UI.set_ui_scale(scale, false)
	if player.camera != null:
		player.camera.reset_smoothing()
		player.camera.global_position = player.global_position
		player.camera.force_update_scroll()
	for i in 3:
		await get_tree().process_frame
