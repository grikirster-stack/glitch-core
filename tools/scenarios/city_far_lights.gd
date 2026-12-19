extends ScenarioBase
## Огни вдали (#1040; docs/city.md, «Огни вдали»): ночью в далёких домах Города котиков горят
## окна, к середине ночи город засыпает.
##  * в маске дальнего плана Города есть окна двух видов — «ночники» и те, что гаснут к
##    середине ночи, — на домах обоих тонов; ночников меньше;
##  * у остальных краёв окон в маске нет;
##  * маска одна и та же от запуска к запуску;
##  * днём «доля ночи» — ноль, от заката к рассвету растёт от нуля до единицы;
##  * небо передаёт её шейдеру: днём 0, ночью — по времени суток;
##  * телефон стоя (#1092): герой выше середины экрана, а горизонт фона держится у земли под
##    ним, как лёжа, — дальние дома и огни не уходят за землю; сдвиг камеры идёт в шейдер.

const BIOMES: Array = [Biomes.MEADOW, Biomes.SNOW, Biomes.MUSHROOM, Biomes.MOUNTAINS, Biomes.HELL]


func run() -> void:
	await wait(0.3)
	var sky: SkyBackdrop = _sky()
	ok("небо мира есть", sky != null)
	if sky == null:
		finish()
		return
	_mask(sky)
	_night()
	await _uniform(sky)
	_portrait(sky)
	finish()


func _sky() -> SkyBackdrop:
	for c in scene.get_children():
		if c is SkyBackdrop:
			return c
	return null


## Сколько пикселей маски img имеют значение v (0…255).
func _count(img: Image, v: int) -> int:
	var n: int = 0
	var data: PackedByteArray = img.get_data()
	for b in data:
		if int(b) == v:
			n += 1
	return n


# ------------------------------------------------------------------ МАСКА

func _mask(sky: SkyBackdrop) -> void:
	var city: Image = sky._bake_far(Biomes.CITY)
	var win: int = SkyBackdrop.FAR_WIN.x * SkyBackdrop.FAR_WIN.y
	var owl_a: int = _count(city, SkyBackdrop.FAR_OWL)
	var owl_b: int = _count(city, SkyBackdrop.FAR_OWL + SkyBackdrop.FAR_ALT_ADD)
	var sleepy_a: int = _count(city, SkyBackdrop.FAR_SLEEPY)
	var sleepy_b: int = _count(city, SkyBackdrop.FAR_SLEEPY + SkyBackdrop.FAR_ALT_ADD)
	var owls: int = (owl_a + owl_b) / win
	var sleepy: int = (sleepy_a + sleepy_b) / win
	print("  [огни вдали] окон в маске Города: ночников %d, засыпающих %d (пикселей %d + %d + %d + %d)" % [owls, sleepy, owl_a, owl_b,
			sleepy_a, sleepy_b])
	ok("в дальнем плане Города есть окна: ночники и те, что гаснут к середине ночи, — на домах обоих тонов",
			owl_a > 0 and owl_b > 0 and sleepy_a > 0 and sleepy_b > 0 and owls + sleepy >= 40, "ночников %d, засыпающих %d" % [owls, sleepy])
	ok("ночников меньше: глубокой ночью город спит", owls >= 6 and owls * 2 <= sleepy, "ночников %d, засыпающих %d" % [owls, sleepy])
	# Значения окон шейдер делит на 40 и различает по половинкам: 4 и 5 — ночники, 4,5 и 5,5 — нет.
	ok("значения окон в маске — те, что различает шейдер", SkyBackdrop.FAR_OWL == 160 and SkyBackdrop.FAR_SLEEPY == 180
			and SkyBackdrop.FAR_ALT_ADD == 40 and sky._mat.shader.code.contains("night_t") and sky._mat.shader.code.contains("lamp"))
	ok("маска одна и та же от запуска к запуску", city.get_data() == sky._bake_far(Biomes.CITY).get_data())
	var lit: Array = []
	for b in BIOMES:
		var img: Image = sky._bake_far(String(b))
		var n: int = 0
		for v in [SkyBackdrop.FAR_OWL, SkyBackdrop.FAR_SLEEPY, SkyBackdrop.FAR_OWL + SkyBackdrop.FAR_ALT_ADD,
				SkyBackdrop.FAR_SLEEPY + SkyBackdrop.FAR_ALT_ADD]:
			n += _count(img, int(v))
		if n > 0:
			lit.append("%s: %d" % [String(b), n])
	ok("у остальных краёв окон вдали нет", lit.is_empty(), str(lit))


# ------------------------------------------------------------------ ДОЛЯ НОЧИ

func _night() -> void:
	var start: float = Balance.NIGHT_START
	var stop: float = Balance.NIGHT_END
	ok("днём и в сумерках доля ночи — ноль", is_zero_approx(SkyBackdrop.night_progress(0.3))
			and is_zero_approx(SkyBackdrop.night_progress(start - 0.01)) and is_zero_approx(SkyBackdrop.night_progress(stop + 0.01)))
	var prev: float = -1.0
	var grows: bool = true
	var steps: int = 20
	var span: float = fposmod(stop - start, 1.0)
	for k in steps:
		var v: float = SkyBackdrop.night_progress(fposmod(start + span * (float(k) + 0.5) / float(steps), 1.0))
		if v <= prev or v <= 0.0 or v >= 1.0:
			grows = false
		prev = v
	ok("от заката к рассвету доля ночи растёт от нуля до единицы — и через полночь",
			grows and SkyBackdrop.night_progress(start) < 0.01 and SkyBackdrop.night_progress(fposmod(stop - 0.001, 1.0)) > 0.98
			and absf(SkyBackdrop.night_progress(fposmod(start + span * 0.5, 1.0)) - 0.5) < 0.01)


# ------------------------------------------------------------------ ШЕЙДЕРУ

func _uniform(sky: SkyBackdrop) -> void:
	var t0: float = Game.time_of_day
	Game.time_of_day = 0.3
	await wait(SkyBackdrop.GRADIENT_CHECK_SEC * 2.0 + 0.1)
	var day: float = float(sky._mat.get_shader_parameter("night_t"))
	Game.time_of_day = 0.85
	await wait(SkyBackdrop.GRADIENT_CHECK_SEC * 2.0 + 0.1)
	var night: float = float(sky._mat.get_shader_parameter("night_t"))
	var want: float = SkyBackdrop.night_progress(Game.time_of_day)
	ok("небо передаёт долю ночи шейдеру: днём ноль, ночью — по времени суток", is_zero_approx(day) and absf(night - want) < 0.03
			and night > 0.3, "днём %.2f, ночью %.2f (ждём %.2f)" % [day, night, want])
	Game.time_of_day = t0


# ------------------------------------------------------------------ ТЕЛЕФОН СТОЯ

## Стоя камера смотрит ниже героя (ViewZoom.portrait_focus). Горизонт фона считался от
## середины экрана и уходил за землю на ~6 клеток: дальних домов и огней стоя не было видно.
func _portrait(sky: SkyBackdrop) -> void:
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	var zoom: float = ViewZoom.DEFAULT
	var sea: float = float(World.SEA_LEVEL * World.TILE)
	var feet: float = sea - 2.0 * float(World.TILE)   # герой на траве чуть выше моря
	var landscape: Vector2 = Vector2(1280, 720)
	var portrait: Vector2 = Vector2(1280, 2844)
	var gaps: Array = []
	for canvas in [landscape, portrait]:
		var view_h: float = canvas.y / zoom
		var focus: float = ViewZoom.portrait_focus(canvas, zoom)
		var hero_on_screen: float = view_h * 0.5 - focus
		var cam_y: float = feet - hero_on_screen
		gaps.append(SkyBackdrop.horizon_y(view_h, cam_y, sea, focus) - hero_on_screen)
	ok("стоя горизонт фона у земли под героем, как лёжа: дальние дома не уходят за землю",
			ViewZoom.portrait_focus(portrait, zoom) > 100.0 and is_zero_approx(ViewZoom.portrait_focus(landscape, zoom))
			and absf(float(gaps[1]) - float(gaps[0])) <= 1.0 and float(gaps[1]) < 24.0,
			"горизонт ниже ног героя: лёжа %.0f px, стоя %.0f px" % [float(gaps[0]), float(gaps[1])])
	sky.sync_focus(portrait, zoom)
	var f_portrait: float = float(sky._mat.get_shader_parameter("focus"))
	sky.sync_focus(landscape, zoom)
	var f_landscape: float = float(sky._mat.get_shader_parameter("focus"))
	ok("небо передаёт шейдеру сдвиг камеры: стоя — как у камеры героя, лёжа — ноль",
			is_equal_approx(f_portrait, ViewZoom.portrait_focus(portrait, zoom)) and is_zero_approx(f_landscape),
			"стоя %.1f, лёжа %.1f" % [f_portrait, f_landscape])
	UI.touch_on = touch0
	sky.sync_focus(get_viewport().get_visible_rect().size, zoom)
