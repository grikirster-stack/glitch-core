extends ScenarioBase
## Лента: оповещение, которому не хватило строки, ждёт показа (#908).
## На телефоне в верхней полосе видно развёрнутое оповещение и одно-два последних. Короткие
## строки посередине пачки — ход цены у заказа почты, «+3 рыбки» и «Запись легла.» на рассвете —
## гасли через пять секунд, не показавшись ни разу, а строку прошлого нажатия E следующее сгоняло
## через долю секунды (прогон почты на телефоне, декабрь 2026).
##  * телефон, длинное и три коротких разом: всем в полосе места нет, но в ленте побывало каждое,
##    и каждое короткое — не меньше NOTE_TTL секунд;
##  * телефон, шесть коротких разом: показаны все шесть;
##  * два длинных разворачиваются по очереди, старшее первым, каждое — на своё время чтения;
##  * строку согнали с экрана через треть секунды (второе нажатие E) — она возвращается;
##  * строка, которой место досталось, а хвост ушёл за «…», ждёт, пока её не покажут целиком;
##  * повтор тех же слов очереди не ждёт: шесть одинаковых коротких уходят за NOTE_TTL секунд,
##    четыре одинаковых длинных читают вместе; другая строка за повторами ждёт, как ждала;
##  * оповещение, которому строка так и не досталась, ждёт не дольше NOTE_WAIT_MAX;
##  * рассвет двора на ярмарке — десять строк разом: на телефоне и на ПК каждую успели прочесть, итог
##    вражды тоже (раньше лента помнила шесть, и первые четыре пропадали, не показавшись);
##  * сообщение длиннее трёх рядов — по частям, предложениями: на телефоне (лёжа и стоя) и на ПК прочитано
##    целиком и по порядку, слова в кавычках не разрезаны, значок у первой части; хост поправил реплику —
##    прежних слов в ленте нет, сколько бы частей ни было;
##  * ПК: вся пачка видна сразу и гаснет вместе, как раньше;
##  * ленте нет места (окно проверки) или HUD спрятан (редактор карты) — строки гаснут за
##    NOTE_TTL секунд, как раньше;
##  * экран полёта котолёта закрывает ленту — время строк не идёт: сказанное посреди полёта читают после посадки.
## Время ленты идёт шагами STEP через HUD._age_notes — тем же, чем его двигает кадр игры; в конце
## пачка на экране телефона живёт настоящими кадрами.

## Шаг времени ленты, с. Кадр игры — 1/60 с; здесь крупнее, чтобы сорок секунд ленты не ждать.
const STEP: float = 0.1
## Телефон лёжа 20:9 при 250 %: холст, масштаб интерфейса, во сколько раз крупнее кнопки.
const PHONE: Vector2 = Vector2(1600, 720)
const PHONE_SCALE: float = 2.5
const PHONE_K: float = 1.1
const DESK: Vector2 = Vector2(1280, 720)
const TALL: Vector2 = Vector2(1080, 2400)
## Окно, в котором ленте нет места: такое у проверки на CI.
const TINY: Vector2 = Vector2(64, 64)
const LONG_A: String = "Заказ для края «Снег»: тридцать брёвен и двадцать досок. Платят сорок рыбок, если ракета улетит до рассвета"
const LONG_B: String = "Зелье варят в котле: налей воды, положи гриб и лунную траву, разожги под котлом огонь и жди до утра"
const SHORTS: Array = ["Цена растёт", "+3 рыбки", "Запись легла.", "Ракета в пути", "Уголь × 5", "Письмо в ящике"]
## Сообщение длиннее трёх рядов: части по предложениям, ни одна не обрывается, порядок прежний.
const LONG_HIRE: String = "Котик-ниндзя вспомнил своё имя! Уголёк остался работать: собирает плоды у корзины. Первая смена — даром, дальше — рыбка за смену из копилки. Кто чем занят и где затор — в журнале, вкладка «Хозяйство»."
const LONG_MAIL: String = "Почтовая ракета вернулась: 7 рыбок. Письмо из Снега: «Уголёк передаёт привет! Он катается на санках с горки у курорта.» Почтовый ящик полон. Забери рыбок или освободи место в копилке рядом."
## Короткое по счёту знаков, но в одну строку полосы телефона основным кеглем не влезает.
const WIDE: String = "Давно не возили — платят больше."
## Строка, которую повторяют: тап за тапом по клетке, до которой не достать.
const REPEAT: String = "Далеко: подойди ближе"
## Рассвет третьего дня, как его говорит игра: двор на ярмарке, идёт вражда, котёнок на крыше.
const DAWN: Array = [
	"+3 рыбки — всего 6 (лавка героя в меню)",
	"Вражда · очки 24–18 · победы 1–0. Выбери дело на завтра в журнале.",
	"Запись легла.",
	"Подарок рассвета ждёт! Нажми [P] и выбери одно из трёх.",
	"День 3. Тени стали хитрее.",
	"Лавка в Мурграде: сегодня фонарик-светлячок за 4 рыбки. Хозяин — Уголёк-разведчик.",
	"За день: рыбок +3 · выкопано 40.",
	"Хозяйство за день 2: +6 рыбок — прилавок 3, рыбалка 5, работникам −2. Рекорд — +7.",
	"Под колокольчиком у Большого дерева что-то светится. Загляни!",
	"Мяу-мяу! Вареник залез на крышу и боится слезть. Бабушка Мурлыка зовёт на помощь!",
]

var tc: TouchControls = null
var hud: HUD = null


func run() -> void:
	tc = get_tree().get_first_node_in_group("touch_controls")
	hud = UI.hud
	if tc == null or hud == null:
		ok("есть сенсорное управление и HUD", false)
		finish()
		return
	var invuln0: float = player.invuln
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	clear_input()
	await wait(0.3)
	var scale0: float = UI.ui_scale
	var touch0: bool = tc.enabled
	var k0: float = tc.force_k
	_phone_pack()
	_phone_six()
	_long_turns()
	_pushed_out()
	_cut_row()
	_repeats()
	_wait_limit()
	_dawn("телефон", PHONE, PHONE_SCALE, true)
	_dawn("ПК", DESK, 1.0, false)
	_long_parts("телефон лёжа", PHONE, PHONE_SCALE, true)
	_long_parts("телефон стоя", TALL, PHONE_SCALE, true)
	_long_parts("ПК", DESK, 1.0, false)
	_fixed_words()
	_desk()
	_no_room()
	_hidden()
	await _behind_stars()
	await _phone_frames()
	# Экран — как был.
	hud.clear_notes()
	UI.ui_scale = scale0
	hud.size = get_viewport().get_visible_rect().size / scale0
	tc.force_k = k0
	tc._relayout()
	hud._lay_sig = -1
	tc.set_enabled(touch0)
	player.invuln = invuln0
	finish()


# ------------------------------------------------------------------ ТЕЛЕФОН

func _phone_pack() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	var long_a: String = _say(LONG_A)
	var shorts: Array = _say_all(SHORTS.slice(0, 3))
	var first: Array = _in_feed()
	var need: float = HUD.note_need(long_a)
	var res: Dictionary = _live(HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL_MAX)
	var shown: Dictionary = res["shown"]
	ok("телефон, длинное и три коротких разом: длинное развёрнуто, всем четырём в полосе места нет",
			first.has(long_a) and first.size() < 4 and need > 0.0, "в первом кадре %d из 4: %s" % [first.size(), str(first)])
	ok("в ленте побывало каждое из четырёх, каждое короткое — не меньше %.0f с" % HUD.NOTE_TTL,
			shown.has(long_a) and _least(shown, shorts) >= HUD.NOTE_TTL - STEP * 1.5, _seconds(shown))
	ok("длинное развёрнуто, пока его читают, — %.1f с" % need,
			float((res["read"] as Dictionary).get(long_a, 0.0)) >= need - STEP * 1.5, _seconds(res["read"]))
	# Хуже раскладки нет: полоса показывает оповещения по одному.
	var worst: float = need + HUD.NOTE_TTL * 3.0
	ok("лента не копит: опустела не позже, чем если бы показывала по одному, — %.1f с" % worst,
			float(res["empty"]) > 0.0 and float(res["empty"]) <= worst + STEP * 2.0, "опустела на %.1f с" % float(res["empty"]))


func _phone_six() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	var said: Array = _say_all(SHORTS)
	var first: Array = _in_feed()
	var res: Dictionary = _live(HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL_MAX)
	var shown: Dictionary = res["shown"]
	ok("телефон, шесть коротких разом: в полосе видно не все — свежее и рядом с ним",
			first.size() >= 1 and first.size() < 6 and first.has(said[5]), "в первом кадре %d из 6: %s" % [first.size(), str(first)])
	ok("показаны все шесть, каждое — не меньше %.0f с" % HUD.NOTE_TTL,
			_least(shown, said) >= HUD.NOTE_TTL - STEP * 1.5, _seconds(shown))
	ok("шесть коротких не висят дольше, чем по одному: лента пуста за %.0f с" % (HUD.NOTE_TTL * 6.0),
			float(res["empty"]) > 0.0 and float(res["empty"]) <= HUD.NOTE_TTL * 6.0 + STEP * 2.0,
			"опустела на %.1f с" % float(res["empty"]))


## Два длинных и короткое: длинные разворачиваются по очереди, старшее первым (как и до правки).
func _long_turns() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	var long_a: String = _say(LONG_A)
	var long_b: String = _say(LONG_B)
	var short: String = _say(String(SHORTS[0]))
	var rows_a: int = _rows_of(long_a)
	var cut: bool = _cut(long_a)
	var res: Dictionary = _live(HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL_MAX * 2.0)
	var read: Dictionary = res["read"]
	ok("два длинных и короткое: старшее развёрнуто целиком, в несколько строк и без «…»",
			rows_a >= 2 and not cut and fits_feed(long_a) and fits_feed(long_b), "строк %d, обрезано: %s" % [rows_a, cut])
	ok("длинные разворачиваются по очереди, старшее первым, каждое — на своё время чтения",
			res["turns"] == [long_a, long_b]
			and float(read.get(long_a, 0.0)) >= HUD.note_need(long_a) - STEP * 1.5
			and float(read.get(long_b, 0.0)) >= HUD.note_need(long_b) - STEP * 1.5, _seconds(read))
	ok("короткое за двумя длинными дождалось своей строки — не меньше %.0f с на экране" % HUD.NOTE_TTL,
			float((res["shown"] as Dictionary).get(short, 0.0)) >= HUD.NOTE_TTL - STEP * 1.5, _seconds(res["shown"]))


## Второе нажатие E через треть секунды: строку первого сгоняют две новые.
func _pushed_out() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	var first: String = _say(String(SHORTS[0]))
	var before: Dictionary = _live(0.3)
	_say_all(SHORTS.slice(1, 3))
	var pushed: bool = not _in_feed().has(first)
	var res: Dictionary = _live(HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL_MAX)
	var was: float = float((before["full"] as Dictionary).get(first, 0.0))
	var total: float = was + float((res["full"] as Dictionary).get(first, 0.0))
	ok("строку согнали с экрана через треть секунды — она возвращается: на экране не меньше %.1f с" % HUD.note_show(first),
			pushed and was > 0.0 and was < HUD.note_show(first) and total >= HUD.note_show(first) - STEP * 0.5,
			"согнали: %s, до того %.1f с, всего %.1f с" % [pushed, was, total])


## Свежее короткое развёрнуто, а строке под ним в одну строку не влезть: хвост за «…».
func _cut_row() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	var wide: String = _say(WIDE)
	_say(String(SHORTS[1]))
	var cut: bool = _cut(wide)
	var res: Dictionary = _live(HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL_MAX)
	var full: float = float((res["full"] as Dictionary).get(wide, 0.0))
	ok("строка с хвостом за «…» ждёт, пока её не покажут целиком, — не меньше %.1f с" % HUD.note_show(wide),
			cut and HUD.note_need(wide) == 0.0 and full >= HUD.note_show(wide) - STEP * 0.5,
			"обрезана в первом кадре: %s, целиком на экране %.1f с, всего в ленте %.1f с" % [cut, full,
			float((res["shown"] as Dictionary).get(wide, 0.0))])


## Одна и та же строка несколько раз: повтору своя очередь не нужна — его читают вместе с тем,
## что уже на экране. Замер до правки: шесть одинаковых коротких — лента пуста через 15,3 с.
func _repeats() -> void:
	var long_wait: float = HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL_MAX
	# Шесть тапов разом.
	_screen(PHONE, PHONE_SCALE, true)
	for n in 6:
		_say(REPEAT)
	var six: Dictionary = _live(long_wait)
	# Три тапа через секунду: у каждой строки свои пять секунд.
	_screen(PHONE, PHONE_SCALE, true)
	_say(REPEAT)
	_live(1.0)
	_say(REPEAT)
	_live(1.0)
	_say(REPEAT)
	var spaced: Dictionary = _live(long_wait)
	ok("повтор своей очереди не ждёт: шесть одинаковых коротких разом уходят за %.0f с, три через секунду — за %.0f с после последнего" % [
			HUD.NOTE_TTL, HUD.NOTE_TTL], absf(float(six["empty"]) - HUD.NOTE_TTL) <= STEP * 1.5
			and absf(float(spaced["empty"]) - HUD.NOTE_TTL) <= STEP * 1.5,
			"разом — %.1f с, через секунду — %.1f с" % [float(six["empty"]), float(spaced["empty"])])
	# Другая строка между повторами: ей места нет, и она ждёт, как ждала.
	_screen(PHONE, PHONE_SCALE, true)
	_say(REPEAT)
	var other: String = _say(String(SHORTS[1]))
	_say(REPEAT)
	_say(REPEAT)
	var hidden: bool = not _in_feed().has(other)
	var mixed: Dictionary = _live(long_wait)
	ok("другая строка за повторами ждёт своей строки, как ждала, — не меньше %.0f с на экране" % HUD.NOTE_TTL,
			hidden and float((mixed["full"] as Dictionary).get(other, 0.0)) >= HUD.NOTE_TTL - STEP * 1.5,
			"не было в первом кадре: %s; %s; лента пуста на %.1f с" % [hidden, _seconds(mixed["full"]), float(mixed["empty"])])
	# Четыре нажатия E у постройки с длинным ответом: читают один раз.
	_screen(PHONE, PHONE_SCALE, true)
	var long_a: String = ""
	for n in 4:
		long_a = _say(LONG_A)
	var longs: Dictionary = _live(long_wait)
	var ttl: float = HUD.note_ttl(long_a)
	ok("четыре одинаковых длинных читают вместе, а не по очереди: лента пуста за %.0f с" % ttl,
			absf(float(longs["empty"]) - ttl) <= STEP * 1.5
			and float((longs["read"] as Dictionary).get(long_a, 0.0)) >= HUD.note_need(long_a) - STEP * 1.5,
			"опустела на %.1f с, читали %.1f с" % [float(longs["empty"]), float((longs["read"] as Dictionary).get(long_a, 0.0))])


## Свежие не гаснут — как если бы их сменяли новые: старому строка так и не достаётся.
func _wait_limit() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	var old: String = _say("Старое оповещение")
	_say_all(SHORTS.slice(0, 3))
	var hidden: bool = not _in_feed().has(old)
	var state: Dictionary = {"gone": -1.0}
	var keep := func(t: float) -> void:
		var there: bool = false
		for note in hud.notes:
			if String(note["text"]) == old:
				there = true
			else:
				note["ttl"] = HUD.NOTE_TTL
		if not there and float(state["gone"]) < 0.0:
			state["gone"] = t
	var res: Dictionary = _live(HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL + 1.0, keep)
	var want: float = HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL
	ok("оповещение, которому строка так и не досталась, ждёт не дольше %.0f с и гаснет: лента старое не копит" % HUD.NOTE_WAIT_MAX,
			hidden and not (res["shown"] as Dictionary).has(old) and absf(float(state["gone"]) - want) <= 0.5,
			"не было в первом кадре: %s; исчезло на %.1f с, ждали %.1f" % [hidden, float(state["gone"]), want])


## Рассвет: десять строк разом. Короткую видно целиком не меньше, чем её читают, длинную — развёрнутой.
func _dawn(name: String, canvas: Vector2, ui: float, touch: bool) -> void:
	_screen(canvas, ui, touch)
	var said: Array = _say_all(DAWN)
	_in_feed()   # раскладка кадра: сколько строк на экране сразу
	var rows: int = (hud._lay.get("note_lines", []) as Array).size()
	var res: Dictionary = _live(HUD.NOTE_WAIT_MAX + HUD.NOTE_TTL_MAX)
	var missed: Array = []
	for line in said:
		var want: float = maxf(HUD.note_need(line), HUD.note_show(line))
		var got: float = float((res["read"] if HUD.note_need(line) > 0.0 else res["full"] as Dictionary).get(line, 0.0))
		if got < want - STEP * 1.5:
			missed.append("%s — %.1f из %.1f с" % [line, got, want])
	ok("рассвет, %s: десять строк разом — каждую успели прочесть, итог вражды тоже" % name, missed.is_empty(),
			" | ".join(PackedStringArray(missed)))
	ok("рассвет, %s: на экране не больше %d строк ленты, остальные ждут" % [name, HUD.NOTE_ROWS_DESK],
			rows > 0 and rows <= HUD.NOTE_ROWS_DESK, "строк %d" % rows)
	print("  ЗАМЕР рассвет, %s: лента опустела через %.1f с" % [name, float(res["empty"])])


# ------------------------------------------------------------------ ДЛИННЕЕ ТРЁХ РЯДОВ

func _long_parts(name: String, canvas: Vector2, scale: float, touch: bool) -> void:
	var wrong: PackedStringArray = []
	var counts: PackedStringArray = []
	for text: String in [LONG_HIRE, LONG_MAIL]:
		_screen(canvas, scale, touch)
		hud.notify(text, Color.WHITE, IDs.I.WORK_BASKET)
		var parts: Array = note_texts()
		var icons: Array = hud.notes.map(func(n: Dictionary) -> int: return int(n["icon"]))
		counts.append(str(parts.size()))
		if " ".join(PackedStringArray(parts)) != HUD.device_words(text) or parts.size() < 2:
			wrong.append("части: %s" % " / ".join(PackedStringArray(parts)))
		if icons.count(IDs.I.WORK_BASKET) != 1 or icons[0] != IDs.I.WORK_BASKET:
			wrong.append("значки %s" % str(icons))
		for part: String in parts:
			if part.count("«") != part.count("»"):
				wrong.append("разрезаны кавычки: %s" % part)
		var res: Dictionary = _live(HUD.NOTE_WAIT_MAX)
		var full: Dictionary = res["full"]
		for part: String in parts:
			if float(full.get(part, 0.0)) < maxf(HUD.note_need(part), HUD.note_show(part)) - STEP * 1.5:
				wrong.append("не прочитано: %s — %.1f с" % [part, float(full.get(part, 0.0))])
		if res["turns"] != parts.filter(func(p: String) -> bool: return HUD.note_need(p) > 0.0):
			wrong.append("порядок: %s" % str(res["turns"]))
	ok("%s: сообщение длиннее трёх рядов прочитано целиком, частями по порядку" % name, wrong.is_empty(),
			"частей %s; %s" % [", ".join(counts), " | ".join(wrong)])


## Реплику чата поправил хост: в ленте только новые слова, даже если прежние легли двумя частями.
func _fixed_words() -> void:
	_screen(TALL, PHONE_SCALE, true)
	hud.notify("Аня: Привет", Color.WHITE)
	hud.notify(LONG_HIRE, Color.WHITE)
	hud.notify("Борис: Мяу", Color.WHITE)
	var before: int = hud.notes.size()
	var fixed: bool = hud.replace_note(LONG_HIRE, "Аня: мур-мур")
	ok("поправили сообщение из нескольких частей — прежних слов в ленте нет, соседние строки целы",
			fixed and before > 3 and note_texts() == ["Аня: Привет", "Аня: мур-мур", "Борис: Мяу"], "было %d: %s" % [before, str(note_texts())])
	ok("предложения: сокращение, тире после реплики и слова в кавычках — не граница", HUD.sentences(
			"Снежок: 8 очк. за смену. «Мяу! Держи.» — сказал он. +3 рыбки! Дальше…") == PackedStringArray(
			["Снежок: 8 очк. за смену.", "«Мяу! Держи.» — сказал он.", "+3 рыбки!", "Дальше…"]))


# ------------------------------------------------------------------ КАК РАНЬШЕ

func _desk() -> void:
	_screen(DESK, 1.0, false)
	var said: Array = _say_all(SHORTS)
	var first: Array = _in_feed()
	var res: Dictionary = _live(HUD.NOTE_TTL * 3.0)
	ok("ПК: шесть коротких видны сразу и гаснут вместе за %.0f с, как раньше" % HUD.NOTE_TTL,
			first.size() == said.size() and absf(float(res["empty"]) - HUD.NOTE_TTL) <= STEP * 1.5,
			"в первом кадре %d из 6, опустела на %.1f с" % [first.size(), float(res["empty"])])


func _no_room() -> void:
	_screen(TINY, 1.0, false)
	_say_all(SHORTS)
	var room: bool = hud.layout_rect("notes").has_area()
	var res: Dictionary = _live(HUD.NOTE_TTL * 3.0)
	ok("ленте нет места (окно проверки): строки гаснут за %.0f с, как раньше" % HUD.NOTE_TTL,
			not room and absf(float(res["empty"]) - HUD.NOTE_TTL) <= STEP * 1.5,
			"место есть: %s, опустела на %.1f с" % [room, float(res["empty"])])


## HUD спрятан (редактор карты): раскладка у него прежняя, с лентой, но ленту никто не видит.
func _hidden() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	_say_all(SHORTS)
	var first: Array = _in_feed()
	hud.visible = false
	var left: Array = []
	var t: float = 0.0
	while t < HUD.NOTE_TTL + STEP * 1.5:
		hud._age_notes(STEP)
		t += STEP
	left = note_texts()
	hud.visible = true
	hud._lay_sig = -1
	ok("HUD спрятан (редактор карты): строки не ждут показа — гаснут за %.0f с, как раньше" % HUD.NOTE_TTL,
			first.size() >= 1 and first.size() < 6 and left.is_empty(),
			"до того в ленте %d из 6, осталось: %s" % [first.size(), str(left)])


## Экран полёта котолёта лежит поверх HUD: время ленты стоит, а сел — строки на месте, и читать их ещё столько же.
func _behind_stars() -> void:
	_screen(DESK, 1.0, false)
	var said: Array = _say_all(SHORTS.slice(0, 3))
	var t0: float = now_proc()
	var hidden: bool = true
	while now_proc() - t0 < HUD.NOTE_TTL + 1.0:
		Game.voyage.flight = 1.0   # до смены мира не долетит
		hidden = hidden and hud.feed_under_stars()
		await get_tree().process_frame
	var kept: int = said.filter(func(text: String) -> bool: return note_texts().has(text)).size()
	Game.voyage.flight = -1.0
	t0 = now_proc()
	while _any_left(said) and now_proc() - t0 < HUD.NOTE_TTL * 3.0:
		await get_tree().process_frame
	var read: float = now_proc() - t0
	ok("звёзды полёта закрыли ленту дольше, чем живёт строка, — после посадки все три на месте и висят своё время",
			hidden and kept == 3 and read >= HUD.NOTE_TTL - 0.3, "осталось %d из 3, после посадки висели %.1f с" % [kept, read])


## Настоящие кадры игры на экране телефона: время ленты двигает сама игра (HUD._process).
func _phone_frames() -> void:
	_screen(PHONE, PHONE_SCALE, true)
	tc._layout_ui = UI.ui_scale   # иначе TouchControls переложит кнопки по окну проверки
	var said: Array = _say_all(SHORTS.slice(0, 4))
	var first: Array = _in_feed()
	var shown: Dictionary = {}
	var blank: int = 0
	var t0: float = now_proc()
	var last: float = t0
	while _any_left(said) and now_proc() - t0 < HUD.NOTE_TTL * 6.0:
		await get_tree().process_frame
		var dt: float = now_proc() - last
		last = now_proc()
		var feed: Array = _in_feed()
		if feed.is_empty() and _any_left(said):
			blank += 1
		for text in feed:
			shown[text] = float(shown.get(text, 0.0)) + dt
	ok("телефон, настоящие кадры игры: четыре коротких разом — видно не все, показаны все четыре, каждое не меньше %.0f с" % HUD.NOTE_TTL,
			first.size() < 4 and _least(shown, said) >= HUD.NOTE_TTL - 0.3 and not _any_left(said) and blank == 0,
			"в первом кадре %d из 4, кадров без ленты %d, прошло %.1f с: %s" % [first.size(), blank, now_proc() - t0, _seconds(shown)])


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Экран: холст canvas при масштабе интерфейса scale; touch — телефон с кнопками. Лента пуста.
func _screen(canvas: Vector2, scale: float, touch: bool) -> void:
	if tc.enabled != touch:
		tc.set_enabled(touch)
	UI.ui_scale = scale
	hud.size = canvas / scale
	tc.force_k = PHONE_K
	tc._layout_team = tc._team_rows()
	tc._layout(canvas)
	hud.clear_notes()
	hud._lay_sig = -1


## Сказать в ленту. Возвращает строку такой, какой она легла (HUD.device_words).
func _say(text: String) -> String:
	hud.notify(text, Color.WHITE)
	return String(hud.notes[hud.notes.size() - 1]["text"])


func _say_all(texts: Array) -> Array:
	var out: Array = []
	for text in texts:
		out.append(_say(String(text)))
	return out


## Оповещения, которые лента показывает сейчас: раскладка пересчитана, как перед кадром.
func _in_feed() -> Array:
	var out: Array = []
	if not hud.layout_rect("notes").has_area():
		return out
	var lines: Array = hud._lay.get("note_lines", [])
	var src: Array = hud._lay.get("note_src", [])
	for k in lines.size():
		var ni: int = int(src[k]) if k < src.size() else hud.notes.size() - 1 - k
		if ni < 0 or ni >= hud.notes.size():
			continue
		var text: String = String(hud.notes[ni]["text"])
		if not out.has(text):
			out.append(text)
	return out


## Строки ленты у оповещения text (снизу вверх).
func _lines_of(text: String) -> Array:
	var out: Array = []
	if not hud.layout_rect("notes").has_area():
		return out
	var lines: Array = hud._lay.get("note_lines", [])
	var src: Array = hud._lay.get("note_src", [])
	for k in mini(lines.size(), src.size()):
		var ni: int = int(src[k])
		if ni >= 0 and ni < hud.notes.size() and String(hud.notes[ni]["text"]) == text:
			out.append(String(lines[k]))
	return out


func _rows_of(text: String) -> int:
	return _lines_of(text).size()


## Оповещение в ленте, но не целиком: хвост ушёл за «…».
func _cut(text: String) -> bool:
	var lines: Array = _lines_of(text)
	if lines.is_empty():
		return false
	lines.reverse()
	return " ".join(lines) != " ".join(text.split(" ", false))


## Прожить ленте secs секунд шагами STEP, как их прожила бы игра: раскладка кадра — и время.
## each — что сделать перед кадром (секунда с начала). Возвращает: "shown" — сколько секунд
## каждое оповещение было в ленте, "full" — сколько из них целиком, без «…», "read" — сколько
## его читали развёрнутым, "turns" — в каком порядке читали, "empty" — на какой секунде лента
## опустела (−1 — не опустела).
func _live(secs: float, each: Callable = Callable()) -> Dictionary:
	var shown: Dictionary = {}
	var full: Dictionary = {}
	var read: Dictionary = {}
	var turns: Array = []
	var empty_at: float = -1.0
	for n in int(ceilf(secs / STEP - 0.001)):
		if each.is_valid():
			each.call(float(n) * STEP)
		var feed: Array = _in_feed()
		for text in feed:
			shown[text] = float(shown.get(text, 0.0)) + STEP
			if not _cut(text):
				full[text] = float(full.get(text, 0.0)) + STEP
		var feat: int = hud._note_featured()
		if feat >= 0 and float(hud.notes[feat].get("need", 0.0)) > 0.0:
			var reading: String = String(hud.notes[feat]["text"])
			if feed.has(reading):
				read[reading] = float(read.get(reading, 0.0)) + STEP
				if not turns.has(reading):
					turns.append(reading)
		hud._age_notes(STEP)
		if hud.notes.is_empty():
			empty_at = float(n + 1) * STEP
			break
	return {"shown": shown, "full": full, "read": read, "turns": turns, "empty": empty_at}


## Какое-то из texts ещё в ленте.
func _any_left(texts: Array) -> bool:
	for text in texts:
		if note_has(String(text)):
			return true
	return false


## Меньше всех на экране из texts, с (0 — какого-то не было вовсе).
func _least(shown: Dictionary, texts: Array) -> float:
	var least: float = 1.0e9
	for text in texts:
		least = minf(least, float(shown.get(text, 0.0)))
	return least


func _seconds(by_text: Dictionary) -> String:
	var parts: Array = []
	for text in by_text:
		parts.append("«%s» %.1f с" % [String(text).left(18), float(by_text[text])])
	return ", ".join(parts)
