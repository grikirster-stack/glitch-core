extends SceneTree
class_name MenuTest
## Автотест профиля, параметров вида и главного меню (ADR-002 § 4.6, MP-B, #87).
##
## Проверяет: таблицу ников (валидные/невалидные), профиль туда-обратно во
## временный путь (uid создаётся один раз, битый файл не валит), Look ↔ u16 для
## всех индексов 0..15 каждой части, неизвестный индекс рисуется как 0, «Случайно»
## только из Avatar.VARIANTS, меню строится и реагирует на ник/вид; сетевые экраны
## (MP-H, #93): разбор адреса «По IP», форма «Создать игру», формат и совместимость
## поиска (LanDiscovery), запрос/ответ на 127.0.0.1, кадр LOBBY, «Недавние» в профиле.
## Проверка обновления (#300): разбор JSON релиза, сравнение версий и ссылка в меню
## без сети.
## Скафандр героя (V4, MP-L #97): 16 цветов, 4 шлема, 4 аксессуара, 4 ранца,
## неизвестный индекс части рисуется как 0, раскладка каждого варианта полна.
## Отдельный запуск сверх того: «Одиночная игра» из меню запускает мир с сидом,
## хардкором и цветом из профиля; замер Player._draw: рисунок до V4 (прежний
## красный герой) против скафандра.
##
## Отдельный запуск:
##   godot --headless --path . --script res://tools/menu_test.gd
## В составе общего прогона (--test) те же проверки вызывает tools/test_runner.gd
## (секция «== Меню и профиль ==») — общий код, без дублирования; смену сцены
## и замер там не делаем (раннер живёт в сцене игры).
##
## Снимок меню, листы героя и вариантов (нужен настоящий рендер, окно — за
## экраном); каждый вариант рисуется и отличается от соседей по части:
##   godot --path . --windowed --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/menu_test.gd -- --menu-shot=res://docs/img/menu.png \
##         --sheets=res://docs/img/
## (--sheets= — папка для player_facing.png и avatar_variants.png; --menu-screen=workshop —
## снять не главный экран, а названный: free, workshop, settings…). «Наши миры» с живыми
## серверами — --menu-screen=worlds --menu-build=0.62.0: меню называет себя этой версией,
## иначе у сборки из исходников на карточках «версии разные: у мира 0.62.0, у тебя dev».
##
## Режим --script: глобальные имена автозагрузок и player.gd (он ссылается на
## World) на этапе компиляции недоступны — их берём через load()/get_node().
## Profile и Avatar от автозагрузок не зависят.

const MENU_SCENE: String = "res://scenes/menu.tscn"
const MENU_SCRIPT: String = "res://scripts/ui/main_menu.gd"
## Скрипт автозагрузки Net (MP-A): правила ника — его static nick_error(). Узел Net
## берём через get_node("/root/Net") — имя автозагрузки в --script недоступно.
const NetScript = preload("res://scripts/autoload/net.gd")
const PLAYER_SCRIPT: String = "res://scripts/entities/player.gd"
## Временный профиль: настоящий user://profile.cfg тест не трогает. Файл — свой у
## процесса (TestEnv.file: profile~t<pid>.cfg), параллельные прогоны не мешают (#132).
const TMP_DIR: String = "user://menu_test"
const TMP_PROFILE: String = "user://menu_test/profile.cfg"
## Синтетические сохранения «Загрузить» (#132): одиночное, сетевое, битое.
const SAVE_SLOTS: Array = ["menu_a", "menu_b", "menu_c"]
## Скафандр концепта A по умолчанию (ADR-003 § 4.1) — вид 0.
const SUIT_DEFAULT: Color = Color("#E8743B")

const NICKS_OK: Array = ["Аня", "Ёжик", "ёж", "Bob", "x1", "Аня 2", "Ann_Lee", "a-b.c",
		"  Пётр  ", "Abcdefghij123456", "Инженер", "Zz", "Юля.К", "Íñigo", "Şule", "João", "Zoë", "Çağla Öz"]
const NICKS_BAD: Array = ["", " ", "a", "  b  ", "12345678901234567", "_Аня", "Аня_",
		"-x", "x.", "Аня  Петя", "Ann!", "Ник@", "日本", "Ølaf", "a\tb", "Ӂук", "😀😀",
		"Су_ка", "89161234567", "1234567890123456",   # грубое слово и телефон в нике (ChatFilter)
		"Fück", "ßa", "Æsa"]   # надстрочный знак — та же буква для фильтра; ß и Æ — не наши буквы

## Прогонов замера (кадров) и рисунков героя за кадр.
const BENCH_FRAMES: int = 120
const BENCH_REPS: int = 200

## Узел-замер: наследник player.gd (из исходника во время выполнения — см. шапку),
## рисует себя BENCH_REPS раз за кадр нынешним _draw или прежним (old).
const BENCH_PLAYER_SRC: String = """extends "res://scripts/entities/player.gd"
var reps: int = 1
var usec: int = 0
var calls: int = 0
var best: float = 1e9
var old: bool = false
func _ready() -> void:
	pass
func _physics_process(_d: float) -> void:
	pass
func _draw() -> void:
	var t0: int = Time.get_ticks_usec()
	for i in reps:
		_breath = float(i) * 0.1
		# После V4 — все варианты частей по кругу (раскладка от них зависит).
		look = (i & 0xF) | (((i >> 1) & 3) << 4) | (((i >> 3) & 3) << 8) | (((i >> 5) & 3) << 12)
		if old:
			_old_draw()
		else:
			super._draw()
	var dt: int = Time.get_ticks_usec() - t0
	usec += dt
	calls += reps
	best = minf(best, float(dt) / float(reps))
## Player._draw до MP-B дословно (коммит c2e8802, scripts/entities/player.gd),
## раскладка — body_layout() до V4 (MenuTest.Legacy.layout).
func _old_draw() -> void:
	var body_col: Color = Color(0.86, 0.22, 0.24)
	var flash: float = _hit_flash / HIT_FLASH
	if flash > 0.0:
		body_col = body_col.lerp(Color(1.0, 0.74, 0.64), flash * 0.85)
	var lay: Dictionary = MenuTest.Legacy.layout(facing, walk_anim, _breath, vel.x)
	var r: Rect2 = lay["body"]
	draw_set_transform(Vector2(0, SIZE.y * 0.5), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, SIZE.x * 0.6, Color(0, 0, 0, 0.28))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_rect(lay["backpack"], body_col.darkened(0.25))
	draw_rect(r, body_col)
	draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 3.0), body_col.lightened(0.18))
	draw_rect(Rect2(r.position.x, r.end.y - 3.0, r.size.x, 3.0), body_col.darkened(0.22))
	draw_rect(lay["leg_back"], body_col.darkened(0.35))
	draw_rect(lay["leg_front"], body_col.darkened(0.35))
	draw_rect(lay["visor"], Color(0.72, 0.86, 0.94))
	draw_rect(lay["visor_top"], Color(0.88, 0.96, 1.0))
	draw_rect(lay["visor_glint"], Color(1, 1, 1, 0.85))
	var blink: float = 0.5 + 0.5 * sin(_breath * 6.0)
	draw_circle(lay["light"], 1.6, Color(1.0, 0.35, 0.3, 0.5 + blink * 0.5))
	if flash > 0.0:
		draw_rect(r, Color(1.0, 0.35, 0.32, flash * 0.8), false, 1.5)
	_draw_mining_fx(Vector2(0.0, -6.0))
"""


## Прежний герой (до V4) дословно, с параметрами вместо полей героя: эталон
## «до» для замера и листа player_facing.png.
class Legacy:
	## Player.body_layout() до V4 (коммит d87421c).
	static func layout(facing: int, walk_anim: float, breath: float, vx: float) -> Dictionary:
		var size: Vector2 = Vector2(12.0, 22.0)
		var idle_amt: float = clampf(1.0 - absf(vx) / 60.0, 0.0, 1.0)
		var move_amt: float = clampf(absf(vx) / 168.0, 0.0, 1.0)
		var breathe: float = sin(breath * 1.8) * idle_amt
		var bounce: float = -absf(sin(walk_anim)) * 1.4 * move_amt
		var body_h: float = size.y * (1.0 + 0.03 * breathe)
		var r: Rect2 = Rect2(-size.x * 0.5, size.y * 0.5 - body_h + bounce, size.x, body_h)
		var step: float = sin(walk_anim) * 2.0
		var visor: Rect2 = Rect2(-1.0, r.position.y + 2.0, 11.0, 7.0)
		var light: Vector2 = Vector2(visor.position.x + 8.0, visor.position.y)
		var f: int = -1 if facing < 0 else 1
		return {
			"body": r,
			"backpack": Avatar.mirror(Rect2(-r.size.x * 0.5 - 5.0, -r.size.y * 0.5 + 3.0, 5.0, r.size.y - 7.0), f),
			"leg_back": Avatar.mirror(Rect2(-4.0, r.end.y - 3.0, 3.0, 3.0 + step), f),
			"leg_front": Avatar.mirror(Rect2(1.0, r.end.y - 3.0, 3.0, 3.0 - step), f),
			"visor": Avatar.mirror(visor, f),
			"visor_top": Avatar.mirror(Rect2(visor.position.x, visor.position.y, visor.size.x, 2.0), f),
			"visor_glint": Avatar.mirror(Rect2(visor.position.x + 1.0, visor.position.y + 1.0, 3.0, 2.0), f),
			"light": Vector2(light.x * f, light.y),
		}


	## xf — преобразование холста, под которым рисуем (лист с увеличением).
	static func draw(c: CanvasItem, lay: Dictionary, flash: float, breath: float,
			xf: Transform2D = Transform2D.IDENTITY) -> void:
		var size: Vector2 = Vector2(12.0, 22.0)
		var body_col: Color = Color(0.86, 0.22, 0.24)
		if flash > 0.0:
			body_col = body_col.lerp(Color(1.0, 0.74, 0.64), flash * 0.85)
		var r: Rect2 = lay["body"]
		c.draw_set_transform_matrix(xf * Transform2D(0.0, Vector2(1.0, 0.35), 0.0, Vector2(0, size.y * 0.5)))
		c.draw_circle(Vector2.ZERO, size.x * 0.6, Color(0, 0, 0, 0.28))
		c.draw_set_transform_matrix(xf)
		c.draw_rect(lay["backpack"], body_col.darkened(0.25))
		c.draw_rect(r, body_col)
		c.draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 3.0), body_col.lightened(0.18))
		c.draw_rect(Rect2(r.position.x, r.end.y - 3.0, r.size.x, 3.0), body_col.darkened(0.22))
		c.draw_rect(lay["leg_back"], body_col.darkened(0.35))
		c.draw_rect(lay["leg_front"], body_col.darkened(0.35))
		c.draw_rect(lay["visor"], Color(0.72, 0.86, 0.94))
		c.draw_rect(lay["visor_top"], Color(0.88, 0.96, 1.0))
		c.draw_rect(lay["visor_glint"], Color(1, 1, 1, 0.85))
		var blink: float = 0.5 + 0.5 * sin(breath * 6.0)
		c.draw_circle(lay["light"], 1.6, Color(1.0, 0.35, 0.3, 0.5 + blink * 0.5))
		if flash > 0.0:
			c.draw_rect(r, Color(1.0, 0.35, 0.32, flash * 0.8), false, 1.5)


## Лист картинок: герои (до V4 — Legacy, после — Avatar.draw) и подписи.
## items: {pos, scale, lay, look, state, legacy?, pick? (кирка из точки), cell?}.
## labels: [позиция, текст, кегль, цвет].
class Sheet extends Node2D:
	const BG: Color = Color("#1E1A22")
	const INK: Color = Color(0.82, 0.84, 0.88)
	const DIM: Color = Color(0.62, 0.64, 0.70)
	const BAD: Color = Color(0.95, 0.45, 0.42)
	const GOOD: Color = Color(0.45, 0.88, 0.55)
	var size_px: Vector2 = Vector2(64, 64)
	var items: Array = []
	var labels: Array = []

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size_px), BG)
		var font: Font = ThemeDB.fallback_font
		for l in labels:
			# Пятое поле — ширина: подпись по центру клетки.
			var w: float = l[4] if l.size() > 4 else -1.0
			draw_string(font, l[0], l[1], HORIZONTAL_ALIGNMENT_CENTER if w > 0.0 else HORIZONTAL_ALIGNMENT_LEFT,
					w, l[2], l[3])
		for it in items:
			var xf: Transform2D = Transform2D(0.0, Vector2(it["scale"], it["scale"]), 0.0, it["pos"])
			draw_set_transform_matrix(xf)
			var st: Dictionary = it["state"]
			if it.get("legacy", false):
				Legacy.draw(self, it["lay"], st.get("flash", 0.0), st.get("breath", 0.0), xf)
			else:
				Avatar.draw(self, it["lay"], it["look"], st)
			if it.has("pick"):
				_pick(it["pick"], it["cell"])
		draw_set_transform_matrix(Transform2D.IDENTITY)

	## Кирка как в Player._draw_mining_fx (без контура клетки): из pivot к клетке.
	func _pick(pivot: Vector2, cell: Vector2) -> void:
		var to_cell: Vector2 = cell - pivot
		var ang: float = to_cell.angle()
		var reach: float = clampf(to_cell.length(), 10.0, 30.0)
		var head: Vector2 = pivot + Vector2(cos(ang), sin(ang)) * reach
		draw_line(pivot, head, Color(0.42, 0.32, 0.24), 2.0)
		var perp: Vector2 = Vector2(-sin(ang), cos(ang))
		draw_line(head - perp * 4.5, head + perp * 4.5, Color(0.78, 0.82, 0.88), 2.0)


## --------------------------------------------------------------------- исполнитель
class Runner extends Node:
	var host: Node = null
	var checks: int = 0
	var fails: int = 0
	var done: bool = false
	## Отдельный запуск: ещё замер (в общем прогоне — нет).
	var bench: bool = false

	var _menu = null
	var _bench_nodes: Array = []
	var _frames: int = 0
	var _phase: int = 0

	func _init(p_host: Node = null, p_bench: bool = false) -> void:
		host = p_host
		bench = p_bench

	func start(_main_scene: Node) -> void:
		print("== Меню и профиль ==")
		_check_nicks()
		_check_look()
		_check_avatar()
		_check_profile()
		_check_test_env()      # уборка тестовых файлов не трогает соседний прогон
		_check_menu()
		_check_language()      # «Язык» в настройках и меню по-английски (ADR-013)
		_check_net_rules()     # три правила перед первым входом в сеть (ADR-014)
		_check_update()        # проверка обновления (#300), без сети
		_check_compact()       # телефон: экран «Твой герой», меню под экран
		_check_saves()         # «Загрузить» (#132)
		_check_workshop()      # «Мастерская» (ADR-011)
		_check_phone_calls()   # «Звать на телефон» (ADR-018 § 2.6)
		_check_about()         # «Об игре» и лицензии (ADR-017 § 3.6)
		_check_atelier()       # «Ателье» (ADR-010)
		_check_net_forms()     # MP-H (#93)
		_check_discovery()     # MP-H (#93)
		if bench:
			_bench_start()
			_phase = 1
		else:
			done = true

	func _process(_delta: float) -> void:
		if _phase != 1:
			return
		_frames += 1
		for n in _bench_nodes:
			n.queue_redraw()
		if _frames < BENCH_FRAMES:
			return
		_phase = 2
		_bench_report()
		done = true

	func _ok(label: String, cond: bool, extra: String = "") -> void:
		checks += 1
		if cond:
			print("  OK   %s %s" % [label, extra])
		else:
			fails += 1
			print("  FAIL %s %s" % [label, extra])

	# --- «Наши миры» (WorldList, docs/server.md): кнопка, карточки, состояние по пробе.
	## Тест в сеть не ходит: миры карточек подменены петлёй с мёртвым портом, пробы ждут 0,2 с.
	func _worlds_screen(menu, net: Node) -> void:
		var list: Array = WorldList.builtin()["worlds"]
		var page_h: float = (menu.screens["together"] as Control).get_combined_minimum_size().y
		_ok("«Вместе по сети»: первой — кнопка «Наши миры», страница помещается в 720",
				menu.worlds_button != null and menu.worlds_button.is_visible_in_tree() and menu.worlds_button.text == "Наши миры"
				and menu.worlds_button.get_index() < menu.net_buttons[0].get_index() and page_h <= 700.0, "%.0f px" % page_h)
		menu.show_screen("worlds")
		var cards: Array = menu.world_cards
		_ok("«Наши миры»: по карточке на мир из списка игры — все четыре на экране без прокрутки; пока ответа нет — «спрашиваю…»",
				cards.size() == list.size() and cards.size() == 4 and cards.size() <= menu.WORLDS_ON_SCREEN
				and cards[0].world["title"] == list[0]["title"] and cards[3].world["title"] == "Заводной двор"
				and cards[0].status_text() == "спрашиваю…" and cards[0].is_visible_in_tree()
				and (menu.screens["worlds"] as Control).get_combined_minimum_size().y <= 700.0)
		# Паспорт котика (ADR-009, К6; #1346): строка над карточками и штемпель на карточке мира.
		var path: String = String(menu.get("profile_path"))
		var no_stamps: bool = true
		for c in cards:
			no_stamps = no_stamps and int(c.stamped_at) == 0
		_ok("паспорт: строка над карточками — пуст и как получить штамп; штемпелей на карточках нет",
				menu.worlds_passport.is_visible_in_tree() and no_stamps
				and menu.worlds_passport.text == "Паспорт пуст: прилетай в мир — и в паспорте появится его штамп.",
				menu.worlds_passport.text)
		Passport.stamp("kosmosklon", 1765886400, path)
		menu._refresh_passport()
		var kosmo: int = -1
		for i in cards.size():
			if String(cards[i].world.get("id", "")) == "kosmosklon":
				kosmo = i
		var others_bare: bool = true
		for i in cards.size():
			if i != kosmo:
				others_bare = others_bare and int(cards[i].stamped_at) == 0
		_ok("штамп «Космосклона» в профиле — штемпель на его карточке, у других нет; «штампов 1 из 4»; страница помещается в 720",
				kosmo >= 0 and int(cards[kosmo].stamped_at) == 1765886400 and others_bare
				and menu.worlds_passport.text == "Паспорт: штампов 1 из 4. Облети все миры!"
				and Rect2(Vector2.ZERO, cards[kosmo].size).encloses(cards[kosmo].stamp_rect())
				and (menu.screens["worlds"] as Control).get_combined_minimum_size().y <= 700.0,
				"%s, %.0f px" % [menu.worlds_passport.text, (menu.screens["worlds"] as Control).get_combined_minimum_size().y])
		# Звёздочка за помощь соседу (§ 23): на штампе «Космосклона», подсказка карточки — за что она.
		var no_star: bool = not bool(cards[kosmo].helped)
		Passport.help("kosmosklon", 1765886460, path)
		menu._refresh_passport()
		var others_plain: bool = true
		for i in cards.size():
			if i != kosmo:
				others_plain = others_plain and not bool(cards[i].helped)
		_ok("помог соседу «Космосклона» — звёздочка на его штемпеле, у других нет; подсказка карточки говорит, за что она",
				no_star and bool(cards[kosmo].helped) and others_plain
				and String(cards[kosmo].tooltip_text).contains("помощь соседу этого мира")
				and Rect2(Vector2.ZERO, cards[kosmo].size).has_point(cards[kosmo].star_center()),
				String(cards[kosmo].tooltip_text))
		var cfg: ConfigFile = ConfigFile.new()
		Profile.fetch(cfg, path)
		cfg.set_value(Passport.SECTION, Passport.KEY, {})
		cfg.set_value(Passport.SECTION, Passport.KEY_HELP, {})
		Profile.store(cfg, path)
		menu._refresh_passport()
		for i in cards.size():
			cards[i].world = (cards[i].world as Dictionary).duplicate()
			cards[i].world["host"] = "127.0.0.1"
			cards[i].world["port"] = 9
			menu.world_probes[i].timeout_ms = 200
		var card = cards[0]
		var live: Dictionary = {"online": true, "name": "Мир", "n": 3, "max": 40, "why": "", "proto": int(net.PROTO)}
		card.set_probe(live)
		var ok_text: String = card.status_text()
		var ok_col: Color = card.status_color()
		card.set_probe({"online": true, "name": "Мир", "n": 40, "max": 40, "why": net.R_FULL})
		var full_text: String = card.status_text()
		card.set_probe({"online": false, "why": "не отвечает"})
		_ok("карточка: «в сети · котиков: 3» зелёным, «в сети, но мест нет» жёлтым, «спит» серым",
				ok_text == "в сети · котиков: 3" and ok_col == card.C_OK and full_text == "в сети, но " + String(net.R_FULL)
				and card.status_text() == "спит" and card.status_color() == card.C_OFF, "%s | %s | %s" % [ok_text, full_text, card.status_text()])
		card.pressed.emit()
		_ok("тап по спящему миру: не подключаемся, а говорим, что мир спит; пробу спрашиваем заново",
				menu.current_screen == "worlds" and menu.worlds_note.text.contains("спит") and not net.is_online()
				and menu.world_probes[0].busy(), menu.worlds_note.text)
		card.set_probe(ServerProbe.offline(ServerProbe.WHY_DNS_SLOW))
		var lost_text: String = card.status_text()
		card.pressed.emit()
		_ok("нет интернета — мир не «спит»: на карточке «не дозвались — проверь интернет» жёлтым, и тап говорит о том же",
				lost_text == "не дозвались — проверь интернет" and card.status_color() == card.C_WARN
				and menu.worlds_note.text.contains("есть ли интернет") and not menu.worlds_note.text.contains("спит"),
				"%s | %s" % [lost_text, menu.worlds_note.text])
		card.set_probe({})
		card.pressed.emit()
		_ok("тап, пока мир не ответил, — «ещё спрашиваю»", menu.current_screen == "worlds"
				and menu.worlds_note.text.contains("спрашиваю"), menu.worlds_note.text)
		# Мир из списка игры называет соседей по созвездию — их карточки встают рядом.
		WorldList.forget_learned()
		var n0: int = menu.world_cards.size()
		var told: Dictionary = live.duplicate()
		told["links_known"] = true
		told["links"] = [{"id": "star_garden", "title": "Звёздный сад", "biome": "meadow", "addr": "127.0.0.1:9"},
				{"id": "night_land", "title": "Ночной край", "biome": "city", "addr": "127.0.0.1:10"}]
		menu._on_world_probe(told, 0)
		menu._refill_world_cards(false)   # в игре — отложенным вызовом в конце кадра; тест в сеть не ходит
		var grown: Array = menu.world_cards
		var kept: String = grown[0].status_text() if not grown.is_empty() else ""
		_ok("дом назвал новые миры созвездия: карточек стало на две больше (колонка листается), у дома — прежнее «в сети», у новых — «спрашиваю…», у знакомого игре мира своя открытка; страница помещается в 720",
				grown.size() == n0 + 2 and kept == "в сети · котиков: 3" and grown[n0].world["title"] == "Звёздный сад"
				and grown[n0].status_text() == "спрашиваю…" and (grown[n0].world["art"] as Array).size() == WorldList.ART_H
				and grown[n0 + 1].world["biome"] == "city" and menu.world_probes.size() == grown.size()
				and (menu.screens["worlds"] as Control).get_combined_minimum_size().y <= 700.0,
				"%d карточек, %.0f px" % [grown.size(), (menu.screens["worlds"] as Control).get_combined_minimum_size().y])
		for p in menu.world_probes:
			p.cancel()
			p.timeout_ms = 200
		told["links"] = []
		menu._on_world_probe(told, 0)
		menu._refill_world_cards(false)
		_ok("дом больше не называет новые миры — их карточки ушли, остались миры из списка игры", menu.world_cards.size() == n0
				and menu.world_probes.size() == n0)
		WorldList.forget_learned()
		for i in menu.world_cards.size():
			menu.world_cards[i].world = (menu.world_cards[i].world as Dictionary).duplicate()
			menu.world_cards[i].world["host"] = "127.0.0.1"
			menu.world_cards[i].world["port"] = 9
			menu.world_probes[i].cancel()
			menu.world_probes[i].timeout_ms = 200
		menu.go_back()
		var idle: bool = true
		for p in menu.world_probes:
			idle = idle and not p.busy()
		_ok("«Назад» Android с «Наших миров» — «Вместе по сети»; пробы остановлены", menu.current_screen == "together"
				and idle and menu._worlds_timer.is_stopped())

	# --- Ник
	func _check_nicks() -> void:
		var bad_ok: Array = []
		for n in NICKS_OK:
			if not Profile.is_valid_nick(n):
				bad_ok.append("%s: %s" % [n, NetScript.nick_error(n)])
		_ok("валидные ники приняты (%d)" % NICKS_OK.size(), bad_ok.is_empty(), str(bad_ok))
		var passed: Array = []
		var no_reason: Array = []
		for n in NICKS_BAD:
			if Profile.is_valid_nick(n):
				passed.append(n)
			elif NetScript.nick_error(n) == "":
				no_reason.append(n)
		_ok("невалидные ники отклонены (%d)" % NICKS_BAD.size(), passed.is_empty(), str(passed))
		_ok("у отказа есть причина", no_reason.is_empty(), str(no_reason))
		_ok("ник по умолчанию валиден", Profile.is_valid_nick(Profile.DEFAULT_NICK))
		_ok("Profile.is_valid_nick — те же правила, что Net.nick_error",
				Profile.is_valid_nick("Аня 2") and not Profile.is_valid_nick("Аня  2"))

	# --- Look ↔ u16
	func _check_look() -> void:
		var bad: Array = []
		for i in Profile.Look.PARTS:
			for idx in Profile.Look.SIZE:
				var parts: PackedInt32Array = PackedInt32Array([3, 7, 11, 15])
				parts[i] = idx
				var v: int = Profile.Look.pack(parts)
				if v < 0 or v > 0xFFFF or Profile.Look.unpack(v) != parts \
						or Profile.Look.part(v, i) != idx \
						or Profile.Look.with_part(Profile.Look.pack(PackedInt32Array([3, 7, 11, 15])), i, idx) != v:
					bad.append("часть %d индекс %d" % [i, idx])
		_ok("Look ↔ u16: все индексы 0..15 каждой части", bad.is_empty(), str(bad.slice(0, 4)))
		var miss: int = 0
		for v in 0x10000:
			if Profile.Look.pack(Profile.Look.unpack(v)) != v:
				miss += 1
		_ok("u16 → Look → u16 без потерь (65536 значений)", miss == 0, "расхождений %d" % miss)
		_ok("биты частей: цвет 0–3, шлем 4–7, аксессуар 8–11, рюкзак 12–15",
				Profile.Look.pack(PackedInt32Array([1, 2, 3, 4])) == 0x4321)

	# --- Avatar: варианты, неизвестный индекс, «Случайно»
	func _check_avatar() -> void:
		var player_size: Vector2 = load(PLAYER_SCRIPT).SIZE
		_ok("Avatar.SIZE = Player.SIZE", Avatar.SIZE == player_size, str(player_size))
		var counts_ok: bool = Avatar.VARIANTS.size() == Profile.Look.PARTS
		for i in Avatar.VARIANTS.size():
			counts_ok = counts_ok and Avatar.VARIANTS[i] >= 1 and Avatar.VARIANTS[i] <= Profile.Look.SIZE \
					and (Avatar.VARIANT_NAMES[i] as Array).size() == Avatar.VARIANTS[i]
		_ok("VARIANTS: 4 части, 1..16 вариантов, подписи есть", counts_ok, str(Avatar.VARIANTS))
		_ok("V4 и котики: 16 цветов (окрасов), 4 шлема и 4 головы котика, 5 одёжек (с грибной шляпкой), 4 ранца",
				Avatar.VARIANTS == PackedInt32Array([16, 8, 5, 4]) and Avatar.SUIT_COLORS.size() == 16
				and Avatar.CAT_COATS.size() == 16)
		var cat_names: Dictionary = {}
		for c in Avatar.CAT_COATS:
			cat_names[String(c["name"])] = true
		_ok("16 окрасов котика — у каждого своё имя", cat_names.size() == 16)
		_ok("скафандра нет: голова 0 из старых профилей рисуется котиком, голова 4 — котик",
				Avatar.is_cat(0) and Avatar.resolve(0, Profile.Look.HELMET) == Avatar.CAT_HEAD0
				and Avatar.is_cat(Profile.Look.with_part(0, Profile.Look.HELMET, 4))
				and Avatar.pick_range(Profile.Look.HELMET) == Vector2i(Avatar.CAT_HEAD0, Avatar.VARIANTS[1]))
		_ok("вид 0 — скафандр концепта A (#E8743B)", Avatar.suit_color(0).is_equal_approx(SUIT_DEFAULT))
		var distinct: Dictionary = {}
		for c in Avatar.SUIT_COLORS:
			distinct[c.to_html(false)] = true
		_ok("16 цветов скафандра различны", distinct.size() == 16, "%d" % distinct.size())
		var wrong: Array = []
		for i in Profile.Look.PARTS:
			for idx in Profile.Look.SIZE:
				var v: int = Profile.Look.with_part(0, i, idx)
				var want: int = idx if idx < Avatar.VARIANTS[i] else 0
				if i == Profile.Look.HELMET:
					# Голова — всегда котик: шлемы 0–3 → котики 4–7, неизвестная — первый котик.
					want = Avatar.CAT_HEAD0 if idx >= Avatar.VARIANTS[i] \
							else (idx + Avatar.CAT_HEAD0 if idx < Avatar.CAT_HEAD0 else idx)
				if Avatar.resolve(v, i) != want:
					wrong.append("часть %d индекс %d" % [i, idx])
		_ok("неизвестный индекс рисуется как 0 (голова — первым котиком)", wrong.is_empty(), str(wrong.slice(0, 4)))
		# Индексы шлема/аксессуара/ранца ≥ 4 (из будущих сборок) — вариант 0.
		var unk: int = Profile.Look.pack(PackedInt32Array([0, 9, 15, 7]))
		_ok("неизвестные шлем/аксессуар/ранец — раскладка варианта 0",
				Avatar.layout(unk, -1, 1.3, 0.4, 1.0, false, true) == Avatar.layout(0, -1, 1.3, 0.4, 1.0, false, true))
		# Раскладка каждого варианта: обязательные ключи, части разные у вариантов.
		var need: Array = ["body", "torso", "helmet", "visor", "visor_top", "visor_glint", "arm", "glove",
				"backpack", "tank", "leg_back", "leg_front", "boot_back", "boot_front", "light"]
		var lacking: Array = []
		var shapes: Array = [{}, {}, {}, {}]
		for i in range(1, Profile.Look.PARTS):
			for idx in Avatar.VARIANTS[i]:
				var lay: Dictionary = Avatar.layout(Profile.Look.with_part(0, i, idx), 1, 0.0, 0.0, 0.0, false, false)
				for k in need:
					if not lay.has(k):
						lacking.append("часть %d вариант %d: %s" % [i, idx, k])
				shapes[i][str(lay)] = true
		_ok("каждый вариант шлема/аксессуара/ранца даёт полную раскладку", lacking.is_empty(),
				str(lacking.slice(0, 3)))
		# Скафандра нет: головы 0–3 рисуются котиками 4–7 (Avatar.resolve) — различных
		# голов столько, сколько котячьих; одёжка котика рисуется поверх раскладки
		# (_draw_cat), форму тела она не меняет; что за спиной — меняет.
		var cat_heads: int = Avatar.VARIANTS[1] - Avatar.CAT_HEAD0
		_ok("варианты частей различаются формой: котячьи головы и что за спиной", shapes[1].size() == cat_heads
				and shapes[2].size() == 1 and shapes[3].size() == Avatar.VARIANTS[3],
				"голов %d из %d, одёжек %d, за спиной %d" % [shapes[1].size(), cat_heads, shapes[2].size(), shapes[3].size()])
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 87
		var out_of: int = 0
		var colors: Dictionary = {}
		for k in 400:
			var v: int = Avatar.random_look(rng)
			colors[Profile.Look.part(v, Profile.Look.COLOR)] = true
			for i in Profile.Look.PARTS:
				if Profile.Look.part(v, i) >= Avatar.VARIANTS[i]:
					out_of += 1
		_ok("«Случайно» — только из Avatar.VARIANTS", out_of == 0 and colors.size() == Avatar.VARIANTS[0],
				"вне вариантов %d, цветов %d" % [out_of, colors.size()])

	# --- Профиль туда-обратно
	func _check_profile() -> void:
		DirAccess.make_dir_recursive_absolute(TMP_DIR)
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
		var p1: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
		_ok("нет файла — профиль создан и записан", FileAccess.file_exists(TestEnv.file(TMP_PROFILE)) and p1.uid != 0
				and p1.nick == Profile.DEFAULT_NICK and p1.look == Profile.DEFAULT_LOOK and p1.port == Profile.DEFAULT_PORT)
		_ok("герой нового профиля — котик «Пятныш» по рисунку ребёнка", Avatar.is_cat(p1.look)
				and Avatar.part_name(p1.look, Profile.Look.COLOR, Profile.Look.part(p1.look, Profile.Look.COLOR)) == "Пятныш")
		var p2: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
		_ok("uid создаётся один раз", p2.uid == p1.uid, "%d / %d" % [p1.uid, p2.uid])
		p2.nick = "Аня-2"
		p2.look = Profile.Look.pack(PackedInt32Array([5, 0, 0, 0]))
		p2.recent_ips = PackedStringArray(["192.168.1.20", "10.0.0.5"])
		p2.port = 25000
		_ok("профиль записан", p2.save_to(TestEnv.file(TMP_PROFILE)) == OK)
		var p3: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
		_ok("профиль туда-обратно: uid, ник, вид, адреса, порт", p3.uid == p1.uid and p3.nick == "Аня-2"
				and p3.look == p2.look and p3.recent_ips == p2.recent_ips and p3.port == 25000,
				"%s look=%d ips=%s port=%d" % [p3.nick, p3.look, str(p3.recent_ips), p3.port])
		var cfg: ConfigFile = ConfigFile.new()
		cfg.load(TestEnv.file(TMP_PROFILE))
		_ok("в файле [profile] uid/nick/look и [net] recent_ips/port",
				cfg.has_section_key("profile", "uid") and cfg.has_section_key("profile", "nick")
				and cfg.has_section_key("profile", "look") and cfg.has_section_key("net", "recent_ips")
				and cfg.has_section_key("net", "port"))
		# Чужой/битый профиль: неверные поля — по умолчанию, uid сохраняется.
		cfg.set_value("profile", "nick", "!!")
		cfg.set_value("profile", "look", "красный")
		cfg.set_value("net", "port", 99999)
		cfg.save(TestEnv.file(TMP_PROFILE))
		var p4: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
		_ok("битые поля — значения по умолчанию, uid тот же", p4.nick == Profile.DEFAULT_NICK
				and p4.look == Profile.DEFAULT_LOOK and p4.port == Profile.DEFAULT_PORT and p4.uid == p1.uid)
		# Профиль версии до котиков (нет флага cats): скафандр один раз становится котиком.
		var old_cfg: ConfigFile = ConfigFile.new()
		old_cfg.set_value("profile", "uid", 77)
		old_cfg.set_value("profile", "nick", "Старый")
		old_cfg.set_value("profile", "look", Profile.Look.pack(PackedInt32Array([3, 1, 0, 2])))
		old_cfg.save(TestEnv.file(TMP_PROFILE))
		var p_old: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
		_ok("старый профиль: скафандр стал котиком, окрас и прочее — те же индексы",
				Avatar.is_cat(p_old.look) and Profile.Look.part(p_old.look, Profile.Look.COLOR) == 3
				and Profile.Look.part(p_old.look, Profile.Look.PACK) == 2, "look=%04x" % p_old.look)
		p_old.look = 0
		p_old.save_to(TestEnv.file(TMP_PROFILE))
		_ok("скафандр, выбранный после перехода, остаётся скафандром",
				Profile.load_or_create(TestEnv.file(TMP_PROFILE)).look == 0)
		p1.save_to(TestEnv.file(TMP_PROFILE))
		var f: FileAccess = FileAccess.open(TestEnv.file(TMP_PROFILE), FileAccess.WRITE)
		f.store_string("это не ConfigFile [[[")
		f.close()
		var p5: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
		_ok("мусор вместо файла — новый профиль", p5.uid != 0 and p5.nick == Profile.DEFAULT_NICK)
		var unk: int = Profile.Look.pack(PackedInt32Array([12, 9, 15, 3]))
		p5.look = unk
		p5.save_to(TestEnv.file(TMP_PROFILE))
		_ok("неизвестные индексы вида хранятся как есть",
				Profile.load_or_create(TestEnv.file(TMP_PROFILE)).look == unk)
		_ok("uid — 64 бита, разные", Profile.new_uid() != Profile.new_uid())
		# Безопасная запись: рядом не остаётся .tmp; обрыв записи в Windows оставляет один
		# .tmp — профиль (рыбки, ник) читается из него и следующей записью встаёт на место.
		var safe: String = TestEnv.file(TMP_PROFILE)
		Profile.write_shop(41, PackedStringArray(), safe)
		_ok("запись профиля не оставляет временный файл",
				FileAccess.file_exists(safe) and not FileAccess.file_exists(safe + Profile.TMP))
		var uid_before: int = Profile.load_or_create(safe).uid
		DirAccess.rename_absolute(safe, safe + Profile.TMP)
		_ok("обрыв записи: профиль читается из временного файла",
				Profile.read_fish(safe) == 41 and Profile.load_or_create(safe).uid == uid_before)
		Profile.add_fish(1, safe)
		_ok("и следующая запись ставит его на место целиком",
				FileAccess.file_exists(safe) and not FileAccess.file_exists(safe + Profile.TMP)
				and Profile.read_fish(safe) == 42 and Profile.load_or_create(safe).uid == uid_before)
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))

	# --- TestEnv.sweep: файл соседнего прогона (чужой pid) живёт, пока свежий; старый — убирается.
	func _check_test_env() -> void:
		var seed_only: PackedStringArray = PackedStringArray(["--seed=31337"])
		_ok("из исходников без окна — прогон и без флага --test: файлы игрока не трогает",
				TestEnv.is_test_run(seed_only, true, true) and TestEnv.is_test_run(PackedStringArray(), true, true))
		_ok("игра в окне и выпущенная игра — не прогон",
				not TestEnv.is_test_run(seed_only, false, true) and not TestEnv.is_test_run(seed_only, true, false))
		var own_files: bool = true
		for a: String in ["--server", "--server=24642", "--mp-host", "--mp-join=127.0.0.1", "--universe=Мурра", TestEnv.REAL_FILES]:
			own_files = own_files and not TestEnv.is_test_run(PackedStringArray([a, "--seed=1"]), true, true)
		_ok("сервер, хост, гость, вселенная и %s без окна работают со своими файлами" % TestEnv.REAL_FILES, own_files)
		_ok("флаги прогона — прогон и в окне, и рядом с флагами сети",
				TestEnv.is_test_run(PackedStringArray(["--test"]), false, false)
				and TestEnv.is_test_run(PackedStringArray(["--scenario=trees_min"]), false, true)
				and TestEnv.is_test_run(PackedStringArray(["--mp-role=client", "--mp-scenario=mp_actions"]), true, true))
		# Под --script здесь цикл инструмента, в общем прогоне (--test) — сама игра: проверяются оба.
		var loop_script: String = (get_tree().get_script() as Script).resource_path
		_ok("главный цикл инструмента — прогон, а самой игры (StartTree) — нет: выпущенная игра пишет файлы игрока",
				TestEnv.tool_loop(get_tree()) == loop_script.begins_with("res://tools/"), loop_script)
		var me: int = OS.get_process_id()
		var now: int = int(Time.get_unix_time_from_system())
		var name_other: String = "profile%s%d.cfg" % [TestEnv.MARK, 999999999]
		var name_mine: String = "profile%s%d.cfg" % [TestEnv.MARK, me]
		_ok("уборка тестовых файлов: старый файл чужого прогона — убрать; свежий, свой и файл игрока — нет",
				TestEnv.is_stale(name_other, now - TestEnv.STALE_SEC - 60, now, me)
				and not TestEnv.is_stale(name_other, now - 30, now, me)
				and not TestEnv.is_stale(name_mine, now - TestEnv.STALE_SEC - 60, now, me)
				and not TestEnv.is_stale("profile.cfg", 0, now, me)
				and not TestEnv.is_stale("save_mp_test~tauto.sav", 0, now, me))
		var neighbour: String = "user://" + name_other
		var f: FileAccess = FileAccess.open(neighbour, FileAccess.WRITE)
		f.store_string("[shop]\nfish=6\n")
		f.close()
		TestEnv.sweep()
		_ok("уборка тестовых файлов: свежий файл соседнего прогона цел — параллельные прогоны не мешают",
				FileAccess.file_exists(neighbour))
		DirAccess.remove_absolute(neighbour)

	# --- Меню: сборка, ник, вид, заглушки (узлом-ребёнком, без смены сцены)
	func _check_menu() -> void:
		var net: Node = get_tree().root.get_node("Net")
		var net_profile0: Dictionary = net.local_profile.duplicate()
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
		var menu = load(MENU_SCENE).instantiate()
		var mm = load(MENU_SCRIPT)
		menu.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(menu)
		_menu = menu
		_ok("меню построено: ник, сид, хардкор, 5 кнопок, «Случайно», версия",
				menu.nick_edit != null and menu.seed_edit != null and menu.hardcore_box != null
				and menu.single_button != null and menu.net_buttons.size() == 3
				and menu.random_button != null
				and String(menu.version_label.text).contains(Profile.build_version()))
		_ok("ребёнком меню не ставит паузу и не прячет HUD", not get_tree().paused)
		_ok("ник из профиля, игра доступна", menu.nick_edit.text == Profile.DEFAULT_NICK
				and not menu.single_button.disabled)
		menu.nick_edit.text = "a"
		menu._on_nick_changed("a")
		_ok("невалидный ник: подпись и кнопки игры неактивны", menu.nick_error_label.text != ""
				and menu.single_button.disabled and menu.net_buttons[0].disabled)
		menu.nick_edit.text = " Аня "
		menu._on_nick_changed(" Аня ")
		_ok("валидный ник сохранён в профиль (без краевых пробелов)", not menu.single_button.disabled
				and menu.nick_error_label.text == ""
				and Profile.load_or_create(TestEnv.file(TMP_PROFILE)).nick == "Аня")
		var arrows_on: bool = true
		for b in menu.look_arrows:
			arrows_on = arrows_on and not (b as Button).disabled
		_ok("стрелки всех четырёх частей активны (у каждой ≥ 2 вариантов)",
				arrows_on and menu.look_arrows.size() == Profile.Look.PARTS * 2)
		menu.step_part(Profile.Look.COLOR, 1)
		menu.step_part(Profile.Look.HELMET, 1)
		menu.step_part(Profile.Look.PACK, -1)
		var saved: int = Profile.load_or_create(TestEnv.file(TMP_PROFILE)).look
		_ok("стрелки: цвет 1, голова 5 (котик: усики), ранец по кругу 3, сохранено",
				Profile.Look.part(saved, Profile.Look.COLOR) == 1
				and Profile.Look.part(saved, Profile.Look.HELMET) == 5
				and Profile.Look.part(saved, Profile.Look.PACK) == Avatar.VARIANTS[3] - 1
				and menu.preview.look == saved, "look=%04x" % saved)
		var pose_diff: String = MenuTest._pose_unlike_hero()
		_ok("превью стоит, как герой в игре: раскладка та же, что у Player.body_layout", pose_diff == "", pose_diff)
		_ok("подпись части — имя варианта и номер", String(menu.look_labels[1].text).begins_with(
				Avatar.variant_name(1, 5)) and String(menu.look_labels[1].text).ends_with("2/4"),
				String(menu.look_labels[1].text))
		_ok("у котика цвет подписан окрасом", String(menu.look_labels[0].text).begins_with("Зелёнчик"),
				String(menu.look_labels[0].text))
		menu.step_part(Profile.Look.COLOR, -2)
		_ok("стрелка влево по кругу: цвет 15 на примерке",
				Profile.Look.part(menu._shown_look(), Profile.Look.COLOR) == Avatar.VARIANTS[0] - 1)
		# Котячья лавка (Shop): «Глитч» платный — в профиль не ушёл, видна кнопка покупки.
		var price15: int = Shop.price(menu._shown_look(), Profile.Look.COLOR, 15)
		_ok("платный окрас: цена на подписи, профиль не тронут, кнопка «Купить» видна",
				price15 > 0 and String(menu.look_labels[0].text).contains("%d рыбок" % price15)
				and Profile.Look.part(menu.profile.look, Profile.Look.COLOR) == 1
				and menu.buy_button.visible and menu.buy_button.disabled,
				"%s / %s" % [menu.look_labels[0].text, menu.buy_button.text])
		Profile.write_shop(price15 + 7, PackedStringArray(), TestEnv.file(TMP_PROFILE))
		menu._refresh_look()
		_ok("рыбок хватает — кнопка активна", not menu.buy_button.disabled, menu.buy_button.text)
		menu.buy_look()
		_ok("покупка: рыбки списаны, окрас куплен и надет",
				Profile.read_fish(TestEnv.file(TMP_PROFILE)) == 7
				and Profile.read_owned(TestEnv.file(TMP_PROFILE)).has(Shop.key(Profile.Look.COLOR, 15))
				and Profile.Look.part(Profile.load_or_create(TestEnv.file(TMP_PROFILE)).look, Profile.Look.COLOR) == 15
				and not menu.buy_button.visible)
		menu.randomize_look()
		var rl: int = menu.profile.look
		var in_range: bool = true
		for i in Profile.Look.PARTS:
			in_range = in_range and Profile.Look.part(rl, i) < Avatar.VARIANTS[i]
		_ok("«Случайно» в пределах вариантов", in_range
				and menu.color_swatch.color == Avatar.swatch_color(rl), "look=%04x" % rl)
		var all_cats: bool = Avatar.is_cat(rl)
		for k in 12:
			menu.randomize_look()
			all_cats = all_cats and Avatar.is_cat(menu.profile.look)
		menu.profile.look = rl
		menu.profile.save_to(menu.profile_path)
		menu._refresh_look()
		_ok("«Случайно» — всегда котик, не человечек (отзыв ребёнка)", all_cats)
		_check_net_screens(menu)   # MP-H (#93)
		_ok("профиль меню — в Net.local_profile (uid, ник, вид)",
				int(net.local_profile.get("uid", 0)) == menu.profile.uid
				and String(net.local_profile.get("nick", "")) == "Аня"
				and int(net.local_profile.get("look", -1)) == rl)
		var s0: Dictionary = mm.session_for("", false)
		var s1: Dictionary = mm.session_for(" 4242 ", true)
		var s2: Dictionary = mm.session_for("Кербер", false)
		var s3: Dictionary = mm.session_for("-5", false)
		_ok("Net.session: single; сид пусто — −1, число — как есть, текст — hash(); хардкор",
				s0 == {"mode": "single", "seed": -1, "hardcore": false}
				and s1 == {"mode": "single", "seed": 4242, "hardcore": true}
				and int(s2["seed"]) == hash("Кербер") and int(s3["seed"]) == hash("-5"))
		net.local_profile = net_profile0
		menu.queue_free()
		_menu = null
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))

	# --- Язык (docs/adr/0013-localization.md): кнопка «Язык» в настройках и меню по-английски.
	func _check_language() -> void:
		var path: String = TestEnv.file(TMP_PROFILE)
		DirAccess.remove_absolute(path)
		var p: Profile = Profile.load_or_create(path)
		p.nick = "Ann"   # ник — текст игрока: латиницей, чтобы не сойти за непереведённую надпись
		p.save_to(path)
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", path)
		add_child(menu)
		var label: String = String(menu.language_button.text) if menu.language_button != null else ""
		_ok("«Язык» в настройках: называет русский и подписан латиницей — найдёт и тот, кто по-русски не читает",
				menu.language_button != null and menu.language_button.is_inside_tree()
				and (menu.screens["settings"] as Control).is_ancestor_of(menu.language_button)
				and label.contains("Русский") and label.contains("Language"), label)
		menu._on_language_pressed()
		var en_label: String = String(menu.language_button.text)
		_ok("нажатие: язык английский, записан в профиль, кнопка называет его",
				Tr.language() == "en" and Profile.read_language(path) == "en" and en_label.contains("English"), en_label)
		_ok("незаконченный перевод помечен на кнопке и назван в подсказке — или готов",
				Tr.ready("en") or (en_label != tr("Язык · Language: %s") % "English" and menu.language_note().contains("English")),
				"%s / %s" % [en_label, menu.language_note()])
		menu.queue_free()
		# Меню, собранное на каждом переводе (английский, испанский…): на ПК и на телефоне ни
		# одной русской надписи. Перевод догоняет код (ADR-013, § 3.6): пока у языка, кроме
		# английского, есть строки без перевода, они честно идут по-русски — такой язык не сверяем.
		for lang in Tr.languages():
			if lang == Tr.SOURCE:
				continue
			var behind: int = _untranslated_count(lang)
			if lang != "en" and behind > 0:
				_ok("меню «%s»: перевод отстаёт на %d строк — русские надписи пока законны" % [Tr.name_of(lang), behind], true)
				continue
			Tr.set_language(lang, false)
			for phone in [0, 1]:
				var lang_menu = load(MENU_SCENE).instantiate()
				lang_menu.set("profile_path", path)
				lang_menu.set("compact", phone)
				add_child(lang_menu)
				lang_menu.show_workshop()     # строки слотов и главы пишет показ экрана
				lang_menu.show_campaign()
				lang_menu.show_host_form()
				for system in UpdateCheck.FILE_ENDS:
					lang_menu.show_update_steps(system)   # собирается по нажатию «Обновить до X»
				lang_menu.show_screen("main")
				var left: PackedStringArray = PackedStringArray()
				_russian_left(lang_menu, left)
				_ok("меню «%s» (%s): русских надписей нет" % [Tr.name_of(lang), "телефон" if phone == 1 else "ПК"],
						left.is_empty(), "%d: %s" % [left.size(), " | ".join(left.slice(0, 6))])
				lang_menu.queue_free()
		Tr.set_language(Tr.SOURCE, false)
		_ok("дальше проверки снова идут по-русски", Tr.language() == Tr.SOURCE and tr("Назад") == "Назад")
		DirAccess.remove_absolute(path)

	## Сколько строк английского каталога ещё без перевода на язык lang.
	func _untranslated_count(lang: String) -> int:
		var target: Translation = Tr.catalog(lang)
		var en: Translation = Tr.catalog("en")
		if target == null or en == null:
			return 0
		var n: int = 0
		for key in en.get_message_list():
			var k: String = String(key)
			var said: String = String(target.get_message(k.get_slice("\u0004", 1), k.get_slice("\u0004", 0))) \
					if k.contains("\u0004") else String(target.get_message(k))
			if said == "":
				n += 1
		return n

	# --- Напоминание перед первым входом в сеть (docs/adr/0014-kids-safety.md, слой 3).
	# Это не замок: «Понятно» нажимает сам игрок, настройки чата меняются без вопросов.
	func _check_net_rules() -> void:
		var path: String = TestEnv.file(TMP_PROFILE)
		DirAccess.remove_absolute(path)
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", path)
		menu.set("pages_in_browser", false)     # проверка идёт и в окне: браузер не открываем
		add_child(menu)
		menu.show_together()
		var rules: Control = menu.screens["net_rules"]
		# Надписей пять: заголовок, три правила и строка про «мяу».
		_ok("первый вход в сеть: сначала три правила, страница помещается в 720",
				menu.current_screen == "net_rules" and rules.visible and not Profile.read_flag("net", "rules_seen", path)
				and rules.find_children("*", "Label", true, false).size() == 5 and rules.get_combined_minimum_size().y <= 700.0,
				"%s, %.0f px" % [menu.current_screen, rules.get_combined_minimum_size().y])
		# «Взрослым» (ADR-014, слой 8): три строки о том, что делает игра, и две страницы целиком.
		# Браузера в проверке нет — меню запоминает, какую страницу открыло.
		_press(rules, "Взрослым")
		var adults: Control = menu.screens["net_adults"]
		_ok("«Взрослым» с правил: заголовок и три строки, страница помещается в 720",
				menu.current_screen == "net_adults" and adults.visible and not rules.visible
				and adults.find_children("*", "Label", true, false).size() == 4
				and adults.get_combined_minimum_size().y <= 700.0,
				"%s, %.0f px" % [menu.current_screen, adults.get_combined_minimum_size().y])
		_press(adults, "Правила целиком")
		var rules_page: String = menu.page_opened
		_press(adults, "Политика данных")
		_ok("«Правила целиком» и «Политика данных» открывают свои страницы, экран не меняется",
				rules_page == menu.RULES_URL and menu.page_opened == menu.PRIVACY_URL
				and menu.current_screen == "net_adults", "%s | %s" % [rules_page, menu.page_opened])
		# Адрес в меню — страница сайта, который сборщик делает из заготовок (ADR-017, § 3.4).
		# Адрес сайта и его страницы записаны один раз — в tools/store/site.json: переименуют
		# страницу или сайт переедет, и кнопка не уведёт в пустоту.
		var site = JSON.parse_string(FileAccess.get_file_as_string("res://tools/store/site.json"))
		var built: Dictionary = {}
		if site is Dictionary and site.get("pages", null) is Array:
			for p in site["pages"]:
				if FileAccess.file_exists("res://" + String(p["source"])):
					built[String(p["source"])] = String(site["address"]) + String(p["slug"]) + "/"
		_ok("обе страницы меню — те, что сборщик делает из заготовок docs/rules.md и docs/privacy.md",
				String(menu.RULES_URL).begins_with("https://")
				and built.get("docs/rules.md", "") == menu.RULES_URL
				and built.get("docs/privacy.md", "") == menu.PRIVACY_URL, str(built))
		# На другом языке — английские страницы (docs/en/): по-английски и, например, по-турецки.
		var en_pages: Array = []
		for code in ["en", "tr"]:
			if Tr.languages().has(code):
				Tr.set_language(code, false)
				_press(adults, "Правила целиком")
				en_pages.append(menu.page_opened)
				_press(adults, "Политика данных")
				en_pages.append(menu.page_opened)
		Tr.set_language(Tr.SOURCE, false)
		_press(adults, "Правила целиком")
		_ok("не по-русски «Правила целиком» и «Политика данных» открывают английские страницы из docs/en/, по-русски — снова русские",
				en_pages == [menu.RULES_URL_EN, menu.PRIVACY_URL_EN, menu.RULES_URL_EN, menu.PRIVACY_URL_EN]
				and built.get("docs/en/rules.md", "") == menu.RULES_URL_EN
				and built.get("docs/en/privacy.md", "") == menu.PRIVACY_URL_EN
				and menu.page_opened == menu.RULES_URL, "%s | %s" % [str(en_pages), menu.page_opened])
		menu.go_back()
		_ok("«Назад» со страницы взрослых — к правилам; правила этим не приняты",
				menu.current_screen == "net_rules" and not Profile.read_flag("net", "rules_seen", path))
		_press(rules, "Взрослым")
		_press(adults, "Назад")
		_ok("…и кнопка «Назад» на самой странице — туда же", menu.current_screen == "net_rules", menu.current_screen)
		menu.go_back()
		_ok("«Назад» с непринятых правил — в меню, а не в сеть", menu.current_screen == "main", menu.current_screen)
		menu.show_together()
		_ok("«Назад» правил не засчитывает: в следующий раз они снова тут", menu.current_screen == "net_rules")
		_press(rules, "Понятно")
		_ok("«Понятно» — экран сети, в профиле записано", menu.current_screen == "together"
				and Profile.read_flag("net", "rules_seen", path))
		menu.show_screen("main")
		menu.show_together()
		_ok("второй раз правила не показываются", menu.current_screen == "together")
		# Правила под рукой и после первого раза: кнопка на «Вместе по сети».
		_press(menu.screens["together"], "Правила")
		_ok("«Правила» на «Вместе по сети» открывают те же три правила", menu.current_screen == "net_rules")
		menu.go_back()
		_ok("принятые правила: «Назад» возвращает на «Вместе по сети»", menu.current_screen == "together",
				menu.current_screen)
		_press(menu.screens["together"], "Правила")
		_press(rules, "Назад")
		_ok("…и кнопка «Назад» на самой странице — туда же", menu.current_screen == "together", menu.current_screen)
		# Замка нет (ADR-014, § 3.5): чат на устройстве включается так же просто, как выключается.
		Profile.write_chat(ChatRules.Mode.OFF, path)
		menu.show_screen("settings")
		menu.chat_button.pressed.emit()
		_ok("свой текст в «Настройках» включается одним нажатием, без вопросов",
				Profile.read_chat(path) == ChatRules.Mode.TEXT and menu.current_screen == "settings",
				menu.chat_button.text)
		# Геймпад (docs/adr/0032-gamepad.md): B — «Назад», но с главного экрана игру не закрывает;
		# играют геймпадом — на новом экране фокус на первой кнопке.
		var pad = load("res://scripts/core/game_pad.gd")
		pad.reset()
		var b_back: InputEventJoypadButton = InputEventJoypadButton.new()
		b_back.button_index = JOY_BUTTON_B
		b_back.pressed = true
		menu._input(b_back)
		var from_settings: String = menu.current_screen
		menu._input(b_back)
		_ok("B геймпада — «Назад»: с настроек — на главный экран; на главном — ничего, игра не закрывается",
				from_settings == "main" and menu.current_screen == "main", from_settings)
		menu.show_screen("settings")
		var mouse_focus: Control = menu.get_viewport().gui_get_focus_owner()
		var settings: Control = menu.screens["settings"]
		pad.note(b_back)
		menu.show_screen("main")
		menu.show_screen("settings")
		var focused: Control = menu.get_viewport().gui_get_focus_owner()
		_ok("играют геймпадом — на новом экране фокус на первой кнопке; мышью — фокус не ставится",
				focused is BaseButton and settings.is_ancestor_of(focused)
				and (mouse_focus == null or not settings.is_ancestor_of(mouse_focus)),
				"%s / %s" % [str(focused), str(mouse_focus)])
		pad.reset()
		menu.queue_free()
		DirAccess.remove_absolute(path)

	## Нажать кнопку с такой надписью под узлом.
	func _press(node: Node, text: String) -> void:
		for b in node.find_children("*", "Button", true, false):
			if (b as Button).text == text:
				(b as Button).pressed.emit()
				return

	## Русские надписи под узлом node — так, как их покажет движок (свою надпись, подсказку
	## и текст-заглушку поля он переводит сам). Путь к папке игры — не надпись.
	func _russian_left(node: Node, out: PackedStringArray) -> void:
		if node is Control:
			var shown: PackedStringArray = PackedStringArray()
			if node is Label or node is Button:
				shown.append(node.atr(String(node.text)))
			if node is LineEdit:
				shown.append(node.atr(String(node.placeholder_text)))
			shown.append(node.atr(String((node as Control).tooltip_text)))
			for text in shown:
				if _has_cyrillic(text) and not text.begins_with(OS.get_user_data_dir()) and not out.has(text):
					out.append(text)
		for child in node.get_children():
			_russian_left(child, out)

	func _has_cyrillic(text: String) -> bool:
		for i in text.length():
			var code: int = text.unicode_at(i)
			if code >= 0x0400 and code <= 0x04FF:
				return true
		return false

	# --- Проверка обновления (#300): чистые функции и ссылка в меню, без сети
	func _check_update() -> void:
		print("== Обновления ==")
		var html: String = "https://github.com/grikirster-stack/glitch-core/releases/tag/v0.6.5"
		var apk: String = "https://github.com/grikirster-stack/glitch-core/releases/download/v0.6.5/glitch-core-v0.6.5-android.apk"
		var linux_url: String = "https://github.com/grikirster-stack/glitch-core/releases/download/v0.6.5/glitch-core-v0.6.5-linux-x86_64.zip"
		var win_url: String = "https://github.com/grikirster-stack/glitch-core/releases/download/v0.6.5/glitch-core-v0.6.5-windows-x86_64.zip"
		var body: String = JSON.stringify({
			"tag_name": "v0.6.5",
			"html_url": html,
			"draft": false,
			"prerelease": false,
			"assets": [
				{"name": "glitch-core-v0.6.5-android.apk", "browser_download_url": apk},
				{"name": "glitch-core-v0.6.5-linux-x86_64.zip", "browser_download_url": linux_url},
				{"name": "glitch-core-v0.6.5-windows-x86_64.zip", "browser_download_url": win_url},
			],
		})
		var got: Dictionary = UpdateCheck.parse_release(body)
		var files: Dictionary = {"Android": apk, "Linux": linux_url, "Windows": win_url}
		_ok("релиз с тремя ассетами: тег, страница и файл для каждой системы",
				got == {"tag": "0.6.5", "html_url": html, "files": files}, str(got))
		var no_apk: Dictionary = UpdateCheck.parse_release(JSON.stringify({
			"tag_name": "v0.6.5", "html_url": html, "draft": false, "prerelease": false,
			"assets": [{"name": "notes.txt", "browser_download_url": linux_url}],
		}))
		_ok("в релизе одни заметки: файлов игры нет, страница остаётся",
				no_apk == {"tag": "0.6.5", "html_url": html, "files": {}}, str(no_apk))
		var rejected: bool = true
		var cases: Array = [
			{"tag_name": "v0.6.5", "html_url": html, "draft": true, "prerelease": false, "assets": []},
			{"tag_name": "v0.6.5", "html_url": html, "draft": false, "prerelease": true, "assets": []},
			{"tag_name": "nightly", "html_url": html, "draft": false, "prerelease": false, "assets": []},
			{"tag_name": "v1.2", "html_url": html, "draft": false, "prerelease": false, "assets": []},
			{"tag_name": "v0.6.5", "html_url": "http://github.com/grikirster-stack/glitch-core/releases/tag/v0.6.5",
					"draft": false, "prerelease": false, "assets": []},
			{"tag_name": "v0.6.5", "html_url": "https://example.com/releases/tag/v0.6.5",
					"draft": false, "prerelease": false, "assets": []},
			["не словарь"],
		]
		for c in cases:
			var text: String = JSON.stringify(c) if typeof(c) == TYPE_DICTIONARY else "[]"
			if not UpdateCheck.parse_release(text).is_empty():
				rejected = false
		_ok("черновик, пререлиз, битый тег, http, чужой хост и не-словарь отброшены",
				rejected and UpdateCheck.parse_release("не json").is_empty()
				and UpdateCheck.parse_release("").is_empty())
		var apk_alien: Dictionary = UpdateCheck.parse_release(JSON.stringify({
			"tag_name": "v0.6.5", "html_url": html, "draft": false, "prerelease": false,
			"assets": [{"name": "glitch-core-v0.6.5-android.apk",
					"browser_download_url": "https://evil.example/glitch-core.apk"}],
		}))
		_ok("APK с чужого хоста не берём", apk_alien.get("files", {"x": "x"}) == {}, str(apk_alien))
		_ok("версия: равно и старше — не новее, 0.6.10 новее 0.6.9, «dev» — нет",
				not UpdateCheck.is_newer("0.6.5", "0.6.5")
				and not UpdateCheck.is_newer("0.6.5", "0.6.4")
				and UpdateCheck.is_newer("0.6.5", "0.6.6")
				and UpdateCheck.is_newer("0.6.9", "0.6.10")
				and not UpdateCheck.is_newer("0.6.10", "0.6.9")
				and not UpdateCheck.is_newer("dev", "0.6.5")
				and not UpdateCheck.is_newer("0.6.5", "dev")
				and not UpdateCheck.is_newer("", "1.0.0")
				and UpdateCheck.is_newer("0.6.5", "v0.7.0"))
		_ok("спрашивать только релизную сборку с окном",
				not UpdateCheck.should_check("0.6.4", true)
				and not UpdateCheck.should_check("dev", false)
				and not UpdateCheck.should_check("", false)
				and not UpdateCheck.should_check("nightly", false)
				and UpdateCheck.should_check("0.6.4", false))
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(menu)
		var before: String = String(menu.version_label.text)
		_ok("без обновления кнопки «Обновить» нет", menu.update_button != null and not menu.update_button.visible
				and before.contains(Profile.build_version()))
		menu._apply_update({"tag": "0.6.5", "html_url": html, "files": files})
		var want_url: String = String(files.get(OS.get_name(), html))
		_ok("найденное обновление: кнопка «Обновить до 0.6.5» высотой под палец, ссылка сохранена",
				String(menu.version_label.text) == "версия %s · вышла 0.6.5" % Profile.build_version()
				and menu._update_targets == PackedStringArray([want_url]) and menu.update_tag == "0.6.5"
				and menu.update_button.visible and String(menu.update_button.text) == "Обновить до 0.6.5"
				and menu.update_button.custom_minimum_size.y >= menu.BUTTON_H,
				"%s · %s" % [String(menu.version_label.text), String(menu.update_button.text)])
		menu._apply_update({})
		_ok("пустой ответ кнопку не портит", menu._update_targets == PackedStringArray([want_url])
				and String(menu.update_button.text) == "Обновить до 0.6.5")
		# Нажали «Обновить»: перед скачиванием спрашиваем ещё раз. Ответ — версия свежее.
		var newer_html: String = "https://github.com/grikirster-stack/glitch-core/releases/tag/v0.6.7"
		var newer: String = JSON.stringify({"tag_name": "v0.6.7", "html_url": newer_html, "assets": []})
		menu._on_recheck_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), newer.to_utf8_buffer())
		_ok("перед скачиванием нашлась версия свежее — открываем её; файлов в релизе нет — ведём на его страницу",
				menu.update_tag == "0.6.7" and menu.update_opened == newer_html
				and String(menu.update_button.text) == "Обновить до 0.6.7" and not menu.update_button.disabled
				and menu.current_screen == "main" and not menu.screens.has("update"),
				"%s → %s, экран %s" % [menu.update_tag, menu.update_opened, menu.current_screen])
		# Ответ — версия старее показанной или сети нет: остаётся та, о которой знаем.
		menu.update_opened = ""
		var older: String = JSON.stringify({"tag_name": "v0.6.6",
				"html_url": "https://github.com/grikirster-stack/glitch-core/releases/tag/v0.6.6", "assets": []})
		menu._on_recheck_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), older.to_utf8_buffer())
		var kept: bool = menu.update_tag == "0.6.7" and menu.update_opened == newer_html
		menu.update_opened = ""
		menu._on_recheck_completed(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), PackedByteArray())
		_ok("ответ старее или сети нет — открываем ту версию, о которой знаем",
				kept and menu.update_tag == "0.6.7" and menu.update_opened == newer_html)
		_check_update_steps(menu, files)
		# Проверка идёт и с окном (godot --path . -- --test), но браузер и магазин не трогает.
		_ok("в проверке «Обновить» ссылку только запоминает: наружу не открыто ничего",
				TestEnv.active() and not menu.links_outside() and menu.links_opened == 0, "открыто %d" % menu.links_opened)
		menu.queue_free()
		_check_store_update(body)
		_check_channel_worlds()
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))


	## Файл игры качается в браузере, а открыть его надо самому: после «Обновить» меню показывает, что
	## делать, по шагам — на каждой системе свои.
	func _check_update_steps(menu, files: Dictionary) -> void:
		var wants: Dictionary = {
			"Windows": [3, "«Извлечь все»", "запусти glitch-core.exe"],
			"Linux": [3, "Распакуй", "запусти glitch-core.x86_64"],
			"Android": [2, "Открой скачанный файл", "«Обновить»"],
		}
		for system in wants:
			var link: String = String(files[system])
			menu._update_targets = PackedStringArray([link])
			menu.show_screen("main")
			menu.update_button.pressed.emit()
			var page: Control = menu.screens.get("update")
			_ok("«Обновить» на %s: открыт файл своей системы, меню — на экране «Новая версия», второй кнопки в углу нет" % system,
					menu.update_opened == link and menu.current_screen == "update" and page != null and page.visible
					and not menu.update_button.visible,
					"%s, экран %s" % [menu.update_opened, menu.current_screen])
			if page == null:
				continue
			var said: PackedStringArray = PackedStringArray()
			for l in page.find_children("*", "Label", true, false):
				(l as Label).size.x = (l as Label).custom_minimum_size.x   # высота строк — уже с переносами
				said.append(String((l as Label).text))
			var steps: PackedStringArray = PackedStringArray()
			for text in said:
				if text.length() > 2 and text.substr(1, 2) == ". ":
					steps.append(text)
			var told: String = "\n".join(steps)
			_ok("…%s: версия в заголовке, шаги по порядку, миры и котик останутся; помещается в 720" % system,
					said.size() > 0 and said[0] == "Новая версия %s" % menu.update_tag and steps.size() == int(wants[system][0])
					and told.contains(String(wants[system][1])) and told.contains(String(wants[system][2]))
					and told.contains("Твои миры и котик останутся") and page.get_combined_minimum_size().y <= 700.0,
					"%.0f px: %s" % [page.get_combined_minimum_size().y, told])
			var names: PackedStringArray = PackedStringArray()
			for b in page.find_children("*", "Button", true, false):
				names.append(String((b as Button).text))
			# Пока старая игра открыта, её папку не удалить: на ПК рядом «Выход». Телефон ставит поверх.
			_ok("…%s: «Назад», «Скачать ещё раз»%s" % [system, "" if system == "Android" else " и «Выход»"],
					names.has("Назад") and names.has("Скачать ещё раз") and names.has("Выход") == (system != "Android"),
					", ".join(names))
			menu.update_opened = ""
			_press(page, "Скачать ещё раз")
			var fresh: Control = menu.screens.get("update")
			_ok("…%s: «Скачать ещё раз» открывает тот же файл, страница собрана заново и одна" % system,
					menu.update_opened == link and fresh != page and fresh.visible and not page.visible)
			_press(fresh, "Назад")
			_ok("…%s: «Назад» — на главный экран, кнопка обновления на месте" % system,
					menu.current_screen == "main" and not fresh.visible and menu.update_button.visible)
		# Кнопка в углу видна и в лобби: файл качается, но от друзей, которые там собрались, не уводим.
		for busy in ["connecting", "lobby"]:
			menu.show_screen(busy)
			menu.update_opened = ""
			menu.update_button.pressed.emit()
			_ok("«Обновить» с экрана %s: файл открыт, экран прежний" % busy,
					menu.update_opened == String(files["Android"]) and menu.current_screen == busy
					and (menu.screens[busy] as Control).visible, "%s, экран %s" % [menu.update_opened, menu.current_screen])
		menu.show_screen("main")


	## Сборка для магазина (Store, ADR-015, этап В3): про версию спрашивает файл канала, за
	## обновлением ведёт в свой магазин. release_body — ответ релизов GitHub: ей он не нужен.
	func _check_store_update(release_body: String) -> void:
		var channel: String = JSON.stringify({"format": "glitch-channel/1", "channel": "stable", "build": "v0.70.0"})
		_ok("файл канала: версия, которая лежит в магазинах; миров в файле нет — список пуст",
				UpdateCheck.parse_channel(channel) == {"tag": "0.70.0", "worlds": []}, str(UpdateCheck.parse_channel(channel)))
		var junk: Array = [
			"не json", "[]", JSON.stringify({"format": "чужой/1", "channel": "stable", "build": "v0.70.0"}),
			JSON.stringify({"format": "glitch-channel/1", "channel": "latest", "build": "v0.70.0"}),
			JSON.stringify({"format": "glitch-channel/1", "channel": "stable", "build": 70}),
			JSON.stringify({"format": "glitch-channel/1", "channel": "stable", "build": "v0.70"}),
			JSON.stringify({"format": "glitch-channel/1", "channel": "stable"}),
		]
		var rejected: bool = true
		for text in junk:
			if not UpdateCheck.parse_channel(String(text)).is_empty():
				rejected = false
		_ok("не файл канала, чужой канал и версия не того вида отброшены", rejected)
		var ours: Dictionary = UpdateCheck.parse_channel(FileAccess.get_file_as_string("res://channels/stable.json"))
		_ok("файл канала в репозитории читается игрой", not ours.is_empty() and UpdateCheck.should_check(String(ours.get("tag", "")), false),
				str(ours))
		var presets: String = FileAccess.get_file_as_string("res://export_presets.cfg")
		_ok("имя пакета в ссылках на магазин — то же, что у сборки Android",
				presets.contains("package/unique_name=\"%s\"" % Store.PACKAGE), Store.PACKAGE)
		# Сборка с GitHub.
		Store.test_id = ""
		var menu = load(MENU_SCENE).instantiate()
		_ok("сборка с GitHub: про версию спрашивает релизы GitHub, ссылок на магазин нет", not Store.is_store()
				and menu.update_source() == UpdateCheck.RELEASES_URL and Store.links().is_empty()
				and menu.update_found(channel).is_empty() and not menu.update_found(release_body).is_empty())
		var release: Dictionary = menu.update_found(release_body)
		var each_own: bool = true
		for system in UpdateCheck.FILE_ENDS:
			var link: String = String(menu.update_targets(release, system)[0])
			each_own = each_own and link.ends_with(String(UpdateCheck.FILE_ENDS[system])) and UpdateCheck.system_of(link) == system
		_ok("сборка с GitHub: у Android, Windows и Linux — файл своей системы", each_own, str(release))
		_ok("нет файла или система другая — страница релиза, и файлом игры она не считается",
				menu.update_targets(release, "macOS") == PackedStringArray([release["html_url"]])
				and menu.update_targets({"html_url": release["html_url"]}, "Windows") == PackedStringArray([release["html_url"]])
				and UpdateCheck.system_of(String(release["html_url"])) == "")
		# Сборки для магазинов.
		var want: Dictionary = {
			"getapps": ["mimarket://details?id=com.glitchcore.game", "https://global.app.mi.com/details?id=com.glitchcore.game"],
			"rustore": ["rustore://apps.rustore.ru/app/com.glitchcore.game", "https://www.rustore.ru/catalog/app/com.glitchcore.game"],
			"gplay": ["market://details?id=com.glitchcore.game", "https://play.google.com/store/apps/details?id=com.glitchcore.game"],
		}
		var linked: bool = Store.IDS.size() == want.size()
		for store in want:
			Store.test_id = store
			if Store.id() != store or Array(menu.update_targets({}, "Android")) != want[store] \
					or Array(menu.update_targets({}, "Windows")) != [want[store][1]]:
				linked = false
		_ok("у каждого магазина на Android две ссылки, на ПК только веб-страница", linked, str(Store.IDS))
		Store.test_id = "appstore"
		_ok("неизвестный магазин — это сборка с GitHub", Store.id() == "" and not Store.is_store())
		Store.test_id = "getapps"
		menu.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(menu)
		var found: Dictionary = menu.update_found(channel)
		_ok("сборка для магазина: про версию спрашивает файл канала; ответ релизов GitHub ей не годится",
				menu.update_source() == UpdateCheck.CHANNEL_URL and menu.update_found(release_body).is_empty()
				and found == {"tag": "0.70.0", "html_url": want["getapps"][1], "files": {}}, str(found))
		var version_key: String = "application/config/version"
		var saved_version: Variant = ProjectSettings.get_setting(version_key, null)
		ProjectSettings.set_setting(version_key, "0.70.0")
		var older: String = channel.replace("v0.70.0", "v0.69.9")
		for invalid in [channel, older, release_body, "не JSON"]:
			menu._on_update_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
					String(invalid).to_utf8_buffer())
		var next: String = channel.replace("v0.70.0", "v0.71.0")
		menu._on_update_completed(HTTPRequest.RESULT_SUCCESS, 503, PackedStringArray(), next.to_utf8_buffer())
		menu._on_update_completed(HTTPRequest.RESULT_TIMEOUT, 0, PackedStringArray(), next.to_utf8_buffer())
		_ok("GetApps: нет кнопки при той же или старой версии, неответе и чужом формате",
				not menu.update_button.visible and menu._update_targets.is_empty() and menu.update_tag == "")
		menu._on_update_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), next.to_utf8_buffer())
		var expected: PackedStringArray = menu.update_targets(found, OS.get_name())
		_ok("GetApps: ответ с новой версией показывает кнопку своего магазина",
				menu.update_button.visible and String(menu.update_button.text) == "Обновить до 0.71.0"
				and menu._update_targets == expected, str(menu._update_targets))
		menu.update_button.pressed.emit()
		_ok("GetApps: нажатие открывает первый адрес для этой платформы; про архив не рассказывает — ставит магазин",
				menu.update_opened == expected[0] and not menu.update_button.disabled
				and not menu.screens.has("update"), menu.update_opened)
		menu._on_recheck_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), release_body.to_utf8_buffer())
		_ok("нажатие: ответ релизов GitHub ничего не меняет — открыт магазин",
				menu.update_tag == "0.71.0" and menu.update_opened == expected[0], menu.update_opened)
		var newer: String = channel.replace("v0.70.0", "v0.72.0")
		menu._on_recheck_completed(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(), newer.to_utf8_buffer())
		_ok("пока меню стояло, канал сдвинулся — кнопка зовёт на версию свежее, всё в тот же магазин",
				menu.update_tag == "0.72.0" and menu.update_opened == expected[0])
		_check_store_launch(menu, found, want["getapps"])
		_ok("сборка для магазина в проверке: ни приложение магазина, ни браузер не открыты",
				menu.links_opened == 0, "открыто %d" % menu.links_opened)
		menu.queue_free()
		ProjectSettings.set_setting(version_key, saved_version)
		Store.test_id = "?"


	## Подставляем ответ ОС, чтобы пройти оба пути и не открывать чужих окон.
	func _check_store_launch(menu, found: Dictionary, links: Array) -> void:
		var tried: Array[String] = []
		var android: PackedStringArray = menu.update_targets(found, "Android")
		var desktop: PackedStringArray = menu.update_targets(found, "Windows")
		var ok_open: Callable = func(url: String) -> int:
			tried.append(url)
			return OK
		var no_app: Callable = func(url: String) -> int:
			tried.append(url)
			return OK if url == links[1] else ERR_CANT_OPEN
		var opened: String = menu.open_update_targets(android, ok_open)
		_ok("Android: приложение GetApps открылось — браузер не открываем",
				opened == links[0] and tried == [links[0]], str(tried))
		tried.clear()
		opened = menu.open_update_targets(android, no_app)
		_ok("Android: приложение GetApps недоступно — только веб-страница GetApps, не GitHub",
				opened == links[1] and tried == links, str(tried))
		tried.clear()
		opened = menu.open_update_targets(desktop, no_app)
		_ok("ПК: адрес приложения GetApps даже не пробуем",
				opened == links[1] and tried == [links[1]], str(tried))


	## Миры из файла канала (ADR-015, этап В4): сборка для магазина берёт их адреса из файла,
	## которым уже спрашивает версию; список сборки остаётся запасным.
	func _check_channel_worlds() -> void:
		WorldList.forget_learned()
		WorldList.forget_channel()
		var built: Array = WorldList.builtin()["worlds"]
		var file: String = JSON.stringify({"format": "glitch-channel/1", "channel": "stable", "build": "v0.70.0", "worlds": [
			{"id": "murgrad", "addr": "new-tunnel.example.org:40001"},
			{"id": "sky_harbor", "title": "Небесная гавань", "addr": "sky.example.org:40002", "biome": "snow",
				"art": WorldList.WORLDS[1]["art"]},
			{"id": "kosmosklon", "addr": "не адрес"},
			{"id": "murgrad", "addr": "second.example.org:1"},
			{"id": "nameless", "addr": "nameless.example.org:40004"},
			"мусор",
		]})
		var read: Dictionary = WorldList.read_channel(UpdateCheck.parse_channel(file)["worlds"])
		_ok("разбор списка: годных миров два, про каждую кривую запись — строка",
				(read["worlds"] as Array).size() == 2 and (read["raw"] as Array).size() == 2
				and (read["errors"] as Array).size() == 4, str(read["errors"]))
		# Сборка с GitHub: её список — в ней самой.
		Store.test_id = ""
		var plain = load(MENU_SCENE).instantiate()
		plain.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(plain)
		_ok("сборка с GitHub файл канала не читает: миры прежние", not plain.channel_worlds(file)
				and WorldList.channel.is_empty() and WorldList.current()["worlds"] == built
				and plain.world_cards.size() == built.size())
		plain.queue_free()
		# Сборка для магазина.
		Store.test_id = "getapps"
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(menu)
		_ok("сборка для магазина, файла канала ещё не было: список сборки",
				menu.world_cards.size() == built.size() and String(menu.world_cards[0].world["host"]) == String(built[0]["host"]))
		var changed: bool = menu.channel_worlds(file)
		var now: Array = WorldList.current()["worlds"]
		_ok("файл канала назвал миры: у знакомого — новый адрес, а название и открытка из сборки",
				changed and now.size() == 2 and String(now[0]["id"]) == "murgrad"
				and String(now[0]["host"]) == "new-tunnel.example.org" and int(now[0]["port"]) == 40001
				and String(now[0]["title"]) == String(built[0]["title"]) and now[0]["art"] == built[0]["art"]
				and String(now[0]["about"]) == String(built[0]["about"]), str(now[0].get("host", "")) if not now.is_empty() else "пусто")
		_ok("новый мир встал карточкой: название и открытка из файла, подпись — по краю; кривые записи, повтор и мир без названия пропущены",
				now.size() == 2 and String(now[1]["id"]) == "sky_harbor" and String(now[1]["title"]) == "Небесная гавань"
				and String(now[1]["host"]) == "sky.example.org" and String(now[1]["about"]) == String(WorldList.BIOME_ABOUT["snow"])
				and now[1]["art"] == WorldList.WORLDS[1]["art"]
				and menu.world_cards.size() == 2 and String(menu.world_cards[1].world["id"]) == "sky_harbor",
				"карточек %d" % menu.world_cards.size())
		# Слова из файла видит ребёнок — фильтр чата; рисунок не того размера — открытка по краю.
		var rude: Dictionary = WorldList.read_channel([{"id": "bad_words", "title": "Мир дураков", "addr": "x.example.org:1",
				"about": "звони 89161234567", "art": ["коротко"]}])
		var rude_world: Dictionary = rude["worlds"][0] if not (rude["worlds"] as Array).is_empty() else {}
		_ok("название и подпись из файла проходят фильтр чата; кривой рисунок — мир остаётся, открытка по краю",
				not rude_world.is_empty() and not String(rude_world["title"]).contains("дурак")
				and not String(rude_world["about"]).contains("89161234567") and (rude_world["art"] as Array).is_empty()
				and (rude["errors"] as Array).size() == 1, "%s | %s | %s" % [String(rude_world.get("title", "")),
				String(rude_world.get("about", "")), str(rude["errors"])])
		_ok("мира, которого файл не назвал, в меню нет; тот же файл второй раз ничего не меняет",
				not _has_world(now, "rubber_forest") and not menu.channel_worlds(file) and menu.world_cards.size() == 2)
		# Соседей называют свои миры — теперь это миры файла.
		var link: Array = WorldList.clean_links([{"id": "star_garden", "name": "Звёздный сад", "addr": "star.example.org:40003",
				"biome": "meadow"}])
		_ok("мир из файла канала называет соседей; мир, которого в файле нет, уже не свой",
				not WorldList.learn("kosmosklon", link) and WorldList.learn("sky_harbor", link)
				and (WorldList.current()["worlds"] as Array).size() == 3 and _has_world(WorldList.current()["worlds"], "star_garden"))
		menu.queue_free()
		# Следующий запуск: устройство список помнит.
		WorldList.forget_channel(true)
		var again = load(MENU_SCENE).instantiate()
		again.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(again)
		_ok("следующий запуск: карточки сразу с адресами из файла канала, до ответа сети",
				again.world_cards.size() == 3 and String(again.world_cards[0].world["host"]) == "new-tunnel.example.org"
				and String(again.world_cards[1].world["title"]) == "Небесная гавань",
				"карточек %d" % again.world_cards.size())
		var foreign: String = JSON.stringify({"format": "чужой/1", "channel": "stable", "build": "v0.70.0", "worlds": []})
		_ok("не файл канала списка не меняет", not again.channel_worlds("не json") and not again.channel_worlds(foreign)
				and WorldList.channel.size() == 2 and again.world_cards.size() == 3)
		# Миров в файле не стало — запасной список сборки.
		var bare: String = JSON.stringify({"format": "glitch-channel/1", "channel": "stable", "build": "v0.70.0"})
		_ok("файл канала без миров: меню возвращается к списку сборки, устройство прежний список забывает",
				again.channel_worlds(bare) and WorldList.current()["worlds"] == built and again.world_cards.size() == built.size()
				and not FileAccess.file_exists(WorldList.channel_path()))
		_ok("соседи, которых назвал мир не из сборки, забыты вместе с ним", WorldList.learned.is_empty(), str(WorldList.learned))
		again.queue_free()
		Store.test_id = "?"
		WorldList.forget_channel()
		WorldList.forget_learned()
		# Файл канала в репозитории: его прямо сейчас читают сборки из магазина.
		var ours: Dictionary = UpdateCheck.parse_channel(FileAccess.get_file_as_string("res://channels/stable.json"))
		var ours_read: Dictionary = WorldList.read_channel(ours.get("worlds", []))
		_ok("файл канала в репозитории: миры читаются без ошибок, ни одна запись не пропущена",
				not ours.is_empty() and (ours_read["errors"] as Array).is_empty()
				and (ours_read["worlds"] as Array).size() == (ours.get("worlds", []) as Array).size()
				and (ours_read["worlds"] as Array).size() >= 1,
				"миров %d, ошибки: %s" % [(ours_read["worlds"] as Array).size(), str(ours_read["errors"])])


	func _has_world(list: Array, id: String) -> bool:
		for w in list:
			if String(w["id"]) == id:
				return true
		return false


	# --- Телефон (§ 8.3): имя и вид — на экране «Твой герой», на главном — кнопка «Герой».
	func _check_compact() -> void:
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", TestEnv.file(TMP_PROFILE))
		menu.set("compact", 1)
		add_child(menu)
		_ok("телефон: экран «Твой герой», кнопка «Герой: ник», имени и стрелок на главном нет",
				menu.screens.has("hero") and menu.hero_button != null
				and String(menu.hero_button.text).begins_with("Герой: ")
				and not menu.nick_edit.is_visible_in_tree()
				and not (menu.look_arrows[0] as Button).is_visible_in_tree()
				and menu.look_arrows.size() == Profile.Look.PARTS * 2, str(menu.hero_button.text))
		menu.show_screen("hero")
		_ok("«Герой» — имя и стрелки вида видны", menu.current_screen == "hero"
				and menu.nick_edit.is_visible_in_tree() and (menu.look_arrows[0] as Button).is_visible_in_tree())
		menu.step_part(Profile.Look.COLOR, 1)
		_ok("превью экрана героя — того же вида", menu.hero_preview != null
				and menu.hero_preview.look == menu.profile.look)
		menu.go_back()
		_ok("«Назад» с экрана героя — главный экран", menu.current_screen == "main")
		_ok("меню не меньше 100 %", float(menu.menu_scale) >= 1.0, str(menu.menu_scale))
		# Отзыв с телефона: примерил платную одёжку — «Купить…» вытолкнула «Готово» за экран.
		menu.show_screen("hero")
		var kept: int = int(menu.profile.look)
		var paid: bool = false
		for k in 4:
			menu.step_part(Profile.Look.ACCESSORY, 1)
			if menu.buy_button.visible:
				paid = true
				break
		var done_btn: Button = null
		for b in menu._hero_page.find_children("*", "Button", true, false):
			if String((b as Button).text) == "Готово":
				done_btn = b
		_ok("телефон: «Готово» — под котиком, слева от строк вида и лавки (не уезжает вниз)",
				done_btn != null and done_btn.get_parent() != menu.buy_button.get_parent())
		menu.hero_done()
		_ok("телефон: «Готово» с некупленной примеркой — главный экран, вид прежний и сказано почему",
				paid and menu.current_screen == "main" and int(menu.profile.look) == kept
				and menu.trial_look < 0 and String(menu.status_label.text).contains("не куплен"),
				String(menu.status_label.text))
		# «Назад» Android при открытом окне обмена закрывает окно, а не экран: с главного экрана
		# игра закрывалась, хотя ребёнок хотел закрыть окно «Принять от друга».
		menu.show_screen("hero")
		menu._receive_friend_copy()
		var opened: Array = menu.get_children().filter(_friend_open)
		menu.go_back()
		_ok("«Назад» при окне «Принять от друга» закрывает окно, экран остаётся",
				opened.size() == 1 and (opened[0] as Control).get_parent() == menu
				and menu.current_screen == "hero" and menu.get_children().filter(_friend_open).is_empty(),
				menu.current_screen)
		menu.go_back()
		_ok("следующий «Назад» — как прежде, на главный экран", menu.current_screen == "main")
		menu.queue_free()
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))

	## Окно обмена (FriendSharePanel) открыто: по методу, а не по классу — инструмент
	## собирается и без автозагрузок.
	func _friend_open(n: Node) -> bool:
		return n.has_method("open_receive") and (n as CanvasItem).visible and not n.is_queued_for_deletion()

	# --- Сетевые экраны меню (MP-H, #93): переходы, поля по умолчанию, «Недавние»
	func _check_net_screens(menu) -> void:
		var net: Node = get_tree().root.get_node("Net")
		_ok("экраны построены: свободная, мастерская, ателье, вместе, правила сети, взрослым, наши миры, настройки, об игре, создать, найти, по IP, подключение, лобби, загрузка, главы",
				menu.screens.size() == 17 and menu.screens.has("campaign") and menu.screens.has("free") and menu.screens.has("worlds")
				and menu.screens.has("about")
				and menu.screens.has("net_rules") and menu.screens.has("net_adults")
				and menu.screens.has("workshop") and menu.screens.has("atelier")
				and menu.screens.has("together") and menu.screens.has("settings") and menu.current_screen == "main"
				and not menu.screens["host"].visible and menu.screens["main"].visible)
		_ok("детское меню: «Играть» — глава 1, сеть и сид не на первом экране",
				menu.play_chapter == "postcard" and menu.play_button.text.contains("глава 1")
				and not menu.net_buttons[0].is_visible_in_tree() and not menu.seed_edit.is_visible_in_tree(),
				menu.play_button.text)
		var all_chapters: PackedStringArray = PackedStringArray(load("res://scripts/campaign/campaign.gd").CHAPTERS)
		_ok("«Играть»: следующая — первая непройденная открытая; всё пройдено — пусто",
				menu.next_chapter(PackedStringArray()) == "postcard"
				and menu.next_chapter(PackedStringArray(["dig", "fire"])) == "postcard"
				and menu.next_chapter(PackedStringArray(["postcard","post_radio"])) == "post_cargo"
				and menu.next_chapter(all_chapters) == "")
		# «Звук» в настройках: громко → средне → тихо → выключен → громко; действует сразу
		# (шина Master) и пишется в профиль. Страница настроек помещается по высоте.
		var sfx: Node = get_tree().root.get_node("Sfx")
		var bus: int = AudioServer.get_bus_index("Master")
		var path: String = menu.profile_path
		var seen: Array = [Profile.read_sound(path)]
		var states: Array = []
		for step in 4:
			menu.sound_button.pressed.emit()
			seen.append(Profile.read_sound(path))
			states.append([AudioServer.is_bus_mute(bus), snappedf(AudioServer.get_bus_volume_db(bus), 0.1)])
		_ok("«Звук»: громко → средне → тихо → выключен → громко, шина Master слушается сразу",
				seen == [3, 2, 1, 0, 3] and states == [[false, -8.0], [false, -18.0], [true, 0.0], [false, 0.0]]
				and menu.sound_button.text == "Звук: громко", "%s %s «%s»" % [str(seen), str(states), menu.sound_button.text])
		sfx.call("apply_volume", Profile.SOUND_MAX)
		# «Знаки цвета на лучах» (ADR-030): в одной ячейке с «Меньше глитча», нет → да → нет;
		# пишется в профиль и сразу включает знаки (ColorMarks).
		var marks: Button = menu.marks_button
		var marks0: bool = Profile.read_color_marks(path)
		var marks_text0: String = marks.text if marks != null else ""
		var same_cell: bool = marks != null and menu.screens["settings"].is_ancestor_of(marks)
		if marks != null:
			marks.pressed.emit()
		var marks_on: bool = Profile.read_color_marks(path) and ColorMarks.enabled() and marks.text == "Знаки цвета на лучах: да"
		if marks != null:
			marks.pressed.emit()
		_ok("«Знаки цвета на лучах»: нет → да → нет, в профиль и сразу в игру",
				same_cell and not marks0 and marks_text0 == "Знаки цвета на лучах: нет" and marks_on
				and not Profile.read_color_marks(path) and not ColorMarks.enabled(),
				"«%s» → %s" % [marks_text0, str(marks_on)])
		var settings_h: float = (menu.screens["settings"] as Control).get_combined_minimum_size().y
		_ok("настройки помещаются по высоте экрана 720: «Назад» не уезжает за край", settings_h <= 700.0,
				"%.0f px" % settings_h)
		# Кнопка к записям прогона (#1473): подпись звала файл «в папку игры», а он в данных
		# пользователя. На ПК — открыть папку (путь в подсказке), на телефоне — свежая запись
		# в буфер обмена. PlaytestLog здесь по имени не зовём: инструмент собирается раньше
		# автозагрузок, а запись ссылается на Game и World (README_TESTS, «Секции под стражей»).
		var files_b: Button = menu.playtest_files_button
		var files_cell: bool = files_b != null and menu.playtest_button != null \
				and files_b.get_parent() == menu.playtest_button.get_parent()
		var old_note: bool = false
		for l in menu.screens["settings"].find_children("*", "Label", true, false):
			old_note = old_note or (l as Label).text.contains("в папке игры")
		_ok("под «Записью прогона» — «Открыть папку записей», путь к папке — в подсказке; «в папке игры» нигде нет",
				files_cell and files_b.text == "Открыть папку записей"
				and files_b.tooltip_text == ProjectSettings.globalize_path("user://playtest/") and not old_note,
				"«%s», %s" % [files_b.text if files_b != null else "", files_b.tooltip_text if files_b != null else ""])
		var rec_dir: String = "user://playtest_menu_test~%d/" % OS.get_process_id()
		DirAccess.make_dir_recursive_absolute(rec_dir)
		menu.playtest_dir = rec_dir
		menu.playtest_copy = true
		menu._refresh_playtest_files_button()
		var copy_text: String = files_b.text
		files_b.pressed.emit()
		var none_text: String = files_b.text
		for rec in [["2026-12-18_10-00-00.md", "# Прогон старый"], ["2026-12-18_11-00-00.md", "# Прогон свежий"]]:
			var rf: FileAccess = FileAccess.open(rec_dir + String(rec[0]), FileAccess.WRITE)
			rf.store_string(String(rec[1]))
			rf.close()
		files_b.pressed.emit()
		_ok("телефон: «Скопировать последнюю запись»; записей нет — так и сказано; есть — свежая в буфере обмена",
				copy_text == "Скопировать последнюю запись" and none_text == "Записей пока нет"
				and files_b.text == "Скопировано — вставьте в письмо или чат"
				and (DisplayServer.get_name() == "headless" or DisplayServer.clipboard_get() == "# Прогон свежий"),
				"«%s» / «%s» / «%s»" % [copy_text, none_text, files_b.text])
		for f_name in DirAccess.get_files_at(rec_dir):
			DirAccess.remove_absolute(rec_dir + f_name)
		DirAccess.remove_absolute(rec_dir)
		menu.playtest_dir = "user://playtest/"
		menu.playtest_copy = false
		menu._refresh_playtest_files_button()
		menu.show_screen("ip")
		menu.go_back()
		_ok("«Назад» Android с «По IP» — экран «Вместе по сети»", menu.current_screen == "together")
		_worlds_screen(menu, net)
		menu.show_screen("main")
		menu.net_buttons[0].pressed.emit()
		_ok("«Создать игру» — форма: имя «Мурград <ник>», сид пусто, мест 4, порт из профиля",
				menu.current_screen == "host" and menu.host_name_edit.text == "Мурград Аня"
				and menu.host_seed_edit.text == "" and menu.host_slots == 4
				and menu.slot_buttons[2].button_pressed and menu.host_port_edit.text == str(menu.profile.port)
				and not menu.screens["main"].visible)
		menu.slot_buttons[0].pressed.emit()
		_ok("мест: кнопка «2»", menu.host_slots == 2 and menu.slot_buttons[0].button_pressed
				and not menu.slot_buttons[2].button_pressed)
		menu.host_port_edit.text = "80"
		menu.create_game()
		_ok("неверный порт — ошибка под формой, сессии нет", menu.host_error_label.text.contains("Порт")
				and not net.is_online() and menu.current_screen == "host", menu.host_error_label.text)
		menu.show_screen("main")
		menu.profile.recent_ips = PackedStringArray(["10.0.0.1", "10.0.0.2:25000", "a", "b", "c", "d", "e"])
		menu.net_buttons[2].pressed.emit()
		_ok("«По IP»: последние 5 адресов кнопками, поле — последний адрес",
				menu.current_screen == "ip" and menu.recent_buttons.size() == 5
				and menu.recent_buttons[1].text == "10.0.0.2:25000" and menu.ip_edit.text == "10.0.0.1")
		menu.ip_edit.text = "300.1.1.1"
		menu.connect_by_ip()
		_ok("«По IP»: неверный адрес — ошибка, подключения нет", menu.ip_error_label.text.contains("IPv4")
				and not net.is_online() and menu.current_screen == "ip", menu.ip_error_label.text)
		menu.show_screen("main")
		menu.profile.recent_ips = PackedStringArray()
		var out: Array = []
		for k in menu.screens:
			menu.show_screen(k)
			for c in menu.find_children("*", "Control", true, false):
				var cc: Control = c
				if cc.is_visible_in_tree() and cc.size.x > menu.size.x + 1.0:
					out.append("%s: %s" % [k, cc.get_class()])
		menu.show_screen("main")
		_ok("сетевые экраны не шире окна %d px" % int(menu.size.x), out.is_empty(), str(out.slice(0, 3)))

	# --- «Загрузить» (#132): список сохранений, серые кнопки, выбор для одиночной и хоста.
	# Файлы — синтетические (заголовок и словарь Save.encode), слоты — тестовые этого
	# процесса (TestEnv): сохранения игрока не видны и не трогаются.
	func _check_saves() -> void:
		print("== Меню: «Загрузить» (#132) ==")
		var save_s: GDScript = load("res://scripts/core/save.gd")
		var mm = load(MENU_SCRIPT)
		var pid: String = "%s%d" % [TestEnv.MARK, OS.get_process_id()]
		_ok("тестовый прогон: слот и профиль — файлы процесса", TestEnv.active()
				and save_s.path_for("1") == "user://save_1%s.sav" % pid
				and Profile.default_path() == "user://profile%s.cfg" % pid and Profile.PATH == "user://profile.cfg",
				"%s, %s" % [save_s.path_for("1"), Profile.default_path()])
		for s in SAVE_SLOTS:
			save_s.remove(s)
		var had: PackedStringArray = save_s.slots()
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(menu)
		if had.is_empty():
			_ok("сохранений нет — «Из сохранения…» серая, а «Загрузить» открыта: там принимают файл мира от друга",
					not menu.load_button.disabled and menu.host_load_button.disabled
					and menu.load_button.tooltip_text.begins_with("Сохранений нет"))
			menu.show_load("single")
			_ok("пустой список: «Загрузить» и «Отправить другу» серые, «Принять файл» — нет",
					menu.load_go_button.disabled and menu.load_export_button.disabled
					and not menu.load_import_button.disabled and menu.load_hint_label.text.contains("Принять файл"),
					menu.load_hint_label.text)
			menu.show_screen("main")
		else:
			print("  ПРОПУСК «нет сохранений»: у процесса уже есть слоты %s" % str(had))
		# Одиночное (сид 4242, день 3), сетевое (двое, сид 777, день 5), мусор.
		_write_save(save_s, SAVE_SLOTS[0], {"version": save_s.VERSION, "seed": 4242, "game": {"day_number": 3},
				"world": {}, "player": {}})
		_write_save(save_s, SAVE_SLOTS[1], {"version": save_s.VERSION, "seed": 777, "game": {"day_number": 5},
				"session": {"name": "Экспедиция Аня", "max": 4},
				"players": {101: {"nick": "Аня"}, 102: {"nick": "Борис"}}, "player": {}})
		var f: FileAccess = FileAccess.open(save_s.path_for(SAVE_SLOTS[2]), FileAccess.WRITE)
		f.store_string("не сохранение")
		f.close()
		var mine: PackedStringArray = save_s.slots()
		var mine_ok: bool = true
		for s in SAVE_SLOTS:
			mine_ok = mine_ok and mine.has(s)
		TestEnv._active = 0          # как у игрока: тестовых файлов не видно
		var player_view: PackedStringArray = save_s.slots()
		TestEnv._active = 1
		var leaked: bool = false
		for s in player_view:
			leaked = leaked or String(s).contains(TestEnv.MARK) or SAVE_SLOTS.has(s)
		_ok("слоты: тестовые видны только своему процессу, у игрока их нет", mine_ok and not leaked,
				"свои %s, у игрока %d" % [str(mine), player_view.size()])
		var t0: int = Time.get_ticks_usec()
		menu._refresh_load_buttons()
		var t1: int = Time.get_ticks_usec()
		save_s.list_saves()
		print("  ЗАМЕР: серая ли «Загрузить» (Save.slots, без чтения) — %.2f мс; список из %d файлов — %.2f мс"
				% [float(t1 - t0) / 1000.0, mine.size(), float(Time.get_ticks_usec() - t1) / 1000.0])
		_ok("есть сохранения — «Загрузить» активна", not menu.load_button.disabled)
		menu.load_button.pressed.emit()
		var rows: Array = []
		for k in menu.save_buttons.size():
			if SAVE_SLOTS.has(String(menu.saves[k]["slot"])):
				rows.append(k)
		var by_slot: Dictionary = {}
		for k in rows:
			by_slot[String(menu.saves[k]["slot"])] = k
		_ok("экран «Загрузить»: строка на каждое сохранение", menu.current_screen == "load"
				and rows.size() == 3 and menu.save_buttons.size() == menu.saves.size()
				and menu.load_title.text == "Загрузить" and menu.load_go_button.text == "Загрузить")
		var t_single: String = menu.save_buttons[by_slot.get(SAVE_SLOTS[0], 0)].text
		var t_net: String = menu.save_buttons[by_slot.get(SAVE_SLOTS[1], 0)].text
		var b_bad: Button = menu.save_buttons[by_slot.get(SAVE_SLOTS[2], 0)]
		_ok("строка одиночного: дата, номер мира, смена, игроки — слова «сид» игрок не видит", t_single.begins_with("Одиночная · ")
				and t_single.contains("мир № 4242 · день 3 · игрок 1") and t_single.contains("\n") and not t_single.contains("сид"),
				t_single.replace("\n", " | "))
		_ok("строка сетевого: имя игры, номер мира, смена, ники", t_net.begins_with("Сетевая «Экспедиция Аня» · ")
				and t_net.contains("мир № 777 · день 5 · игроков 2: Аня, Борис"), t_net.replace("\n", " | "))
		_ok("битый файл — тусклая строка с причиной, загрузить её нельзя", b_bad.text.contains("не читается")
				and not menu.row_loadable(by_slot.get(SAVE_SLOTS[2], 0))
				and b_bad.get_theme_color("font_color") == mm.DIM_ROW_COLOR, b_bad.text.replace("\n", " | "))
		var ts: String = mm.format_time(int(menu.saves[by_slot.get(SAVE_SLOTS[0], 0)]["time"]))
		_ok("дата файла — дд.мм.гггг чч:мм, сегодня", ts.length() == 16 and ts.substr(6, 4)
				== str(Time.get_datetime_dict_from_system()["year"]) and mm.format_time(0) == "дата неизвестна", ts)
		_ok("выбрана первая читаемая строка, «Загрузить» активна", menu.selected_save >= 0
				and bool(menu.saves[menu.selected_save]["ok"]) and not menu.load_go_button.disabled
				and menu.save_buttons[menu.selected_save].button_pressed)
		var k_net: int = by_slot.get(SAVE_SLOTS[1], 0)
		menu.save_buttons[k_net].pressed.emit()
		_ok("тап по строке — выбор", menu.selected_save == k_net and menu.save_buttons[k_net].button_pressed)
		# Строку, которая не читается, выбрать можно — иначе её не удалить (#749).
		b_bad.pressed.emit()
		_ok("битую строку можно выбрать: «Удалить» открыта, «Загрузить» и «Отправить другу» серые",
				menu.selected_save == by_slot.get(SAVE_SLOTS[2], 0) and b_bad.button_pressed
				and not menu.save_buttons[k_net].button_pressed and not menu.load_delete_button.disabled
				and menu.load_go_button.disabled and menu.load_export_button.disabled)
		menu.save_buttons[k_net].pressed.emit()
		var ses: Dictionary = mm.load_session(menu.saves[by_slot.get(SAVE_SLOTS[0], 0)])
		_ok("одиночная из сохранения: сид файла, без хардкора, слот в Net.session[load]",
				ses == {"mode": "single", "seed": 4242, "hardcore": false, "load": SAVE_SLOTS[0]}, str(ses))
		for b in menu.screens["load"].find_children("*", "Button", true, false):
			if (b as Button).text == "Назад":
				(b as Button).pressed.emit()
		_ok("«Назад» — экран «Свободная игра» (там «Загрузить»)", menu.current_screen == "free")
		# «Создать игру» из сохранения.
		menu.net_buttons[0].pressed.emit()
		_ok("«Создать игру»: мир новый, «Из сохранения…» активна", menu.current_screen == "host"
				and menu.host_load_label.text == "новый" and not menu.host_load_button.disabled
				and menu.host_load_slot == "")
		menu.host_load_button.pressed.emit()
		_ok("«Из сохранения…» — тот же список, кнопка «Выбрать»", menu.current_screen == "load"
				and menu.load_for == "host" and menu.load_go_button.text == "Выбрать"
				and menu.load_title.text == "Сохранение для сетевой игры")
		k_net = -1
		for k in menu.saves.size():
			if String(menu.saves[k]["slot"]) == SAVE_SLOTS[1]:
				k_net = k
		menu.save_buttons[k_net].pressed.emit()
		menu.load_go_button.pressed.emit()
		var form: Dictionary = mm.host_form(menu.host_name_edit.text, menu.host_seed_edit.text, menu.host_slots,
				menu.host_port_edit.text)
		_ok("«Выбрать» — форма хоста: слот, сид из файла (поле закрыто), «Новый мир»",
				menu.current_screen == "host" and menu.host_load_slot == SAVE_SLOTS[1]
				and menu.host_seed_edit.text == "777" and not menu.host_seed_edit.editable
				and menu.host_load_button.text == "Новый мир" and menu.host_load_label.text.contains("Экспедиция Аня")
				and bool(form["ok"]) and int(form["seed"]) == 777, menu.host_load_label.text)
		menu.host_load_button.pressed.emit()
		_ok("«Новый мир» — без сохранения, сид снова свободный", menu.host_load_slot == ""
				and menu.host_seed_edit.text == "" and menu.host_seed_edit.editable
				and menu.host_load_button.text == "Из сохранения…")
		menu.show_screen("main")
		_check_exchange(menu, save_s, mm)
		_check_history(menu, save_s, mm)
		for s in SAVE_SLOTS:
			save_s.remove(s)
		_ok("тест убрал за собой свои слоты", not save_s.exists(SAVE_SLOTS[0]) and not save_s.exists(SAVE_SLOTS[1])
				and not save_s.exists(SAVE_SLOTS[2]))
		menu._refresh_load_buttons()
		if had.is_empty():
			_ok("файлы убраны — «Из сохранения…» снова серая", menu.host_load_button.disabled)
		# Хвосты упавших прогонов убирает TestEnv.sweep() — по возрасту файла, а не по «жив ли
		# процесс»: про чужой процесс движок всегда отвечает «не запущен», и раньше уборка стирала
		# файлы живого соседнего прогона. Свежий чужой файл и свой остаются.
		var dead: String = "user://save_menu_dead%s999999999.sav" % TestEnv.MARK
		_write_save(save_s, SAVE_SLOTS[0], {"version": save_s.VERSION, "seed": 1})
		var fd: FileAccess = FileAccess.open(dead, FileAccess.WRITE)
		fd.store_string("x")
		fd.close()
		var swept: int = TestEnv.sweep()
		var now_s: int = int(Time.get_unix_time_from_system())
		_ok("TestEnv.sweep: свежий файл чужого прогона и свой — на месте; через %d ч чужой уберут" % (TestEnv.STALE_SEC / 3600),
				FileAccess.file_exists(dead) and save_s.exists(SAVE_SLOTS[0])
				and TestEnv.is_stale(dead.get_file(), now_s - TestEnv.STALE_SEC - 60, now_s, OS.get_process_id()),
				"убрано %d" % swept)
		save_s.remove(SAVE_SLOTS[0])
		DirAccess.remove_absolute(dead)
		menu.queue_free()
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))

	# --- «Ателье» (ADR-010): свой рисунок на грудке котика — холст по клеткам, нитки и катушки
	# за рыбки. Профиль — временный файл теста.
	func _check_atelier() -> void:
		print("== Меню: «Ателье» (ADR-010) ==")
		var atelier: GDScript = load("res://scripts/core/atelier.gd")
		var path: String = TestEnv.file(TMP_PROFILE)
		DirAccess.remove_absolute(path)
		# Меню кладёт профиль с рисунком в Net.local_profile: после секции возвращаем прежний.
		var net_profile0: Dictionary = get_tree().root.get_node("Net").local_profile.duplicate()
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", path)
		menu.set("compact", 0)
		add_child(menu)
		_ok("главный экран: кнопка «Свой рисунок» — в одном ряду со «Случайно», над строками вида",
				menu.atelier_button.is_visible_in_tree() and menu.atelier_button.text == "Свой рисунок"
				and menu.atelier_button.get_parent() == menu.random_button.get_parent()
				and menu.atelier_button.get_parent() is HBoxContainer)
		# Примерили платное — под видом встала «Купить…». Страница и с ней помещается в 720 рядов:
		# своей строки у ателье нет, иначе нижняя кнопка уезжала за край окна.
		var kept_look: int = int(menu.profile.look)
		var offered: bool = false
		for k in 6:
			menu.step_part(Profile.Look.ACCESSORY, 1)
			if menu.buy_button.visible:
				offered = true
				break
		var tall: float = (menu.main_page as Control).get_combined_minimum_size().y
		_ok("главный экран с «Купить…» помещается в 720 рядов", offered and tall <= 720.0, "%.0f px" % tall)
		menu.profile.look = kept_look
		menu.trial_look = -1
		menu._refresh_look()
		menu.atelier_button.pressed.emit()
		var ed = menu.atelier_editor
		var page: Control = menu.screens["atelier"]
		var wide: Array = []
		for c in page.find_children("*", "Control", true, false):
			if (c as Control).is_visible_in_tree() and (c as Control).size.x > menu.size.x + 1.0:
				wide.append((c as Control).get_class())
		_ok("экран «Ателье»: холст 8 × 7, палитра из ластика и пятнадцати цветов; помещается в 720 и по ширине",
				menu.current_screen == "atelier" and int(atelier.W) == 8 and int(atelier.H) == 7
				and (atelier.PALETTE as Array).size() == 16 and (atelier.PALETTE_NAMES as Array).size() == 16
				and ed.cell_rect(55).end.x <= ed.custom_minimum_size.x and ed.swatch_rect(15).end.y <= ed.custom_minimum_size.y
				and page.get_combined_minimum_size().y <= 700.0 and wide.is_empty(),
				"%.0f px, редактор %s" % [page.get_combined_minimum_size().y, str(ed.custom_minimum_size)])
		_ok("нитки света: у нового котика их нет — строка говорит, где их взять; искорок на палитре нет",
				menu.atelier_light_label.is_visible_in_tree() and int(ed.light) == 0 and not ed.glows(4)
				and menu.atelier_light_label.text == "Нитки света: пока нет. Вырасти цветок света — лепестки зажгут рисунок.",
				menu.atelier_light_label.text)
		_ok("первая катушка — в подарок: восемь свободных ниток; на вторую рыбок нет — кнопка серая с ценой, и сказано, откуда рыбки",
				menu.atelier_threads_label.text == "Нитки: свободно 8 из 8" and menu.atelier_buy_button.disabled
				and menu.atelier_buy_button.text == "Катушка — 10 рыбок (есть 0)" and menu.atelier_clear_button.disabled
				and menu.atelier_note_label.text.contains("за задания"),
				"%s · %s · %s" % [menu.atelier_threads_label.text, menu.atelier_buy_button.text, menu.atelier_note_label.text])
		# «Поделиться» пустым холстом: окно не открывается, ателье говорит, что сначала вышить.
		menu._share_patch_copy()
		_ok("«Поделиться» пустой нашивкой — без окна, сказано: сначала вышей",
				menu.get_children().filter(_friend_open).is_empty()
				and menu.atelier_note_label.text == "Сначала вышей рисунок — потом им можно поделиться.",
				menu.atelier_note_label.text)
		ed.last_note = ""
		menu.refresh_atelier()
		# Вышить клетку: выбранный цвет, нитка ушла, котик в превью носит рисунок.
		ed.press(ed.swatch_rect(4).get_center())
		ed.press(ed.cell_rect(0).get_center())
		ed.release()
		_ok("тап по образцу — цвет выбран; тап по клетке — вышита, нитка ушла, рисунок на котике и в профиле",
				int(ed.color) == 4 and int(ed.cells[0]) == 4 and menu.atelier_threads_label.text == "Нитки: свободно 7 из 8"
				and not (menu.atelier_preview.chest as Array).is_empty() and not (menu.preview.chest as Array).is_empty()
				and int(atelier.read(path)[0]) == 4, menu.atelier_threads_label.text)
		# Мазок: ведём палец по ряду — семь клеток; восьмая нитка последняя, девятой клетке не хватает.
		ed.press(ed.cell_rect(1).get_center())
		for i in range(2, 8):
			ed.drag(ed.cell_rect(i).get_center())
		ed.release()
		var row_done: bool = atelier.used(ed.cells) == 8
		ed.press(ed.cell_rect(8).get_center())
		ed.release()
		_ok("мазок по ряду вышивает его весь; девятой клетке нитки нет — сказано, что нужна катушка",
				row_done and int(ed.cells[8]) == 0 and menu.atelier_threads_label.text == "Нитки: свободно 0 из 8"
				and menu.atelier_note_label.text.contains("катушка"), menu.atelier_note_label.text)
		# Перекрасить — даром; ластик возвращает нитку.
		ed.press(ed.swatch_rect(11).get_center())
		ed.press(ed.cell_rect(3).get_center())
		ed.release()
		var recolored: bool = int(ed.cells[3]) == 11 and atelier.used(ed.cells) == 8 and ed.last_note == ""
		ed.press(ed.swatch_rect(0).get_center())
		ed.press(ed.cell_rect(7).get_center())
		ed.release()
		_ok("перекрасить вышитую клетку — даром; ластик распарывает, нитка возвращается",
				recolored and int(ed.cells[7]) == 0 and menu.atelier_threads_label.text == "Нитки: свободно 1 из 8",
				menu.atelier_threads_label.text)
		ed.press(ed.cell_rect(6).get_center(), MOUSE_BUTTON_RIGHT)
		ed.release()
		_ok("правая кнопка мыши распарывает клетку с любым цветом в лапе", int(ed.cells[6]) == 0
				and atelier.free_threads(ed.cells, path) == 2)
		# Катушка за рыбки: 10, следующая — 15.
		Profile.add_fish(30, path)
		menu.refresh_atelier()
		var offer: String = menu.atelier_buy_button.text
		menu.atelier_buy_button.pressed.emit()
		_ok("катушка: 10 рыбок за восемь ниток, следующая — 15; рыбки списаны",
				offer == "Катушка: +8 ниток за 10 рыбок" and Profile.read_fish(path) == 20 and atelier.threads(path) == 16
				and menu.atelier_buy_button.text == "Катушка: +8 ниток за 15 рыбок"
				and menu.atelier_threads_label.text == "Нитки: свободно 10 из 16" and menu.atelier_note_label.text.contains("Катушка твоя"),
				"%s → %s; %s" % [offer, menu.atelier_buy_button.text, menu.atelier_threads_label.text])
		# Быстрый мазок: между двумя событиями палец проскочил шесть клеток — линия без дыр.
		# Нитки для неё — из только что купленной катушки: редактор о них уже знает.
		ed.press(ed.swatch_rect(9).get_center())
		ed.press(ed.cell_rect(16).get_center())
		ed.drag(ed.cell_rect(23).get_center())
		ed.release()
		var swept: bool = true
		for i in range(16, 24):
			swept = swept and int(ed.cells[i]) == 9
		_ok("быстрый мазок от края до края ряда — без дыр, и нитки новой катушки в деле", swept
				and menu.atelier_threads_label.text == "Нитки: свободно 2 из 16" and ed.last_note == "",
				"%s; ряд %s" % [menu.atelier_threads_label.text, str(Array(ed.cells.slice(16, 24)))])
		# Наискосок: от клетки (0, 3) к клетке (3, 6) — четыре клетки по диагонали, перекраска поверх.
		ed.press(ed.cell_rect(16).get_center())
		ed.drag(ed.cell_rect(16).get_center() + Vector2(1.0, 1.0))   # та же клетка — ничего не меняет
		ed.release()
		var diag: Array = Array(ed.line_cells(3 * 8, 6 * 8 + 3))
		_ok("линия мазка: наискосок — по клетке на шаг, начало не повторяется, конец на месте",
				diag == [4 * 8 + 1, 5 * 8 + 2, 6 * 8 + 3] and Array(ed.line_cells(5, 5)).is_empty()
				and Array(ed.line_cells(7, 0)) == [6, 5, 4, 3, 2, 1, 0], str(diag))
		var named: String = ed._color_label.text
		ed.press(ed.swatch_rect(0).get_center())
		_ok("под палитрой — как зовут выбранный цвет и чем распарывают", named == "Цвет: бирюзовый"
				and ed._color_label.text == "Ластик" and ed._hint_label.text.contains("Правая кнопка")
				and ed.notes_rect().end.y <= ed.custom_minimum_size.y + 0.5
				and ed.notes_rect().position.y >= ed.swatch_rect(15).end.y, "%s → %s" % [named, ed._color_label.text])
		menu.atelier_buy_button.pressed.emit()
		menu.atelier_buy_button.pressed.emit()
		_ok("на третью катушку (20) рыбок не хватило: кошелёк цел, кнопка серая", Profile.read_fish(path) == 5
				and atelier.threads(path) == 24 and menu.atelier_buy_button.disabled
				and menu.atelier_buy_button.text == "Катушка — 20 рыбок (есть 5)", menu.atelier_buy_button.text)
		# «Распороть всё» — со второго нажатия; нитки возвращаются, рыбки — нет.
		menu.atelier_clear_button.pressed.emit()
		var asked: bool = menu.atelier_clear_button.text == "Точно распороть?" and atelier.used(ed.cells) == 14
		menu.atelier_clear_button.pressed.emit()
		_ok("«Распороть всё» спрашивает и распарывает со второго нажатия: нитки свободны, рыбки не вернулись",
				asked and atelier.used(ed.cells) == 0 and menu.atelier_threads_label.text == "Нитки: свободно 24 из 24"
				and Profile.read_fish(path) == 5 and atelier.used(atelier.read(path)) == 0
				and (menu.preview.chest as Array).is_empty(), menu.atelier_threads_label.text)
		# Схема для вышивки: канва из точек, вышиваешь — точки пропадают.
		var gb: Button = menu.atelier_guide_button
		var wide_before: float = page.get_combined_minimum_size().x
		# Ширина страницы не зависит от подписи кнопки катушки: дешёвая, дорогая, серая.
		var widths: Array = []
		for words in ["Катушка: +8 ниток за 35 рыбок", "Катушка — 10 рыбок (есть 0)", "Катушка — 35 рыбок (есть 34)"]:
			menu.atelier_buy_button.text = words
			widths.append(page.get_combined_minimum_size().x)
		menu.refresh_atelier()
		_ok("страница ателье одной ширины при любой подписи катушки", widths.min() == widths.max()
				and is_equal_approx(float(widths[0]), wide_before), str(widths))
		var tool: Rect2 = Rect2(gb.position, gb.size)
		_ok("«Вышить по схеме» — под палитрой, у нижнего края холста: подписи не закрывает, страница не выросла",
				gb.text == "Вышить по схеме" and gb.get_parent() == ed and (ed.guide as PackedByteArray).is_empty()
				and tool.end.y <= ed.custom_minimum_size.y + 0.5 and tool.position.x >= ed.swatch_rect(0).position.x - 0.5
				and tool.end.x <= ed.custom_minimum_size.x + 0.5
				and tool.position.y >= ed._hint_label.position.y + ed._hint_label.size.y
				and page.get_combined_minimum_size().y <= 700.0,
				"кнопка %s, страница %.0f px" % [str(tool), page.get_combined_minimum_size().y])
		gb.pressed.emit()
		var heart: PackedByteArray = atelier.guide_cells(0)
		_ok("нажали — «Схема: сердечко»: на холсте канва, сказано, сколько осталось; ниток и рыбок не взяла",
				gb.text == "Схема: сердечко" and ed.guide == heart and atelier.used(heart) == 32
				and menu.atelier_note_label.text == "Вышивай по точкам: осталось 32."
				and atelier.used(ed.cells) == 0 and Profile.read_fish(path) == 5
				and is_equal_approx(page.get_combined_minimum_size().x, wide_before), menu.atelier_note_label.text)
		ed.press(ed.swatch_rect(4).get_center())
		ed.press(ed.cell_rect(1).get_center())
		ed.release()
		ed.press(ed.swatch_rect(6).get_center())
		ed.press(ed.cell_rect(2).get_center())
		ed.release()
		_ok("вышил клетку цветом точки — осталось на одну меньше; другим цветом — точка осталась",
				menu.atelier_note_label.text == "Вышивай по точкам: осталось 31." and int(ed.cells[2]) == 6
				and atelier.guide_left(ed.cells, ed.guide) == 31, menu.atelier_note_label.text)
		# Вся схема по ниткам: двадцать четыре нитки есть, на тридцать две клетки не хватит.
		for i in int(atelier.CELLS):
			if int(heart[i]) != 0:
				ed.paint_cell(i, int(heart[i]))
		var short: int = atelier.guide_left(ed.cells, ed.guide)
		_ok("на схему не хватило ниток: вышито на все двадцать четыре, про катушку сказано",
				atelier.used(ed.cells) == 24 and short == 8 and menu.atelier_note_label.text.contains("катушка"),
				"осталось %d; %s" % [short, menu.atelier_note_label.text])
		Profile.add_fish(20, path)
		menu.refresh_atelier()
		menu.atelier_buy_button.pressed.emit()
		for i in int(atelier.CELLS):
			if int(heart[i]) != 0:
				ed.paint_cell(i, int(heart[i]))
		ed.commit()
		_ok("докупил катушку и довышил: «Схема «сердечко» вышита!»", atelier.guide_left(ed.cells, ed.guide) == 0
				and menu.atelier_note_label.text == "Схема «сердечко» вышита!" and atelier.read(path) == heart,
				menu.atelier_note_label.text)
		var seen: Array = []
		for k in int(atelier.guide_count()):
			gb.pressed.emit()
			seen.append(gb.text)
		_ok("схемы листаются по кругу и возвращаются к «Вышить по схеме»: %d схем" % int(atelier.guide_count()),
				seen.size() == int(atelier.guide_count()) and seen[-1] == "Вышить по схеме" and seen[0] == "Схема: звезда"
				and (ed.guide as PackedByteArray).is_empty() and atelier.read(path) == heart, str(seen))
		# Показ в Мурграде (ADR-010, А5, § 7г): открытый наряд мира — в том же списке, после своих схем.
		atelier.unlock_world_guide("snow", path)
		menu.show_atelier()
		var snow: Array = []
		for k in int(atelier.guide_count()) + 1:
			gb.pressed.emit()
			snow.append(gb.text)
		var snow_canvas: PackedByteArray = (ed.guide as PackedByteArray).duplicate()
		gb.pressed.emit()
		var snow_guide: PackedByteArray = atelier.cells_of_guide(atelier.WORLD_GUIDES["snow"])
		_ok("наряд мира «снежинка», открытый показом, — в списке схем после своих, точки канвы — его", snow.size() == 10
				and snow[-1] == "Схема: снежинка" and snow[-2] == "Схема: улыбка" and gb.text == "Вышить по схеме"
				and snow_canvas == snow_guide and atelier.used(snow_guide) > 0 and (ed.guide as PackedByteArray).is_empty(),
				str(snow))
		# «Спасибо» жителей за показы — счёт модельера: в строке слов ателье, когда сказать больше
		# нечего; на катушку рыбок не хватает — важнее сказать, откуда рыбки.
		var shows: GDScript = load("res://scripts/core/fashion_show.gd")
		shows.add_thanks(7, path)
		menu.show_atelier()
		var poor_note: String = menu.atelier_note_label.text
		Profile.add_fish(100, path)
		menu.show_atelier()
		var thanks_note: String = menu.atelier_note_label.text
		Profile.spend_fish(100, path)
		_ok("«спасибо» за показы из профиля — в строке слов ателье, когда сказать больше нечего; без рыбок на катушку — откуда рыбки",
				thanks_note == "«Спасибо» за показы в Мурграде: 7" and poor_note == "Рыбки дают за задания котиков, птиц и ночи."
				and Profile.read_fish(path) == 5, "%s · %s" % [poor_note, thanks_note])
		var shows_cfg: ConfigFile = ConfigFile.new()
		Profile.fetch(shows_cfg, path)
		shows_cfg.erase_section_key("atelier", "thanks")
		Profile.store(shows_cfg, path)
		menu.show_atelier()
		menu.atelier_clear_button.pressed.emit()
		menu.atelier_clear_button.pressed.emit()
		# Нитки света (ADR-018 § 4.9): их вшивают в мире за лепестки, ателье показывает, какие цвета
		# светятся. Экран читает их из профиля, когда открывается.
		atelier.write_light(int(atelier.light_bit(1)) | int(atelier.light_bit(7)), path)
		menu.show_atelier()
		ed.press(ed.swatch_rect(4).get_center())
		var red_label: String = ed._color_label.text
		ed.press(ed.cell_rect(0).get_center())
		ed.release()
		var lit_run: bool = false
		for run in menu.atelier_preview.chest:
			lit_run = lit_run or (int(run[3]) == 4 and int(run[4]) == int(atelier.Glow.LIT))
		ed.press(ed.swatch_rect(11).get_center())
		var spark: Rect2 = ed.spark_rect(ed.swatch_rect(4))
		_ok("нитки света из профиля: строка называет их; красный, оранжевый, белый и серый — с искоркой, синий и чёрный — без; у цвета подпись «светится»",
				menu.atelier_light_label.text == "Нитки света: 2 из 8 — красная, белая."
				and ed.glows(4) and ed.glows(5) and ed.glows(1) and ed.glows(3) and not ed.glows(11) and not ed.glows(2) and not ed.glows(0)
				and red_label == "Цвет: красный · светится" and ed._color_label.text == "Цвет: синий"
				and ed.swatch_rect(4).encloses(spark), "%s; «%s»" % [menu.atelier_light_label.text, red_label])
		_ok("вышил красную клетку — на котике в превью она светится; страница ателье не выросла", lit_run
				and page.get_combined_minimum_size().y <= 700.0 and is_equal_approx(page.get_combined_minimum_size().x, wide_before),
				"%.0f px" % page.get_combined_minimum_size().y)
		ed.press(ed.cell_rect(0).get_center(), MOUSE_BUTTON_RIGHT)
		ed.release()
		# «Готово»: рисунок в профиле, меню — на главном экране.
		ed.press(ed.swatch_rect(6).get_center())
		ed.press(ed.cell_rect(27).get_center())
		ed.release()
		for b in page.find_children("*", "Button", true, false):
			if (b as Button).text == "Готово":
				(b as Button).pressed.emit()
		_ok("«Готово» — главный экран; рисунок записан, прочие поля профиля целы", menu.current_screen == "main"
				and int(atelier.read(path)[27]) == 6 and Profile.read_fish(path) == 5 and atelier.spools(path) == 3
				and Profile.load_or_create(path).nick == menu.profile.nick)
		# Сеть (этап А2): рисунок едет в приветствии вместе с ником и видом.
		var net: Node = get_tree().root.get_node("Net")
		var sent: String = String(net.local_profile.get("chest", "?"))
		_ok("рисунок — в профиле для сети: та же запись, что в файле", sent == atelier.encode(atelier.read(path))
				and sent.length() == int(atelier.CELLS) and int(net.local_profile.get("look", -1)) == int(menu.profile.look), sent)
		var lobby_runs: Array = menu._lobby_stitch({"peer": net.my_id(), "chest": "4".repeat(int(atelier.CELLS)), "light": 1})
		_ok("нитки света — тоже в профиле для сети; котик в лобби светится по ниткам из списка игроков",
				int(net.local_profile.get("light", -1)) == int(atelier.read_light(path)) and int(atelier.read_light(path)) == 65
				and not lobby_runs.is_empty() and int(lobby_runs[0][4]) == int(atelier.Glow.LIT)
				and int(menu._lobby_stitch({"peer": net.my_id(), "chest": "4".repeat(int(atelier.CELLS))})[0][4]) == int(atelier.Glow.NONE),
				"в профиле для сети %s" % str(net.local_profile.get("light", "нет")))
		# «Рисунки других котиков» — на экране «Вместе по сети»: настройка устройства.
		menu.show_screen("together")
		var pb: Button = menu.patterns_button
		var tall_net: float = (menu.screens["together"] as Control).get_combined_minimum_size().y
		_ok("«Вместе по сети»: кнопка «Рисунки других котиков: видны», страница помещается в 720",
				pb != null and pb.is_visible_in_tree() and pb.text == "Рисунки других котиков: видны"
				and atelier.read_show(path) and tall_net <= 700.0, "%s, %.0f px" % [pb.text if pb != null else "нет", tall_net])
		pb.pressed.emit()
		var mine: Array = menu._lobby_stitch({"peer": net.my_id(), "chest": sent})
		var theirs: Array = menu._lobby_stitch({"peer": net.my_id() + 7, "chest": sent})
		_ok("нажали — «скрыты»: в профиле записано, чужой котик в лобби без рисунка, свой — в рисунке",
				pb.text == "Рисунки других котиков: скрыты" and not atelier.read_show(path) and not menu.show_patterns
				and theirs.is_empty() and not mine.is_empty() and Profile.read_fish(path) == 5, pb.text)
		_ok("игра, созданная с этого устройства, рисунки тогда не раздаёт; флаг --patterns=on важнее",
				not atelier.host_allows(PackedStringArray(), atelier.read_show(path))
				and atelier.host_allows(PackedStringArray(["--patterns=on"]), atelier.read_show(path)))
		pb.pressed.emit()
		_ok("ещё раз — снова «видны»: чужой котик в лобби в своём рисунке", pb.text == "Рисунки других котиков: видны"
				and atelier.read_show(path) and menu._lobby_stitch({"peer": net.my_id() + 7, "chest": sent}) == mine
				and menu._lobby_stitch({"peer": net.my_id() + 7, "chest": "мусор"}).is_empty())
		# «Скрыть рисунок» у одного игрока (ADR-010, § 7е; #1388): кнопка в его строке лобби.
		var anya: Dictionary = {"peer": net.my_id() + 7, "nick": "Аня", "tag": "0123456789ab", "chest": sent}
		var boris: Dictionary = {"peer": net.my_id() + 8, "nick": "Борис", "tag": "fedcba987654", "chest": sent}
		var hide_b: Button = menu._lobby_hide_button(anya)
		var own_b: Button = menu._lobby_hide_button({"peer": net.my_id(), "chest": sent})
		var bare_b: Button = menu._lobby_hide_button({"peer": net.my_id() + 9, "nick": "Гость", "tag": "", "chest": ""})
		_ok("лобби: у чужого котика с рисунком — «Скрыть рисунок»; у своего и у котика без рисунка кнопки нет",
				hide_b != null and hide_b.text == atelier.T_HIDE_ART and own_b == null and bare_b == null,
				hide_b.text if hide_b != null else "нет")
		var peers_before: Dictionary = net.peers
		net.peers = {int(anya["peer"]): anya, int(boris["peer"]): boris}
		hide_b.pressed.emit()
		var hidden_b: Button = menu._lobby_hide_button(anya)
		_ok("нажали — котик Ани в лобби без рисунка, у Бориса рисунок, кнопка «Показать рисунок», в профиле метка Ани",
				menu._lobby_stitch(anya).is_empty() and menu._lobby_stitch(boris) == mine and hidden_b.text == atelier.T_SHOW_ART
				and String(atelier.read_hidden(path).get("0123456789ab", "")) == "Аня", str(atelier.read_hidden(path)))
		hidden_b.pressed.emit()
		_ok("ещё раз — котик Ани снова в рисунке, в профиле пусто", menu._lobby_stitch(anya) == mine
				and atelier.read_hidden(path).is_empty())
		net.peers = peers_before
		for b in [hide_b, hidden_b]:
			(b as Button).free()
		menu.show_screen("main")
		menu.queue_free()
		# Телефон: кнопка «Свой рисунок» — на экране «Твой герой», «Готово» возвращает туда.
		var phone = load(MENU_SCENE).instantiate()
		phone.set("profile_path", path)
		phone.set("compact", 1)
		add_child(phone)
		phone.show_screen("hero")
		var on_hero: bool = phone.atelier_button.is_visible_in_tree() \
				and phone.atelier_button.get_parent() == phone.random_button.get_parent()
		phone.atelier_button.pressed.emit()
		var opened: bool = phone.current_screen == "atelier" and int(phone.atelier_editor.cells[27]) == 6
		phone.atelier_done()
		_ok("телефон: ателье — с экрана «Твой герой», рисунок на месте, «Готово» возвращает к герою",
				on_hero and opened and phone.current_screen == "hero" and float(phone.menu_scale) >= 0.6,
				"масштаб %.2f" % float(phone.menu_scale))
		phone.queue_free()
		_check_outfits(atelier, path)
		_check_shine(atelier, path)
		_check_crew(atelier, path)
		_check_hat(atelier, path)
		get_tree().root.get_node("Net").local_profile = net_profile0
		DirAccess.remove_absolute(path)

	## Наряды про запас (ADR-010, А3б; #1335): кнопки «1 · +» на сцене с котиком; «+» — цена, второе
	## нажатие покупает и надевает пустой наряд; «1» — снова первый, его рисунок цел; нитки общие.
	## Профиль path — после секции «Ателье»: на котике одна клетка (27), катушек три, рыбок пять.
	func _check_outfits(atelier: GDScript, path: String) -> void:
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", path)
		menu.set("compact", 0)
		add_child(menu)
		menu.atelier_button.pressed.emit()
		var ed = menu.atelier_editor
		var page: Control = menu.screens["atelier"]
		var ob: Array = menu.atelier_outfit_buttons
		var wide0: float = page.get_combined_minimum_size().x
		_ok("наряды: справа от котика «1» в цвете акцента и «+», подпись «Наряд»; страница не выросла",
				ob.size() == 3 and (ob[0] as Button).is_visible_in_tree() and (ob[0] as Button).text == "1"
				and (ob[1] as Button).is_visible_in_tree() and (ob[1] as Button).text == "+" and not (ob[2] as Button).visible
				and (ob[1] as Button).tooltip_text == "Ещё наряд — 100 рыбок" and menu.atelier_outfit_label.text == "Наряд"
				and page.get_combined_minimum_size().y <= 700.0, "%.0f px" % page.get_combined_minimum_size().y)
		(ob[1] as Button).pressed.emit()
		_ok("«+» без рыбок: сказано, сколько стоит и сколько есть; наряд не куплен",
				int(atelier.outfits(path)) == 1 and menu.atelier_note_label.text.begins_with("Ещё наряд — 100 рыбок, а у тебя 5.")
				and not bool(menu.atelier_outfit_armed), menu.atelier_note_label.text)
		Profile.add_fish(200, path)
		(ob[1] as Button).pressed.emit()
		var asked: String = menu.atelier_note_label.text
		(ob[1] as Button).pressed.emit()
		_ok("«+» с рыбками: первое нажатие — цена, второе — наряд твой и надет, пустой; нитки общие",
				asked == "Ещё наряд — 100 рыбок. Нажми «+» ещё раз — и он твой." and int(atelier.outfits(path)) == 2
				and int(atelier.outfit(path)) == 1 and Profile.read_fish(path) == 105 and int(atelier.used(ed.cells)) == 0
				and (ob[1] as Button).text == "2" and (ob[2] as Button).text == "+" and (ob[2] as Button).visible
				and (ob[2] as Button).tooltip_text == "Ещё наряд — 200 рыбок" and menu.atelier_outfit_label.text == "Наряд 2 из 2"
				and menu.atelier_threads_label.text == "Нитки: свободно 31 из 32" and menu.atelier_note_label.text.begins_with("Новый наряд твой!"),
				"%s · %s · %s" % [asked, menu.atelier_threads_label.text, menu.atelier_note_label.text])
		ed.press(ed.swatch_rect(4).get_center())
		ed.press(ed.cell_rect(0).get_center())
		ed.release()
		(ob[0] as Button).pressed.emit()
		var first: PackedByteArray = atelier.read(path)
		var all: Array = atelier.wardrobe(path)
		_ok("«1» — снова первый наряд: на холсте и на котике его клетка, второй наряд держит свою нитку",
				int(atelier.outfit(path)) == 0 and int(ed.cells[27]) == 6 and int(first[27]) == 6 and int(first[0]) == 0
				and int((all[1] as PackedByteArray)[0]) == 4 and menu.atelier_outfit_label.text == "Наряд 1 из 2"
				and menu.atelier_threads_label.text == "Нитки: свободно 30 из 32"
				and is_equal_approx(page.get_combined_minimum_size().x, wide0) and not (menu.preview.chest as Array).is_empty(),
				"%s · %s" % [menu.atelier_outfit_label.text, menu.atelier_threads_label.text])
		menu.queue_free()

	## Блестящие нитки (ADR-010, А3б, § 7б; #1340): кнопка с блёсткой слева от котика — про цвет,
	## выбранный на палитре: первое нажатие — нитка, её цвета и цена, второе — покупка. Профиль path —
	## после нарядов: рыбок 105, носится первый наряд (жёлтая клетка 27), нитки света — красная и белая.
	func _check_shine(atelier: GDScript, path: String) -> void:
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", path)
		menu.set("compact", 0)
		add_child(menu)
		menu.atelier_button.pressed.emit()
		var ed = menu.atelier_editor
		var page: Control = menu.screens["atelier"]
		var sb: Button = menu.atelier_shine_button
		var label: Label = menu.atelier_shine_label
		var tall0: float = page.get_combined_minimum_size().y
		_ok("блёстки: кнопка в левом верхнем углу сцены с котиком, подпись «Блёстки» не заходит на котика",
				sb.is_visible_in_tree() and sb.position == Vector2.ZERO and sb.get_parent() == (menu.atelier_outfit_buttons[0] as Button).get_parent()
				and label.text == "Блёстки" and label.position.x + label.size.x <= menu.atelier_preview.position.x - 40.0
				and int(atelier.read_shine(path)) == 0 and Profile.read_fish(path) == 105 and tall0 <= 700.0,
				"«%s», правый край подписи %.0f, котик %.0f; %.0f px" % [label.text, label.position.x + label.size.x,
				menu.atelier_preview.position.x, tall0])
		ed.press(ed.swatch_rect(0).get_center())
		sb.pressed.emit()
		_ok("ластик и блёстка: сказано, что нитка у каждого цвета своя; ничего не куплено",
				menu.atelier_note_label.text.begins_with("Блестящие нитки — за рыбки, у каждого цвета есть своя.")
				and int(menu.atelier_shine_armed) == 0 and Profile.read_fish(path) == 105, menu.atelier_note_label.text)
		ed.press(ed.swatch_rect(4).get_center())
		var tip: String = sb.tooltip_text
		var cleared: bool = menu.atelier_note_label.text == ""
		sb.pressed.emit()
		var offer: String = menu.atelier_note_label.text
		_ok("красный: подсказка и первое нажатие называют рубиновую нитку, её цвета и цену; кнопка ждёт второго нажатия",
				cleared and tip == "Рубиновая нитка — 50 рыбок: красный, розовый и персиковый заблестят"
				and offer == "Рубиновая нитка — 50 рыбок: красный, розовый и персиковый заблестят. Нажми ещё раз — и она твоя."
				and int(menu.atelier_shine_armed) == 3 and sb.has_theme_stylebox_override("normal") and Profile.read_fish(path) == 105,
				"%s · %s" % [tip, offer])
		ed.press(ed.swatch_rect(6).get_center())
		_ok("выбрали жёлтый — вопрос про рубиновую снят, слова убраны", int(menu.atelier_shine_armed) == 0
				and menu.atelier_note_label.text == "" and not sb.has_theme_stylebox_override("normal"), menu.atelier_note_label.text)
		ed.press(ed.swatch_rect(4).get_center())
		sb.pressed.emit()
		sb.pressed.emit()
		var granted: String = menu.atelier_note_label.text
		_ok("второе нажатие: рубиновая твоя — 50 рыбок списаны, нитка в профиле, на палитре блик, подпись «Блёстки: 1 из 5»",
				granted == "Рубиновая нитка твоя! Красный, розовый и персиковый блестят. Вышей этими цветами — и рисунок заблестит."
				and Profile.read_fish(path) == 55 and int(atelier.read_shine(path)) == 4 and bool(ed.shines(4)) and bool(ed.shines(13))
				and not bool(ed.shines(6)) and label.text == "Блёстки: 1 из 5"
				and menu.atelier_editor._color_label.text == "Цвет: красный · светится · блестит"
				and ed.swatch_rect(4).encloses(ed.sheen_rect(ed.swatch_rect(4))), granted)
		sb.pressed.emit()
		_ok("ещё раз — «уже твоя», рыбки целы", menu.atelier_note_label.text == "Рубиновая нитка уже твоя: красный, розовый и персиковый блестят."
				and Profile.read_fish(path) == 55, menu.atelier_note_label.text)
		ed.press(ed.cell_rect(0).get_center())
		ed.release()
		var shiny_run: bool = false
		for run in menu.atelier_preview.chest:
			shiny_run = shiny_run or (int(run[3]) == 4 and int(run[5]) == 3 and int(run[4]) == int(atelier.Glow.LIT))
		_ok("вышил красным — котик в превью блестит (и светится: красная нитка света)", shiny_run
				and int(atelier.read(path)[0]) == 4, str(menu.atelier_preview.chest))
		ed.press(ed.swatch_rect(6).get_center())
		sb.pressed.emit()
		_ok("жёлтый: золотая — вторая, 75 рыбок, а у котика 55 — сказано, откуда рыбки; не куплена",
				menu.atelier_note_label.text == "Золотая нитка — 75 рыбок, а у тебя 55. Рыбки дают за задания котиков, птиц и ночи."
				and int(menu.atelier_shine_armed) == 0 and int(atelier.read_shine(path)) == 4,
				menu.atelier_note_label.text)
		_ok("слова блестящих ниток — до трёх строк: страница не выросла", is_equal_approx(page.get_combined_minimum_size().y, tall0),
				"%.0f px (было %.0f)" % [page.get_combined_minimum_size().y, tall0])
		menu.atelier_done()
		var net: Node = get_tree().root.get_node("Net")
		var lobby: Array = menu._lobby_stitch({"peer": net.my_id(), "chest": "4".repeat(int(atelier.CELLS)), "shine": 4})
		_ok("блестящие нитки — в профиле для сети и в лобби", int(net.local_profile.get("shine", -1)) == 4
				and not lobby.is_empty() and int(lobby[0][5]) == 3
				and int(menu._lobby_stitch({"peer": net.my_id(), "chest": "4".repeat(int(atelier.CELLS))})[0][5]) == 0,
				str(net.local_profile.get("shine", -1)))
		menu.queue_free()

	## Шапка (ADR-010, А4, § 7д): кнопка «Шапка» на сцене с котиком, под подписью блёстки, — холст шапки
	## 8 × 4 на экране; вышитое — в профиле и на котике в превью; схемы шапок; ещё раз — снова грудка;
	## катушки продаются и на шапку; «Готово» — шапка в профиле для сети и в лобби. Страница не растёт.
	## Профиль path — после наряда хозяйства: два наряда, носится первый.
	func _check_hat(atelier: GDScript, path: String) -> void:
		var cfg: ConfigFile = ConfigFile.new()
		Profile.fetch(cfg, path)
		cfg.set_value("atelier", "spools", 20)   # ниток хватает на всё: проверка — не про катушки
		Profile.store(cfg, path)
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", path)
		menu.set("compact", 0)
		add_child(menu)
		menu.atelier_button.pressed.emit()
		var page: Control = menu.screens["atelier"]
		var tall0: float = page.get_combined_minimum_size().y
		var wide0: float = page.get_combined_minimum_size().x
		var hb: Button = menu.atelier_hat_button
		var ed = menu.atelier_editor
		var sl: Label = menu.atelier_shine_label
		var chest0: PackedByteArray = ed.cells.duplicate()
		_ok("шапка: кнопка «Шапка» на сцене с котиком, под подписью блёстки; на экране — холст грудки",
				hb.is_visible_in_tree() and hb.text == "Шапка" and hb.get_parent() == menu.atelier_shine_button.get_parent()
				and hb.position.y >= sl.position.y + sl.size.y - 0.5
				and hb.get_rect().end.y <= (hb.get_parent() as Control).custom_minimum_size.y + 0.5
				and not ed.hat_mode and ed.cells.size() == int(atelier.CELLS) and not hb.has_theme_stylebox_override("normal"),
				str(hb.get_rect()))
		hb.pressed.emit()
		var grid: Rect2 = ed.grid_rect()
		_ok("нажали — холст шапки 8 × 4, кнопка в цвете акцента, подпись экрана и «Распороть» — про шапку; страница не выросла",
				ed.hat_mode and ed.cells.size() == int(atelier.HAT_CELLS) and is_equal_approx(grid.size.x, 8.0 * ed.CELL)
				and is_equal_approx(grid.size.y, 4.0 * ed.CELL) and hb.has_theme_stylebox_override("normal")
				and menu.atelier_intro_label.text.begins_with("Вышей шапку") and menu.atelier_clear_button.text == "Распороть шапку"
				and ed._hat_label.visible and is_equal_approx(page.get_combined_minimum_size().y, tall0)
				and is_equal_approx(page.get_combined_minimum_size().x, wide0),
				"%s, «%s», %.0f × %.0f" % [str(grid), menu.atelier_intro_label.text, page.get_combined_minimum_size().x,
				page.get_combined_minimum_size().y])
		ed.press(ed.swatch_rect(6).get_center())
		ed.press(ed.cell_rect(9).get_center())
		ed.release()
		var free_hat: int = int(atelier.hat_threads_here(path)) - int(atelier.used(atelier.read_hat(path)))
		_ok("вышил клетку шапки: она в профиле, рисунок грудки цел, котик в превью — в шапке, нитки считаются общие",
				int(atelier.read_hat(path)[9]) == 6 and atelier.read(path) == chest0 and not (menu.atelier_preview.hat as Array).is_empty()
				and menu.atelier_threads_label.text == "Нитки: свободно %d из %d" % [free_hat, int(atelier.threads(path))],
				menu.atelier_threads_label.text)
		var gb: Button = menu.atelier_guide_button
		var seen: Array = []
		for k in int(atelier.hat_guide_count()) + 1:
			gb.pressed.emit()
			seen.append(gb.text)
		_ok("схемы шапок: корона, бантик, колпак, цветочек — и снова «Вышить по схеме»",
				seen == ["Схема: корона", "Схема: бантик", "Схема: колпак", "Схема: цветочек", "Вышить по схеме"]
				and (ed.guide as PackedByteArray).is_empty(), str(seen))
		hb.pressed.emit()
		_ok("ещё раз — снова грудка: её рисунок, кнопка как все, «Распороть всё»; шапка в профиле цела",
				not ed.hat_mode and ed.cells == chest0 and not hb.has_theme_stylebox_override("normal")
				and menu.atelier_clear_button.text == "Распороть всё" and int(atelier.read_hat(path)[9]) == 6
				and menu.atelier_intro_label.text.begins_with("Вышей свой рисунок") and not ed._hat_label.visible
				and not (menu.atelier_preview.hat as Array).is_empty())
		# Катушки — и на шапку: ниток на все наряды мало, пока не хватает на её 32 клетки.
		var opened: int = int(atelier.outfits(path))
		var cap: int = (int(atelier.threads_cap(opened)) - int(atelier.GIFT)) / int(atelier.SPOOL)
		Profile.fetch(cfg, path)
		cfg.set_value("atelier", "spools", cap - 4)
		Profile.store(cfg, path)
		menu.refresh_atelier()
		var sold: bool = menu.atelier_buy_button.visible
		Profile.fetch(cfg, path)
		cfg.set_value("atelier", "spools", cap)
		Profile.store(cfg, path)
		menu.refresh_atelier()
		_ok("катушки продаются и на шапку: ниток на все наряды — кнопка катушки есть; на наряды и шапку — нет",
				sold and not menu.atelier_buy_button.visible, "катушек до %d" % cap)
		menu.atelier_done()
		var net: Node = get_tree().root.get_node("Net")
		var lobby_hat: Array = menu._lobby_hat({"peer": net.my_id(), "hat": "6".repeat(int(atelier.HAT_CELLS))})
		_ok("«Готово» — шапка в профиле для сети, на котике главного экрана и в лобби",
				String(net.local_profile.get("hat", "")) == atelier.encode_hat(atelier.read_hat(path))
				and not (menu.preview.hat as Array).is_empty() and not lobby_hat.is_empty(),
				String(net.local_profile.get("hat", "")))
		menu.queue_free()
		# Телефон: та же кнопка на сцене, страница влезает.
		var phone = load(MENU_SCENE).instantiate()
		phone.set("profile_path", path)
		phone.set("compact", 1)
		add_child(phone)
		phone.show_screen("hero")
		phone.atelier_button.pressed.emit()
		phone.atelier_hat_button.pressed.emit()
		_ok("телефон: «Шапка» на сцене ателье — холст шапки, страница влезает", phone.atelier_editor.hat_mode
				and phone.atelier_hat_button.is_visible_in_tree() and float(phone.menu_scale) >= 0.6,
				"масштаб %.2f" % float(phone.menu_scale))
		phone.atelier_done()
		phone.queue_free()

	## Наряд хозяйства (ADR-010, А4, § 7в; #1350): кнопка «Хозяйству» под нарядами — по кругу
	## «нет → 1 → 2 → нет»; выбор — в профиле и в профиле для сети. Профиль path — после блёсток:
	## два наряда, носится первый, во втором — красная клетка 0.
	func _check_crew(atelier: GDScript, path: String) -> void:
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", path)
		menu.set("compact", 0)
		add_child(menu)
		menu.atelier_button.pressed.emit()
		var cb: Button = menu.atelier_crew_button
		var page: Control = menu.screens["atelier"]
		var tall0: float = page.get_combined_minimum_size().y
		var ob: Button = menu.atelier_outfit_buttons[0]
		var under: Label = menu.atelier_outfit_label
		_ok("наряд хозяйства: под нарядами кнопка «Хозяйству: нет» — в ряду нарядов, под их подписью",
				cb.is_visible_in_tree() and cb.text == "Хозяйству: нет" and int(atelier.crew(path)) == 0
				and is_equal_approx(cb.position.x, ob.position.x) and cb.position.y >= under.position.y + under.size.y
				and cb.get_rect().end.x <= cb.get_parent().get_rect().size.x + 0.5 and cb.get_parent() == ob.get_parent(),
				"«%s», %s" % [cb.text, str(cb.get_rect())])
		# Подпись кнопки — целиком на каждом языке, шрифт не меньше UI.FONT.small: кнопка узкая
		# (ширина ряда нарядов), а подпись обрезается, а не растит её.
		var ui_script: GDScript = load("res://scripts/autoload/ui.gd")
		var fs: int = cb.get_theme_font_size("font_size")
		var font: Font = cb.get_theme_font("font")
		var sb: StyleBox = cb.get_theme_stylebox("normal")
		var inner: float = cb.size.x - sb.get_margin(SIDE_LEFT) - sb.get_margin(SIDE_RIGHT)
		var cut: Array = []
		for lang in Tr.languages():
			Tr.set_language(lang, false)
			for pick in [0, 2]:
				menu.atelier_crew = pick
				menu.refresh_atelier()
				var w: float = font.get_string_size(cb.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				if w > inner + 0.5:
					cut.append("%s «%s» %.0f" % [lang, cb.text, w])
		Tr.set_language(Tr.SOURCE, false)
		menu.atelier_crew = 0
		menu.refresh_atelier()
		_ok("подпись «Хозяйству» — целиком на каждом языке, шрифт не меньше UI.FONT.small",
				cut.is_empty() and fs >= int(ui_script.FONT["small"]) and cb.text == "Хозяйству: нет",
				"шрифт %d, внутри %.0f px; %s" % [fs, inner, str(cut)])
		cb.pressed.emit()
		var one: String = cb.text
		var one_note: String = menu.atelier_note_label.text
		var lit: bool = cb.has_theme_stylebox_override("normal")
		cb.pressed.emit()
		var two: String = cb.text
		var two_note: String = menu.atelier_note_label.text
		var two_cells: PackedByteArray = atelier.crew_cells(path)
		cb.pressed.emit()
		_ok("по кругу «нет → 1 → 2 → нет»: выбор в профиле, кнопка в цвете акцента, слова — фартуки и флаг",
				one == "Хозяйству: 1" and lit and one_note == "Наряд хозяйства — 1: вышивка на фартуках работников и флаг над копилкой."
				and two == "Хозяйству: 2" and two_note == "Наряд хозяйства — 2: вышивка на фартуках работников и флаг над копилкой."
				and int(two_cells[0]) == 4 and cb.text == "Хозяйству: нет" and int(atelier.crew(path)) == 0
				and menu.atelier_note_label.text == "Хозяйство без наряда: фартуки работников простые, над копилкой флага нет."
				and not cb.has_theme_stylebox_override("normal"),
				"%s · %s · %s" % [one, two, menu.atelier_note_label.text])
		# Второй наряд пустой: выбрать можно, но сказано, что его сперва вышить.
		var cfg: ConfigFile = ConfigFile.new()
		Profile.fetch(cfg, path)
		var kept: Variant = cfg.get_value("atelier", "wardrobe", [])
		var bare: Array = (kept as Array).duplicate()
		bare[1] = ""
		cfg.set_value("atelier", "wardrobe", bare)
		Profile.store(cfg, path)
		cb.pressed.emit()
		cb.pressed.emit()
		_ok("наряд хозяйства пустой — сказано, что его сперва вышить", int(atelier.crew(path)) == 2
				and menu.atelier_note_label.text == "Наряд 2 пока пустой — вышей его, и он появится на фартуках работников и на флаге.",
				menu.atelier_note_label.text)
		Profile.fetch(cfg, path)
		cfg.set_value("atelier", "wardrobe", kept)
		Profile.store(cfg, path)
		menu.atelier_done()
		var net: Node = get_tree().root.get_node("Net")
		_ok("наряд хозяйства — в профиле для сети: та же запись, что у наряда 2; страница не выросла",
				String(net.local_profile.get("crew", "")) == atelier.encode(atelier.crew_cells(path))
				and int(atelier.crew_cells(path)[0]) == 4 and is_equal_approx(page.get_combined_minimum_size().y, tall0),
				"%s, %.0f px" % [String(net.local_profile.get("crew", "")).left(12), page.get_combined_minimum_size().y])
		menu.queue_free()

	# --- «Звать на телефон» (ADR-018 § 2.6): выключатель в нижнем ряду настроек рядом с «Язык» —
	# только там, где есть модуль уведомлений Android; вместо модуля — сухой режим PhoneCalls.
	func _check_phone_calls() -> void:
		print("== Меню: «Звать на телефон» (ADR-018 § 2.6) ==")
		var calls: GDScript = load("res://scripts/core/phone_calls.gd")
		var path: String = TestEnv.file("user://menu_test/calls.cfg")
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		DirAccess.remove_absolute(path)
		calls.set("path", path)
		var plain = load(MENU_SCENE).instantiate()
		plain.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(plain)
		plain.show_screen("settings")
		_ok("модуля нет (ПК) — в настройках выключателя нет", plain.calls_button == null)
		plain.queue_free()
		calls.set("dry", true)
		for compact in [0, 1]:
			var menu = load(MENU_SCENE).instantiate()
			menu.set("profile_path", TestEnv.file(TMP_PROFILE))
			menu.set("compact", compact)
			add_child(menu)
			menu.show_screen("settings")
			var b: Button = menu.calls_button
			var row: Control = b.get_parent() if b != null else null
			var row_w: float = row.get_combined_minimum_size().x if row != null else 0.0
			_ok("%s: «Звать на телефон: нет» — в нижнем ряду с «Назад» и «Язык», ряд не шире страницы" % ["ПК", "телефон"][compact],
					b != null and b.text == "Звать на телефон: нет" and row == menu.language_button.get_parent()
					and row_w <= float(menu.NET_W) + 1.0 and not bool(calls.call("is_on")),
					"«%s», ряд %.0f px" % [b.text if b != null else "", row_w])
			if compact == 0:
				b.pressed.emit()
				var on: bool = b.text == "Звать на телефон: да" and bool(calls.call("is_on")) and not bool(calls.call("should_ask"))
				b.pressed.emit()
				_ok("нажали — «да»: зов включён, больше не спрашиваем; ещё раз — «нет»", on
						and b.text == "Звать на телефон: нет" and not bool(calls.call("is_on")), b.text)
			menu.queue_free()
		calls.set("dry", false)
		calls.set("path", "")
		DirAccess.remove_absolute(path)

	# --- «Об игре» (ADR-017 § 3.6, #1337): лицензия Godot и авторы частей движка идут с игрой.
	# Кнопка — у строки версии; список — при первом открытии, полные тексты — по второй кнопке.
	func _check_about() -> void:
		print("== Меню: «Об игре» и лицензии (ADR-017 § 3.6) ==")
		var lic: GDScript = load("res://scripts/core/licenses.gd")
		var names: Array = lic.license_names()
		for compact in [0, 1]:
			var where: String = ["ПК", "телефон"][compact]
			var menu = load(MENU_SCENE).instantiate()
			menu.set("profile_path", TestEnv.file(TMP_PROFILE))
			menu.set("compact", compact)
			add_child(menu)
			var link: Button = menu.about_button
			_ok("%s: «Об игре» — у строки версии в углу" % where,
					link != null and link.text == "Об игре" and link.get_parent() == menu.version_label.get_parent())
			if link == null:
				menu.queue_free()
				continue
			var empty: bool = menu._about_box.get_child_count() == 0
			link.pressed.emit()
			var page: Control = menu.screens["about"]
			var shown: String = _texts(page)
			var page_h: float = page.get_combined_minimum_size().y
			_ok("%s: лицензия Godot целиком, авторы FreeType, ENet и Mbed TLS; список — при первом открытии; страница не выше 700 px" % where,
					empty and menu.current_screen == "about" and shown.contains("Godot Engine contributors")
					and shown.contains("Permission is hereby granted") and shown.contains("The FreeType Project")
					and shown.contains("ENet") and shown.contains("Mbed TLS") and page_h <= 700.0,
					"%.0f px, %d знаков" % [page_h, shown.length()])
			if compact == 0:
				_ok("на ПК частей сборки для Android нет", not shown.contains(String(lic.NOTIFY_NAME)))
				var n0: int = menu._about_box.get_child_count()
				var t0: int = Time.get_ticks_msec()
				menu.about_full_button.pressed.emit()
				var full: String = _texts(page)
				_ok("«Полные тексты лицензий»: все %d текстов, кнопка гаснет" % names.size(),
						menu.about_full_button.disabled and menu._about_box.get_child_count() == n0 + 2 * names.size()
						and full.contains("Apache License") and full.contains("The FreeType Project LICENSE"),
						"%d мс" % (Time.get_ticks_msec() - t0))
				menu.show_screen("main")
				link.pressed.emit()
				_ok("второе открытие список не удваивает, «Назад» — на главный экран",
						menu._about_box.get_child_count() == n0 + 2 * names.size()
						and _back_to_main(menu, page))
			menu.queue_free()
		var android: String = lic.android_parts()
		_ok("сборка для Android: модуль уведомлений со своей MIT и AndroidX под Apache 2.0, текст Apache — в списке",
				android.contains("Copyright (c) 2025 Godot Mobile Plugins") and android.contains("Permission is hereby granted")
				and android.contains("AndroidX") and android.contains("Apache-2.0") and names.has("Apache-2.0"))

	## Все надписи под узлом одной строкой (как они заданы, без перевода).
	func _texts(node: Node) -> String:
		var out: PackedStringArray = PackedStringArray()
		for l in node.find_children("*", "Label", true, false):
			out.append(String((l as Label).text))
		return "\n".join(out)

	## «Назад» с экрана page ведёт на главный.
	func _back_to_main(menu, page: Node) -> bool:
		_press(page, "Назад")
		return menu.current_screen == "main"

	# --- «Мастерская» (ADR-011): экран с тремя слотами режима «креатив». Слоты — названные
	# сохранения «Мастерская 1–3»; файлы тестовые (TestEnv), мастерские игрока не видны.
	func _check_workshop() -> void:
		print("== Меню: «Мастерская» (ADR-011) ==")
		var save_s: GDScript = load("res://scripts/core/save.gd")
		var creative: GDScript = load("res://scripts/core/creative.gd")
		var mm = load(MENU_SCRIPT)
		var slots: int = int(creative.SLOTS)
		for k in range(1, slots + 1):
			save_s.remove(creative.slot(k))
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
		var menu = load(MENU_SCENE).instantiate()
		menu.set("profile_path", TestEnv.file(TMP_PROFILE))
		add_child(menu)
		menu.show_screen("free")
		_ok("«Свободная игра»: кнопка «Мастерская» в одном ряду с «Загрузить» и «Новый мир»",
				menu.workshop_button.text == "Мастерская" and menu.workshop_button.is_visible_in_tree()
				and menu.workshop_button.get_parent() == menu.load_button.get_parent()
				and menu.workshop_button.get_parent() == menu.single_button.get_parent())
		menu.workshop_button.pressed.emit()
		var fresh: bool = menu.workshop_buttons.size() == slots and menu.workshop_reset_buttons.size() == slots
		for k in slots:
			fresh = fresh and String(menu.workshop_buttons[k].text).contains("Мастерская %d — новая" % (k + 1)) \
					and not menu.workshop_reset_buttons[k].visible
		_ok("экран «Мастерская»: три слота, пустые — «новая», стирать нечего", menu.current_screen == "workshop" and fresh,
				String(menu.workshop_buttons[0].text))
		var page: Control = menu.screens["workshop"]
		var wide: Array = []
		for c in page.find_children("*", "Control", true, false):
			if (c as Control).is_visible_in_tree() and (c as Control).size.x > menu.size.x + 1.0:
				wide.append((c as Control).get_class())
		_ok("экран «Мастерская» помещается: по высоте 720 и по ширине окна", page.get_combined_minimum_size().y <= 700.0
				and wide.is_empty(), "%.0f px, шире окна: %s" % [page.get_combined_minimum_size().y, str(wide)])
		# Холст новой мастерской (этап М4): кнопка листает «обычный мир» и «ровную площадку».
		var canvas0: String = String(menu.workshop_canvas_button.text)
		menu.workshop_canvas_button.pressed.emit()
		var flat_ses: Dictionary = mm.workshop_session(2, mm.workshop_info(2), menu.workshop_canvas)
		var canvas1: String = String(menu.workshop_canvas_button.text)
		menu.workshop_canvas_button.pressed.emit()
		_ok("кнопка холста: обычный мир → ровная площадка → обычный мир; сессия несёт выбранный холст",
				canvas0 == "Холст новой мастерской: обычный мир" and canvas1 == "Холст новой мастерской: ровная площадка"
				and String(menu.workshop_canvas_button.text) == canvas0 and String(flat_ses.get("canvas", "")) == "flat"
				and menu.workshop_canvas == "world" and page.get_combined_minimum_size().y <= 700.0,
				"%s → %s; %s" % [canvas0, canvas1, str(flat_ses)])
		# Край и номер мира новой карты (#1523): край — по кругу, номер виден сразу, «Другой» его
		# меняет; сессия несёт оба, а ровная площадка — в том же краю.
		var krai0: String = String(menu.workshop_biome_button.text)
		menu.workshop_biome_button.pressed.emit()
		var krai1: String = String(menu.workshop_biome_button.text)
		var number0: String = String(menu.workshop_seed_edit.text)
		var rolled: bool = false
		for attempt in 5:
			menu.workshop_seed_button.pressed.emit()
			rolled = rolled or String(menu.workshop_seed_edit.text) != number0
		menu.workshop_seed_edit.text = "4242"
		var snow_ses: Dictionary = mm.workshop_session(2, mm.workshop_info(2), "flat", menu.workshop_biome,
				creative.seed_from(menu.workshop_seed_edit.text))
		var snow_flat: Dictionary = (load("res://scripts/world/world_pack.gd").parse(creative.canvas_text("flat", "snow"))
				as Dictionary).get("pack", {})
		var wide3: Array = []
		for c in page.find_children("*", "Control", true, false):
			if (c as Control).is_visible_in_tree() and (c as Control).size.x > menu.size.x + 1.0:
				wide3.append((c as Control).get_class())
		_ok("новая карта: край Мурград → Снег, номер мира виден сразу и «Другой» его меняет; сессия несёт край и номер, ровная площадка — снежная",
				krai0 == "Край: Мурград" and krai1 == "Край: Снег" and number0.is_valid_int()
				and int(number0) >= 1 and int(number0) <= int(creative.SEED_MAX) and rolled
				and String(snow_ses.get("biome", "")) == "snow" and int(snow_ses.get("seed", 0)) == 4242
				and String(snow_ses.get("canvas", "")) == "flat"
				and String((snow_flat.get("world", {}) as Dictionary).get("biome", "")) == "snow"
				and page.get_combined_minimum_size().y <= 700.0 and wide3.is_empty(),
				"%s → %s, номер %s; %s; шире окна: %s" % [krai0, krai1, number0, str(snow_ses), str(wide3)])
		# Краёв восемь: Мурград → Снег уже было, ещё семь нажатий — и снова Мурград. Biomes здесь не
		# называем: в отдельном запуске (--script) его файл компилировался бы до автозагрузок.
		var presses: int = 1
		while menu.workshop_biome != "meadow" and presses < 20:
			menu.workshop_biome_button.pressed.emit()
			presses += 1
		_ok("край по кругу возвращается к Мурграду через все восемь краёв", presses == 8
				and String(menu.workshop_biome_button.text) == "Край: Мурград", "%d нажатий" % presses)
		var new_ses: Dictionary = mm.workshop_session(2, mm.workshop_info(2))
		_ok("пустой слот — новая мастерская: одиночная игра, случайный мир, номер слота, без загрузки",
				String(new_ses.get("mode", "")) == "single" and int(new_ses.get("seed", 0)) == -1
				and int(new_ses.get("creative", 0)) == 2 and not new_ses.has("load"), str(new_ses))
		# Занятый слот: файл мастерской — «продолжить», рядом «Заново».
		var world: Node = get_tree().root.get_node("World")
		var grid: PackedByteArray = PackedByteArray()
		grid.resize(int(world.get("W")) * int(world.get("H")))
		_write_save(save_s, creative.slot(2), {"version": save_s.VERSION, "seed": 555, "title": creative.title(2),
				"game": {"day_number": 4, "creative": true}, "player": {}, "world": {"w": int(world.get("W")),
				"h": int(world.get("H")), "tiles": grid, "fluid": grid, "explored": grid}})
		menu.refresh_workshop()
		var kept: Dictionary = mm.workshop_session(2, mm.workshop_info(2))
		_ok("занятый слот — край и номер мира, дата в подсказке, рядом «Заново»; сессия грузит файл с его сидом",
				String(menu.workshop_buttons[1].text) == "Мастерская 2 · Мурград · мир № 555"
				and String(menu.workshop_buttons[1].tooltip_text).begins_with("Последний раз: ")
				and menu.workshop_reset_buttons[1].visible and not menu.workshop_reset_buttons[0].visible
				and String(kept.get("load", "")) == creative.slot(2) and int(kept.get("seed", 0)) == 555
				and int(kept.get("creative", 0)) == 2, "%s; %s" % [menu.workshop_buttons[1].text, str(kept)])
		# Редактор карты (этап М5): у занятого слота — «Играть»: та же карта, сразу обычная игра.
		var play_ses: Dictionary = mm.workshop_play_session(2, mm.workshop_info(2))
		var wide2: Array = []
		for c in page.find_children("*", "Control", true, false):
			if (c as Control).is_visible_in_tree() and (c as Control).size.x > menu.size.x + 1.0:
				wide2.append((c as Control).get_class())
		_ok("у занятого слота кнопка «Играть», у пустого её нет; её сессия грузит ту же карту с пометкой play",
				menu.workshop_play_buttons.size() == slots and menu.workshop_play_buttons[1].visible
				and not menu.workshop_play_buttons[0].visible and String(menu.workshop_play_buttons[1].text).contains("Играть")
				and bool(play_ses.get("play", false)) and String(play_ses.get("load", "")) == creative.slot(2)
				and int(play_ses.get("creative", 0)) == 2 and not kept.has("play") and wide2.is_empty()
				and page.get_combined_minimum_size().y <= 700.0, "%s; шире окна: %s" % [str(play_ses), str(wide2)])
		# «Загрузить» мастерскую показывает с пометкой, а хосту её не даёт.
		menu.show_load("single")
		var row: int = -1
		for k in menu.saves.size():
			if String(menu.saves[k]["slot"]) == creative.slot(2):
				row = k
		var single_ok: bool = row >= 0 and not menu.save_buttons[row].disabled \
				and String(menu.save_buttons[row].text).begins_with("«Мастерская 2» · мастерская · ")
		menu.show_load("host")
		row = -1
		for k in menu.saves.size():
			if String(menu.saves[k]["slot"]) == creative.slot(2):
				row = k
		_ok("«Загрузить»: мастерская в списке с пометкой; для сетевой игры её строка серая", single_ok and row >= 0
				and menu.save_buttons[row].disabled and menu.selected_save != row,
				String(menu.save_buttons[row].text).get_slice("\n", 0) if row >= 0 else "нет строки")
		# Мастерской делятся файлом, как любым миром: у друга она встаёт в тот же слот.
		var file: String = TestEnv.file("user://menu_test/Мастерская_2.mursave")
		DirAccess.make_dir_recursive_absolute(file.get_base_dir())
		menu.show_load("single")
		var sent: bool = menu.export_to(file, save_s.export_bundle(creative.slot(2)))
		save_s.remove(creative.slot(2))
		var taken: bool = menu.import_from(file)
		_ok("мастерской можно поделиться файлом: принятая встаёт в свой слот и остаётся мастерской", sent and taken
				and save_s.exists(creative.slot(2)) and bool(save_s.slot_info(creative.slot(2)).get("creative", false))
				and String(mm.workshop_row_text(2, mm.workshop_info(2))) == "Мастерская 2 · Мурград · мир № 555",
				menu.load_hint_label.text)
		DirAccess.remove_absolute(file)
		# «Заново»: первое нажатие спрашивает, второе стирает.
		menu.show_workshop()
		menu.workshop_reset_buttons[1].pressed.emit()
		_ok("«Заново»: первое нажатие только спрашивает", save_s.exists(creative.slot(2))
				and menu.workshop_reset_buttons[1].text == "Точно стереть?", menu.workshop_reset_buttons[1].text)
		menu.workshop_reset_buttons[1].pressed.emit()
		_ok("«Заново»: второе нажатие стирает слот — он снова «новая»", not save_s.exists(creative.slot(2))
				and String(menu.workshop_buttons[1].text).contains("Мастерская 2 — новая")
				and not menu.workshop_reset_buttons[1].visible, String(menu.workshop_buttons[1].text))
		menu.go_back()
		_ok("«Назад» из мастерской — экран «Свободная игра»", menu.current_screen == "free")
		menu.queue_free()
		DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))

	## История мира, удаление и звёздочка на экране «Загрузить» (#749): кнопки под списком,
	## «Автосохранения» — записи выбранного мира, возврат к записи, «Удалить» вторым нажатием
	## (запись, мир, битый файл), звёздочка ставит мир первым.
	func _check_history(menu, save_s: GDScript, mm) -> void:
		print("== Меню: история мира, удаление и звёздочка (#749) ==")
		var hist: GDScript = load("res://scripts/core/save_history.gd")
		var world: Node = get_tree().root.get_node("World")
		var grid: PackedByteArray = PackedByteArray()
		grid.resize(int(world.get("W")) * int(world.get("H")))
		var slot: String = SAVE_SLOTS[0]
		var body: Dictionary = {"version": save_s.VERSION, "seed": 4242, "title": "Мой замок",
				"game": {"day_number": 3}, "player": {}, "world": {"w": int(world.get("W")), "h": int(world.get("H")),
				"tiles": grid, "fluid": grid, "explored": grid}}
		_write_save(save_s, slot, body)
		hist.clear(slot)
		for s in SAVE_SLOTS:
			save_s.set_fav(s, false)
		menu.show_load("single")
		menu.select_slot(slot)
		var page: Control = menu.screens["load"]
		var need: Vector2 = page.get_combined_minimum_size()
		_ok("под списком: «Удалить» и звёздочка — в ряду обмена, «Автосохранения» — между «Назад» и «Загрузить»",
				menu.load_delete_button.get_parent() == menu.load_export_button.get_parent()
				and menu.load_fav_button.get_parent() == menu.load_export_button.get_parent()
				and menu.load_copies_button.get_parent() == menu.load_go_button.get_parent()
				and menu.load_copies_button.get_index() == menu.load_go_button.get_index() - 1
				and menu.load_delete_button.text == "Удалить" and not menu.load_delete_button.disabled)
		_ok("экран «Загрузить» с новыми кнопками не шире страницы и влезает по высоте в 720",
				need.x <= float(mm.NET_W) + 0.5 and need.y <= 700.0, "%.0f × %.0f px" % [need.x, need.y])
		_ok("у мира без истории «Автосохранения» серая", menu.load_copies_button.disabled
				and menu.load_copies_button.text == "Автосохранения")
		# Два рассвета (смены 3 и 4), в слоте — день 5.
		hist.keep(slot, hist.DAWN, 3)
		body["game"] = {"day_number": 4}
		_write_save(save_s, slot, body)
		hist.keep(slot, hist.DAWN, 4)
		body["game"] = {"day_number": 5}
		_write_save(save_s, slot, body)
		var now_bytes: PackedByteArray = FileAccess.get_file_as_bytes(save_s.path_for(slot))
		menu.refresh_saves()
		menu.select_slot(slot)
		_ok("у мира с историей — «Автосохранения (2)»", not menu.load_copies_button.disabled
				and menu.load_copies_button.text == "Автосохранения (2)", menu.load_copies_button.text)
		menu.load_copies_button.pressed.emit()
		var first: String = menu.save_buttons[0].text if not menu.save_buttons.is_empty() else ""
		_ok("«Автосохранения»: тот же экран, записи этого мира — новые сверху", menu.current_screen == "load"
				and menu.load_for == "copies" and menu.load_title.text == "Автосохранения «Мой замок»" and menu.saves.size() == 2
				and first.begins_with("Рассвет дня 4 · ") and first.ends_with("\nавтосохранение")
				and menu.selected_save == 0 and menu.load_go_button.text == "Загрузить", first.replace("\n", " | "))
		_ok("у записей нет «Принять файл», звёздочки и «Автосохранения»; загрузить, отправить и удалить — можно",
				not menu.load_import_button.visible and not menu.load_fav_button.visible
				and not menu.load_copies_button.visible and not menu.load_delete_button.disabled
				and not menu.load_export_button.disabled and not menu.load_go_button.disabled
				and menu.load_hint_label.text.contains("До возврата"), menu.load_hint_label.text)
		_ok("файл записи для друга зовётся со сменой", save_s.bundle_file_name(slot, 4) == "Мой_замок_день_4.mursave"
				and save_s.bundle_file_name(slot) == "Мой_замок.mursave", save_s.bundle_file_name(slot, 4))
		# Возврат к рассвету смены 3: в слоте — тот мир, прежнее — строкой «До возврата».
		menu.select_save(1)
		var back_ok: bool = menu.restore_selected()
		menu.refresh_saves()
		var undo_row: int = -1
		for k in menu.saves.size():
			if String(menu.saves[k]["key"]) == "u5":
				undo_row = k
		_ok("возврат к записи: в слоте мир того рассвета, прежнее — строкой «До возврата»", back_ok
				and int(save_s.slot_info(slot)["day"]) == 3 and undo_row >= 0 and menu.saves.size() == 3
				and hist.read(slot, "u5")["main"] == now_bytes
				and String(menu.save_buttons[maxi(undo_row, 0)].text).begins_with("До возврата, день 5 · "),
				str(hist.keys(slot)))
		# «Удалить» запись: первое нажатие спрашивает, другая строка вопрос снимает, второе — удаляет.
		menu.select_save(undo_row)
		menu.load_delete_button.pressed.emit()
		_ok("«Удалить»: первое нажатие только спрашивает", hist.count(slot) == 3
				and menu.load_delete_button.text == "Точно удалить?" and menu.delete_armed == undo_row
				and menu.load_hint_label.text.contains("насовсем"), menu.load_hint_label.text)
		_ok("с вопросом на кнопке страница по-прежнему не шире", page.get_combined_minimum_size().x <= float(mm.NET_W) + 0.5,
				"%.0f px" % page.get_combined_minimum_size().x)
		menu.select_save((undo_row + 1) % 3)
		_ok("выбрали другую строку — вопрос снят", menu.load_delete_button.text == "Удалить" and menu.delete_armed == -1
				and hist.count(slot) == 3)
		menu.select_save(undo_row)
		menu.load_delete_button.pressed.emit()
		menu.load_delete_button.pressed.emit()
		_ok("второе нажатие удаляет запись — и только её", hist.count(slot) == 2 and not Array(hist.keys(slot)).has("u5")
				and menu.saves.size() == 2 and menu.load_for == "copies" and save_s.exists(slot), str(hist.keys(slot)))
		# Запись истории — тот же файл мира: принимается, как от друга.
		var taken: String = save_s.title_slot("Мой замок")
		save_s.remove(taken)
		menu.go_back()
		_ok("«Назад» из записей — к мирам, тот же мир выбран", menu.current_screen == "load" and menu.load_for == "single"
				and menu.load_title.text == "Загрузить" and menu.load_import_button.visible
				and menu.selected_save >= 0 and String(menu.saves[menu.selected_save]["slot"]) == slot)
		_ok("запись истории принимается как обычный файл мира",
				menu.import_bytes(FileAccess.get_file_as_bytes(hist.path_for(slot, "d4"))) and save_s.exists(taken)
				and int(save_s.slot_info(taken)["day"]) == 4, menu.load_hint_label.text)
		save_s.remove(taken)
		menu.refresh_saves()
		# Звёздочка: сетевое сохранение записано раньше, но встаёт первым.
		menu.select_slot(SAVE_SLOTS[1])
		menu.load_fav_button.pressed.emit()
		_ok("звёздочка: мир — первый в списке и остаётся выбранным, отметка в файле", save_s.is_fav(SAVE_SLOTS[1])
				and String(menu.saves[0]["slot"]) == SAVE_SLOTS[1] and bool(menu.saves[0]["fav"])
				and menu.selected_save == 0 and menu.selected_fav() and FileAccess.file_exists(save_s.marks_path()),
				String(menu.saves[0]["slot"]))
		menu.load_fav_button.pressed.emit()
		_ok("второе нажатие звёздочку снимает", not save_s.is_fav(SAVE_SLOTS[1]) and not menu.selected_fav()
				and String(menu.saves[menu.selected_save]["slot"]) == SAVE_SLOTS[1])
		# «Удалить» мир: файл, история и звёздочка; битый файл удаляется так же.
		save_s.set_fav(slot, true)
		menu.refresh_saves()
		var worlds: int = menu.saves.size()
		menu.select_slot(slot)
		menu.load_delete_button.pressed.emit()
		var asked: bool = save_s.exists(slot) and menu.load_hint_label.text.contains("«Мой замок»")
		var armed_w: float = page.get_combined_minimum_size().x
		menu.load_delete_button.pressed.emit()
		_ok("«Удалить» мир: вопрос с названием, вторым нажатием — ни файла, ни истории, ни звёздочки", asked
				and not save_s.exists(slot) and hist.count(slot) == 0 and not save_s.is_fav(slot)
				and menu.saves.size() == worlds - 1 and menu.load_delete_button.text == "Удалить", menu.load_hint_label.text)
		_ok("четыре кнопки в ряд и «Точно удалить?» на одной из них — страница не шире", armed_w <= float(mm.NET_W) + 0.5,
				"%.0f px" % armed_w)
		var k_bad: int = -1
		for k in menu.saves.size():
			if String(menu.saves[k]["slot"]) == SAVE_SLOTS[2]:
				k_bad = k
		menu.select_save(k_bad)
		menu.load_delete_button.pressed.emit()
		menu.load_delete_button.pressed.emit()
		_ok("файл, который не читается, тоже удаляется", k_bad >= 0 and not save_s.exists(SAVE_SLOTS[2])
				and menu.saves.size() == worlds - 2)
		menu.show_screen("main")

	## Обмен мирами: «Отправить другу» пишет выбранное сохранение файлом, «Принять файл»
	## кладёт такой файл новым сохранением и выбирает его в списке.
	func _check_exchange(menu, save_s: GDScript, mm) -> void:
		var world: Node = get_tree().root.get_node("World")
		var grid: PackedByteArray = PackedByteArray()
		grid.resize(int(world.get("W")) * int(world.get("H")))
		_write_save(save_s, SAVE_SLOTS[0], {"version": save_s.VERSION, "seed": 4242, "title": "Мой замок",
				"game": {"day_number": 3}, "player": {}, "world": {"w": int(world.get("W")), "h": int(world.get("H")),
				"tiles": grid, "fluid": grid, "explored": grid}})
		var taken: String = save_s.title_slot("Мой замок")
		save_s.remove(taken)
		menu.show_load("single")
		var row: int = -1
		for k in menu.saves.size():
			if String(menu.saves[k]["slot"]) == SAVE_SLOTS[0]:
				row = k
		_ok("названное сохранение в списке — по названию", row >= 0
				and String(menu.save_buttons[row].text).begins_with("«Мой замок» · "),
				String(menu.save_buttons[row].text).get_slice("\n", 0) if row >= 0 else "нет строки")
		menu.select_save(row)
		var file: String = TestEnv.file("user://menu_test/Мой_замок.mursave")
		DirAccess.make_dir_recursive_absolute(file.get_base_dir())
		var bundle: PackedByteArray = save_s.export_bundle(SAVE_SLOTS[0])
		_ok("«Отправить другу»: файл записан, подсказка говорит, что с ним делать",
				not menu.load_export_button.disabled and menu.export_to(file, bundle) and FileAccess.file_exists(file)
				and menu.load_hint_label.text.contains("Принять файл"), menu.load_hint_label.text)
		_ok("самый новый файл мира в папке находится", mm.newest_bundle(file.get_base_dir()) == file,
				mm.newest_bundle(file.get_base_dir()))
		var before: int = menu.saves.size()
		_ok("«Принять файл»: новое сохранение в списке, оно выбрано", menu.import_from(file)
				and menu.saves.size() == before + 1 and save_s.exists(taken)
				and String(menu.saves[menu.selected_save]["slot"]) == taken
				and menu.load_hint_label.text.contains("«Мой замок» принят"), menu.load_hint_label.text)
		_ok("чужой файл не принимается и ничего не добавляет", not menu.import_bytes("это не мир".to_utf8_buffer())
				and menu.saves.size() == before + 1 and menu.load_hint_label.text.contains("не принят"),
				menu.load_hint_label.text)
		save_s.remove(taken)
		DirAccess.remove_absolute(file)
		menu.show_screen("main")

	func _write_save(save_s: GDScript, slot: String, d: Dictionary) -> void:
		var f: FileAccess = FileAccess.open(save_s.path_for(slot), FileAccess.WRITE)
		f.store_buffer(save_s.encode(d))
		f.close()

	# --- Формы: адрес «По IP», «Создать игру», «Недавние», кадр LOBBY
	func _check_net_forms() -> void:
		print("== Сеть: адрес, форма хоста, поиск (MP-H) ==")
		var mm = load(MENU_SCRIPT)
		var addr_ok: Array = [
			["192.168.1.20", "192.168.1.20", NetScript.GAME_PORT],
			[" 10.0.0.5:25000 ", "10.0.0.5", 25000],
			["127.0.0.1:1", "127.0.0.1", 1],
			["255.255.255.255:65535", "255.255.255.255", 65535],
			["Kerber-PC", "kerber-pc", NetScript.GAME_PORT],
			["localhost:24650", "localhost", 24650],
			["pc.local", "pc.local", NetScript.GAME_PORT],
			# Туннель Playit (#436): имя с портом и ссылка целиком — схема и хвост «/…» отброшены.
			["woody-vie.tun.ply.gg:51164", "woody-vie.tun.ply.gg", 51164],
			["https://woody-vie.tun.ply.gg:51164", "woody-vie.tun.ply.gg", 51164],
			[" HTTPS://Woody-Vie.tun.ply.gg:51164/play ", "woody-vie.tun.ply.gg", 51164],
			["udp://1.2.3.4:5000/", "1.2.3.4", 5000],
		]
		var bad: Array = []
		for row in addr_ok:
			var r: Dictionary = mm.parse_address(row[0])
			if not bool(r["ok"]) or r["host"] != row[1] or int(r["port"]) != int(row[2]):
				bad.append("%s → %s" % [row[0], str(r)])
		_ok("адрес: IPv4[:порт] и имя хоста приняты (%d)" % addr_ok.size(), bad.is_empty(), str(bad))
		var addr_bad: Array = ["", "  ", "256.1.1.1", "1.2.3", "1.2.3.4.5", "01.2.3.4", "1.2.3.4:0",
				"1.2.3.4:65536", "1.2.3.4:", "1.2.3.4:abc", "1.2.3.4:-5", ":24642", "::1", "[::1]:24642",
				"-pc", "pc-", "пк.дом", "a b", "a..b", "1.2.3.4:+80", "https://", "http://:80",
				"https://[::1]:24642", "1.2.3.4://"]
		var passed: Array = []
		var no_reason: Array = []
		for a in addr_bad:
			var r: Dictionary = mm.parse_address(a)
			if bool(r["ok"]):
				passed.append(a)
			elif String(r["error"]) == "":
				no_reason.append(a)
		_ok("адрес: неверные отклонены с причиной (%d)" % addr_bad.size(), passed.is_empty()
				and no_reason.is_empty(), "прошли %s, без причины %s" % [str(passed), str(no_reason)])
		var hint_err: String = String(mm.parse_address("плохой адрес")["error"])
		_ok("адрес: в ошибке — подсказка формата «имя:порт»", hint_err.contains("имя:порт"), hint_err)
		# Разные версии (#436): кому обновляться — по причине от хоста.
		var vh_host: String = mm.version_hint("версии разные: протокол хоста 54, у вас 55")
		var vh_me: String = mm.version_hint("версии разные: хост 0.13.18, у вас 0.13.9")
		_ok("версии разные: подсказка, кому обновиться", vh_host.contains("хоста") and vh_me.contains("У тебя")
				and mm.version_hint("версии разные: хост dev, у вас 0.13.18") == "" and mm.version_hint("мест нет") == "",
				"%s / %s" % [vh_host, vh_me])
		# Форма хоста.
		var f0: Dictionary = mm.host_form("Экспедиция Аня", "", 4, "")
		var f1: Dictionary = mm.host_form("  Тест  ", "4242", 2, "25000")
		var f2: Dictionary = mm.host_form("Тест", "Кербер", 3, "24642")
		_ok("форма хоста: по умолчанию — порт 24642, сид случайный (−1)", bool(f0["ok"])
				and int(f0["port"]) == NetScript.GAME_PORT and int(f0["seed"]) == -1 and int(f0["slots"]) == 4)
		_ok("форма хоста: имя без краевых пробелов, сид числом, порт", bool(f1["ok"]) and f1["name"] == "Тест"
				and int(f1["seed"]) == 4242 and int(f1["port"]) == 25000 and int(f1["slots"]) == 2)
		_ok("форма хоста: сид-текст — hash() ≥ 0 (клиентам нужен --seed= ≥ 0)", bool(f2["ok"])
				and int(f2["seed"]) == (hash("Кербер") if hash("Кербер") >= 0 else hash("Кербер") & 0x7FFFFFFF)
				and int(f2["seed"]) >= 0)
		var form_bad: Array = [["", "", 4, ""], ["   ", "", 4, ""], ["x".repeat(25), "", 4, ""],
				["Тест", "", 1, ""], ["Тест", "", 5, ""], ["Тест", "", 4, "abc"], ["Тест", "", 4, "80"],
				["Тест", "", 4, "70000"], ["Тест", "", 4, str(NetScript.DISCOVERY_PORT)], ["a\tb", "", 4, ""]]
		var fb: Array = []
		for row in form_bad:
			var r: Dictionary = mm.host_form(row[0], row[1], row[2], row[3])
			if bool(r["ok"]) or String(r["error"]) == "":
				fb.append(str(row))
		_ok("форма хоста: имя 1–24, мест 2–4, порт 1024–65535 и не %d — отказ с причиной (%d)"
				% [NetScript.DISCOVERY_PORT, form_bad.size()], fb.is_empty(), str(fb))
		_ok("длина имени — ровно 24 можно", bool(mm.host_form("x".repeat(24), "", 4, "")["ok"]))
		# «Недавние» в профиле.
		var p: Profile = Profile.new()
		for a in ["1.1.1.1", "2.2.2.2", "1.1.1.1", "3.3.3.3:25000"]:
			p.remember_ip(a)
		_ok("«Недавние»: новые сверху, без повторов", p.recent_ips == PackedStringArray(["3.3.3.3:25000",
				"1.1.1.1", "2.2.2.2"]), str(p.recent_ips))
		for k in 20:
			p.remember_ip("10.0.0.%d" % k)
		_ok("«Недавние»: не больше %d" % Profile.RECENT_IPS_MAX, p.recent_ips.size() == Profile.RECENT_IPS_MAX
				and p.recent_ips[0] == "10.0.0.19")
		# Кадр LOBBY.
		var st: Dictionary = NetCodec.decode_lobby(NetCodec.encode_lobby_state(true, [2, 7, 0xFFFFFFFF]))
		var rd: Dictionary = NetCodec.decode_lobby(NetCodec.encode_lobby_ready(true))
		_ok("кадр LOBBY: состояние и «Готов» туда-обратно", st.get("started") == true
				and st.get("ready") == [2, 7, 0xFFFFFFFF] and rd.get("on") == true
				and int(rd.get("kind", -1)) == NetCodec.LOBBY_READY)
		_ok("кадр LOBBY: битый — {}", NetCodec.decode_lobby(PackedByteArray([0, 1, 2, 0])).is_empty()
				and NetCodec.decode_lobby(PackedByteArray([9, 1])).is_empty()
				and NetCodec.decode_lobby(PackedByteArray()).is_empty())

	# --- Поиск: формат, совместимость, адреса, запрос/ответ на 127.0.0.1
	func _check_discovery() -> void:
		var q: PackedByteArray = LanDiscovery.encode_query(NetScript.PROTO)
		_ok("запрос GCQ1 + proto u16 — 6 Б", q.size() == 6 and LanDiscovery.decode_query(q) == NetScript.PROTO
				and q.slice(0, 4).get_string_from_ascii() == "GCQ1")
		_ok("не запрос — −1", LanDiscovery.decode_query("GCQ2xx".to_ascii_buffer()) == -1
				and LanDiscovery.decode_query(PackedByteArray([1, 2, 3])) == -1)
		var full: Dictionary = {"proto": NetScript.PROTO, "build": "dev", "name": "Экспедиция Аня",
				"host": "Аня", "n": 2, "max": 4, "port": 24642, "day": 3, "st": "game", "pw": false}
		var ans: PackedByteArray = LanDiscovery.encode_answer(full)
		var back: Dictionary = LanDiscovery.decode_answer(ans)
		var same: bool = not back.is_empty()
		for k in full:
			same = same and back.get(k) == full[k]
		print("  ЗАМЕР: запрос %d Б, ответ %d Б (имя «%s», ник «%s»)" % [q.size(), ans.size(), full["name"],
				full["host"]])
		_ok("ответ GCA1 + JSON туда-обратно, ≤ 200 Б", same and int(back["v"]) == LanDiscovery.ANSWER_V
				and ans.size() <= 200, "%d Б %s" % [ans.size(), str(back)])
		var junk: Array = [PackedByteArray(), "GCA1".to_ascii_buffer(), "GCA1{".to_utf8_buffer(),
				"GCA1[1,2]".to_utf8_buffer(), "GCQ1{}".to_utf8_buffer(),
				("GCA1" + JSON.stringify({"v": 1})).to_utf8_buffer(),
				("GCA1" + JSON.stringify(full).replace("24642", "70000")).to_utf8_buffer(),
				("GCA1" + JSON.stringify(full).replace("\"dev\"", "5")).to_utf8_buffer()]
		var took: int = 0
		for j in junk:
			if not LanDiscovery.decode_answer(j).is_empty():
				took += 1
		_ok("битый ответ — {} (%d случаев)" % junk.size(), took == 0, "принято %d" % took)
		var me: Array = [NetScript.PROTO, "0.5.0"]
		var cases: Array = [
			[{"proto": NetScript.PROTO, "build": "0.5.0", "n": 1, "max": 4}, ""],
			[{"proto": NetScript.PROTO + 1, "build": "0.5.0", "n": 1, "max": 4}, "другой протокол"],
			[{"proto": NetScript.PROTO, "build": "0.4.2", "n": 1, "max": 4}, "другая версия: у хоста 0.4.2, у вас 0.5.0"],
			[{"proto": NetScript.PROTO, "build": "0.5.0", "n": 4, "max": 4}, NetScript.R_FULL],
			[{"proto": NetScript.PROTO, "build": "0.5.0", "n": 1, "max": 4, "pw": true}, "парол"],
		]
		var wrong: Array = []
		for c in cases:
			var r: String = LanDiscovery.incompat_reason(c[0], me[0], me[1])
			if (c[1] == "" and r != "") or (c[1] != "" and not r.contains(c[1])):
				wrong.append("%s → «%s»" % [str(c[0]), r])
		_ok("совместимость: протокол, сборка, места, пароль — причина словами", wrong.is_empty(), str(wrong))
		_ok("две сборки dev совместимы", LanDiscovery.incompat_reason({"proto": NetScript.PROTO,
				"build": "dev", "n": 1, "max": 2}, NetScript.PROTO, "dev") == "")
		var v4_ok: bool = LanDiscovery.is_ipv4("0.0.0.0") and LanDiscovery.is_ipv4("192.168.1.255") \
				and not LanDiscovery.is_ipv4("192.168.1") and not LanDiscovery.is_ipv4("192.168.01.1") \
				and not LanDiscovery.is_ipv4("1.2.3.256") and not LanDiscovery.is_ipv4("a.b.c.d")
		_ok("строгий IPv4", v4_ok)
		_ok("частные диапазоны 10/8, 172.16/12, 192.168/16", LanDiscovery.is_private("10.1.2.3")
				and LanDiscovery.is_private("172.16.0.1") and LanDiscovery.is_private("172.31.255.1")
				and not LanDiscovery.is_private("172.32.0.1") and LanDiscovery.is_private("192.168.0.7")
				and not LanDiscovery.is_private("8.8.8.8") and not LanDiscovery.is_private("127.0.0.1"))
		var bt: PackedStringArray = LanDiscovery.broadcast_targets()
		var bt_ok: bool = bt.size() >= 1 and bt[0] == "255.255.255.255"
		for t in bt:
			bt_ok = bt_ok and LanDiscovery.is_ipv4(t) and t.ends_with(".255") and not t.begins_with("127.")
		_ok("цели broadcast: 255.255.255.255 и x.y.z.255 своих IPv4", bt_ok, str(bt))
		# Запрос/ответ на петле (без окна брандмауэра): хост-ответчик и поиск в одном процессе.
		var host_d: LanDiscovery = LanDiscovery.new()
		var cli_d: LanDiscovery = LanDiscovery.new()
		add_child(host_d)
		add_child(cli_d)
		var port: int = 0
		var base: int = 26100 + OS.get_process_id() % 400
		for k in 10:
			if host_d.start_host(base + k, "127.0.0.1", func() -> Dictionary: return full) == OK:
				port = base + k
				break
		_ok("ответчик поиска на 127.0.0.1", port > 0, str(port))
		if port == 0:
			host_d.queue_free()
			cli_d.queue_free()
			return
		var t0: int = Time.get_ticks_usec()
		var err: Error = cli_d.start_search(port, "127.0.0.1", PackedStringArray(["127.0.0.1"]))
		var guard: int = 0
		while cli_d.hosts.is_empty() and guard < 500:
			host_d._poll()
			cli_d._poll()
			OS.delay_usec(500)
			guard += 1
		var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		var key: String = "127.0.0.1:24642"
		var e: Dictionary = cli_d.hosts.get(key, {})
		_ok("поиск на петле: игра в списке, поля и причина пустая", err == OK and not e.is_empty()
				and e.get("name") == "Экспедиция Аня" and int(e.get("n", 0)) == 2 and String(e.get("reason", "?")) == ""
				and cli_d.queries_sent == 1 and host_d.answers_sent >= 1,
				"%.2f мс, запросов %d, ответов %d" % [ms, cli_d.queries_sent, host_d.answers_sent])
		print("  ЗАМЕР: круг запрос → ответ на 127.0.0.1 — %.2f мс" % ms)
		cli_d.my_build = "0.0.1-другая"
		cli_d.refresh()
		guard = 0
		while cli_d.hosts.is_empty() and guard < 500:
			host_d._poll()
			cli_d._poll()
			OS.delay_usec(500)
			guard += 1
		var row: String = ServerBrowser.row_text(cli_d.hosts.get(key, {}))
		_ok("«Обновить» — список заново; другая сборка — с причиной", String(cli_d.hosts.get(key, {}).get("reason",
				"")).begins_with("другая версия") and row.contains("версия dev") and row.contains("протокол %d"
				% NetScript.PROTO) and row.contains("2/4") and row.contains("день 3"), row.replace("\n", " | "))
		host_d.stop()
		cli_d.stop()
		host_d.queue_free()
		cli_d.queue_free()

	# --- Замер: Player._draw до V4 против скафандра
	func _bench_start() -> void:
		var s: GDScript = GDScript.new()
		s.source_code = BENCH_PLAYER_SRC
		s.reload()
		for old in [true, false]:
			var bp = s.new()
			bp.reps = BENCH_REPS
			bp.old = old
			add_child(bp)
			_bench_nodes.append(bp)

	func _bench_report() -> void:
		var names: Array = ["Player._draw до V4 (прежний красный герой)", "Player._draw после (скафандр V4)"]
		var line: String = ""
		var five: String = ""
		for k in _bench_nodes.size():
			var n = _bench_nodes[k]
			var avg: float = float(n.usec) / maxf(1.0, float(n.calls))
			line += "%s: лучший кадр %.2f, среднее %.2f; " % [names[k], float(n.best), avg]
			five += "%s %.1f; " % ["до" if k == 0 else "после", avg * 5.0]
		print("  ЗАМЕР (мкс на одного героя, %d кадров × %d рисунков): %s"
				% [BENCH_FRAMES, BENCH_REPS, line])
		print("  ЗАМЕР 4 героя + двойник, мкс/кадр (×5 среднего): %s" % five)
		_ok("замер шёл (рисунки были)", int(_bench_nodes[0].calls) > 0 and int(_bench_nodes[1].calls) > 0)
		for n in _bench_nodes:
			n.queue_free()
		_bench_nodes.clear()


# ------------------------------------------------------------- отдельный запуск

var _runner: Runner = null
var _step: int = 0
var _menu = null
var _frames: int = 0
## Меню, в котором нажали «Язык»: после нажатия сцена должна смениться на новую.
var _lang_menu_id: int = 0
## Сколько раз нажали «Язык» в проверке смены языка: по кругу через все переводы.
var _lang_turn: int = 0
var _shot_path: String = ""
## Какой экран меню снимать (--menu-screen=free|workshop|settings|worlds|…); пусто — главный.
var _shot_screen: String = ""
## «Размер надписей» для снимка (--menu-ui=2 — как на телефоне; вместе с --touch меню
## растёт под экран). Ноль — как есть.
var _shot_ui: float = 0.0
## Версия сборки на снимке (--menu-build=0.62.0): какой меню назовёт себя серверам «Наших
## миров». Пусто — как есть («dev» у сборки из исходников).
var _shot_build: String = ""
var _checks: int = 0
var _fails: int = 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--menu-shot="):
			_shot_path = a.substr(12)
		elif a.begins_with("--menu-screen="):
			_shot_screen = a.substr(14)
		elif a.begins_with("--menu-ui="):
			_shot_ui = a.substr(10).to_float()
		elif a.begins_with("--menu-build="):
			_shot_build = a.substr(13).strip_edges()
		elif a.begins_with("--sheets="):
			_sheets_dir = a.substr(9)


func _process(_delta: float) -> bool:
	if _shot_path != "":
		return _shot_step()
	match _step:
		0:
			_runner = Runner.new(null, true)
			root.add_child(_runner)
			_runner.start(null)
			_step = 1
		1:
			if _runner.done:
				_checks += _runner.checks
				_fails += _runner.fails
				_runner.queue_free()
				_step = 30
		# --- «Язык» (ADR-013): меню-сцена после смены языка открывается заново — на «Настройках».
		30:
			_start_language()
			_frames = 0
			_step = 31
		31:
			_frames += 1          # настройки свёрстаны — тап «Язык»
			if _frames >= 3:
				_lang_menu_id = _menu.get_instance_id()
				_tap(_menu.language_button)
				_frames = 0
				_step = 32
		32:
			_frames += 1
			var fresh: Node = current_scene
			if fresh != null and fresh.get_instance_id() != _lang_menu_id and fresh.get("language_button") != null:
				_menu = fresh
				# Языки идут по кругу, как в Tr.languages(): английский, испанский… и снова русский.
				var langs: PackedStringArray = Tr.languages()
				_lang_turn += 1
				_check_language_reload(langs[_lang_turn % langs.size()])
				_frames = 0
				_step = 35 if _lang_turn % langs.size() == 0 else 31
			elif _frames > 300:
				_ok("после смены языка меню открылось заново", false, "нет нового меню за 300 кадров")
				_step = 35
		35:
			_finish_language()
			_step = 2
		2:
			_start_single()
			_frames = 0
			_step = 3
		3:
			# Пара кадров на вёрстку контейнеров — и дальше всё тапами.
			_frames += 1
			if _frames >= 3:
				_tap_menu()
				_frames = 0
				_step = 6
		6:
			_frames += 1          # экран поиска свёрстан — второй заход тапов (MP-H)
			if _frames >= 3:
				_tap_menu_net()
				_frames = 0
				_step = 20
		20:
			_frames += 1          # экран поиска свёрстан — «Назад», «Свободная игра»
			if _frames >= 3:
				_tap_menu2()
				_frames = 0
				_step = 21
		21:
			_frames += 1          # экран «Свободная игра» свёрстан — хардкор, сид, «Новый мир»
			if _frames >= 3:
				_tap_menu3()
				_frames = 0
				_step = 5
		5:
			_frames += 1
			var sc: Node = current_scene
			if sc != null and sc != _menu and sc.get("player") != null:
				_check_single(sc)
				_step = 7
			elif _frames > 600:
				_ok("мир из меню запустился", false, "нет сцены игры за 600 кадров")
				_step = 4
		# --- «Загрузить» (#132): сохранили → в меню видно → загрузили → мир тот же.
		7:
			_save_run(current_scene)
			_open_menu()
			_frames = 0
			_step = 8
		8:
			_frames += 1
			if _frames >= 3:
				_tap_load()
				_frames = 0
				_step = 19
		19:
			_frames += 1          # экран «Свободная игра» свёрстан — тап «Загрузить»
			if _frames >= 3:
				_tap_load_button()
				_frames = 0
				_step = 9
		9:
			_frames += 1
			if not is_instance_valid(_menu):
				_ok("список сохранений открыт", false, "меню закрылось раньше «Загрузить»")
				_step = 4
			elif _frames >= 3:
				_tap_load_row()
				_frames = 0
				_step = 18
		18:
			_frames += 1
			if _frames >= 3:
				_tap(_menu.load_go_button)
				_frames = 0
				_step = 10
		10, 17:
			_frames += 1
			var sc: Node = current_scene
			if sc != null and sc != _menu and sc.get("player") != null and _frames >= 3:
				_check_loaded(sc, _step == 17)
				_step = 11 if _step == 10 else 4
			elif _frames > 600:
				_ok("мир из сохранения запустился", false, "нет сцены игры за 600 кадров")
				_step = 4
		11:
			_open_menu()
			_menu.show_screen("together")   # «Создать игру» — на экране «Вместе по сети»
			_frames = 0
			_step = 12
		12, 13, 14, 15, 16:
			_frames += 1
			if _frames >= 3:
				_tap_host(_step)
				_frames = 0
				_step += 1
		4:
			var net: Node = root.get_node("Net")
			if net.is_online():
				net.leave()
			net.session = {}
			load("res://scripts/core/save.gd").remove("1")
			DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
			DirAccess.remove_absolute(Profile.default_path())
			print("")
			print("ИТОГ: проверок %d, провалов %d" % [_checks, _fails])
			quit(1 if _fails > 0 else 0)
			return true
	return false


func _ok(label: String, cond: bool, extra: String = "") -> void:
	_checks += 1
	if cond:
		print("  OK   %s %s" % [label, extra])
	else:
		_fails += 1
		print("  FAIL %s %s" % [label, extra])


## Превью меню раскладывает котика само — без героя, чтобы не тянуть за собой мир (#1516). Чем
## его раскладка отличается от раскладки стоящего героя ("" — ничем): виды, обе стороны, вдох и
## выдох.
static func _pose_unlike_hero() -> String:
	var menu_script: Variant = load("res://scripts/ui/main_menu.gd")
	var pv: Node2D = menu_script.AvatarPreview.new()
	var hero: Node2D = load("res://scripts/entities/player.gd").new()
	var diff: String = ""
	for look in [0, Profile.DEFAULT_LOOK, Profile.Look.pack(PackedInt32Array([3, 5, 1, 2])),
			Profile.Look.pack(PackedInt32Array([15, 7, 3, 3]))]:
		for t in [0.0, 0.5, 0.9, 1.9, 2.1, 2.7, 3.4]:
			pv.look = look
			pv.t = t
			hero.look = look
			hero._breath = t
			hero.facing = pv.facing()
			if pv.pose() != hero.body_layout():
				diff = "вид %04x, t=%.1f" % [look, t]
	pv.free()
	hero.free()
	return diff


## «Одиночная игра»: меню — текущая сцена, как при запуске без аргументов.
## Меню-сцена на своём профиле процесса: меню, собранное заново, берёт профиль по умолчанию.
func _start_language() -> void:
	print("== Язык: меню открывается заново ==")
	DirAccess.remove_absolute(Profile.default_path())
	root.get_node("Net").session = {}
	_menu = load(MENU_SCENE).instantiate()
	root.add_child(_menu)
	current_scene = _menu
	_menu.show_screen("settings")


func _check_language_reload(lang: String) -> void:
	var ui: CanvasLayer = root.get_node("UI")
	_ok("тап по «Язык»: меню собрано заново на языке «%s» и открыто на «Настройках»" % lang,
			Tr.language() == lang and Profile.read_language() == lang and _menu.current_screen == "settings"
			and (_menu.screens["settings"] as Control).visible and not (_menu.screens["main"] as Control).visible
			and String(_menu.language_button.text).contains(Tr.name_of(lang)),
			"%s, экран «%s», «%s»" % [Tr.language(), _menu.current_screen, _menu.language_button.text])
	_ok("пауза дерева и скрытый HUD пережили пересборку меню", paused and not ui.visible)
	var back: Button = _button_in(_menu.screens["settings"], "Назад")
	var catalog: Translation = null if lang == Tr.SOURCE else Tr.catalog(lang)
	var want: String = "Назад" if catalog == null else String(catalog.get_message("Назад"))
	_ok("надписи нового меню — на языке «%s»" % lang, back != null and back.atr(back.text) == want and want != "",
			back.atr(back.text) if back != null else "нет кнопки")


func _finish_language() -> void:
	Tr.set_language(Tr.SOURCE, false)
	if is_instance_valid(_menu):
		current_scene = null
		_menu.free()
	_menu = null
	DirAccess.remove_absolute(Profile.default_path())


func _start_single() -> void:
	print("== Одиночная игра из меню ==")
	DirAccess.make_dir_recursive_absolute(TMP_DIR)
	DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
	var p: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
	p.look = Profile.Look.pack(PackedInt32Array([5, 0, 0, 0]))
	p.save_to(TestEnv.file(TMP_PROFILE))
	Profile.write_flag("net", "rules_seen", TestEnv.file(TMP_PROFILE))   # три правила перед сетью уже видели
	root.get_node("Net").session = {}
	_menu = load(MENU_SCENE).instantiate()
	_menu.set("profile_path", TestEnv.file(TMP_PROFILE))
	root.add_child(_menu)
	current_scene = _menu
	var ui: CanvasLayer = root.get_node("UI")
	_ok("меню-сцена: дерево на паузе, HUD скрыт", paused and not ui.visible)
	_ok("превью в цвете профиля", _menu.preview.look == p.look)



## Тапы (InputEventScreenTouch; мышь эмулируется из касаний, как на телефоне):
## цвет ▶ (5 → 6), «Найти игру» — «Скоро», галочка хардкора, «Одиночная игра».
func _tap_menu() -> void:
	var out: Array = []
	var screen: Rect2 = Rect2(Vector2.ZERO, _menu.size).grow(1.0)
	for c in _menu.find_children("*", "Control", true, false):
		if (c as Control).is_visible_in_tree() and not screen.encloses((c as Control).get_global_rect()):
			out.append("%s %s" % [c.get_class(), str((c as Control).get_global_rect())])
	_ok("меню целиком помещается в %dx%d" % [int(_menu.size.x), int(_menu.size.y)], out.is_empty(),
			str(out.slice(0, 3)))
	print("  (тапы по меню)")
	# Окрас 6 и шарфик — платные в лавке: в тестовом профиле они уже куплены.
	Shop.grant(Profile.Look.with_part(_menu.profile.look, Profile.Look.COLOR, 6), TestEnv.file(TMP_PROFILE))
	_tap(_menu.look_arrows[1])
	_ok("тап по ▶ цвета: цвет 6", Profile.Look.part(_menu.profile.look, Profile.Look.COLOR) == 6
			and _menu.preview.look == _menu.profile.look, "look=%d" % _menu.profile.look)
	_menu.net_bind = "127.0.0.1"           # MP-H: поиск только на петле — без окна брандмауэра
	_menu.discovery_targets = PackedStringArray(["127.0.0.1:9"])
	_tap(_menu.together_button)
	_ok("тап по «Вместе по сети» — экран сети", _menu.current_screen == "together")


## Экран «Вместе по сети» свёрстан: «Найти игру».
func _tap_menu_net() -> void:
	_tap(_menu.net_buttons[1])
	_ok("тап по «Найти игру» — экран поиска, поиск идёт", _menu.current_screen == "browser"
			and _menu.browser.discovery.is_running())


## Второй заход тапов (экран поиска уже свёрстан): «Назад» — «Вместе по сети», ещё «Назад» —
## главный экран, «Свободная игра».
func _tap_menu2() -> void:
	_tap(_button_in(_menu.screens["browser"], "Назад"))
	_ok("тап по «Назад» — «Вместе по сети», поиск остановлен", _menu.current_screen == "together"
			and not _menu.browser.discovery.is_running())
	_menu.go_back()   # «Назад» Android
	_ok("ещё «Назад» — главный экран", _menu.current_screen == "main", _menu.current_screen)
	_tap(_menu.free_button)
	_ok("тап по «Свободная игра» — экран свободной игры", _menu.current_screen == "free")


## Третий заход: хардкор, сид, «Новый мир».
func _tap_menu3() -> void:
	_tap(_menu.hardcore_box)
	_ok("тап по «Хардкор»: включён", _menu.hardcore_box.button_pressed
			and String(_menu.hardcore_box.text).ends_with("да"))
	# Ярмарка — правило мира (ADR-034): выбирают здесь, до начала игры.
	_ok("ярмарка в новом мире по умолчанию есть", _menu.fair_box.button_pressed and _menu.fair_box.text.ends_with("да")
			and _menu.host_fair_box.button_pressed)
	_tap(_menu.fair_box)
	_ok("тап по «Ярмарка с соседями»: в этом мире её не будет", not _menu.fair_box.button_pressed
			and _menu.fair_box.text.ends_with("нет"))
	_menu.seed_edit.text = "4242"
	_tap(_menu.single_button)


## Кнопка с таким текстом внутри узла (первая).
func _button_in(node: Node, text: String) -> Button:
	for b in node.find_children("*", "Button", true, false):
		if (b as Button).text == text:
			return b
	return null


func _tap(ctrl: Control) -> void:
	var p: Vector2 = ctrl.get_viewport().get_final_transform() \
			* (ctrl.get_global_transform_with_canvas() * (ctrl.size * 0.5))
	var down: InputEventScreenTouch = InputEventScreenTouch.new()
	down.index = 0
	down.position = p
	down.pressed = true
	Input.parse_input_event(down)
	var up: InputEventScreenTouch = down.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()


func _check_single(sc: Node) -> void:
	var pl = sc.get("player")
	var lv: Variant = pl.get("look")
	var look: int = int(lv) if lv is int else -1
	_ok("мир запущен с сидом из меню", int(sc.get("seed_value")) == 4242, str(sc.get("seed_value")))
	_ok("хардкор галочкой", sc.get("hardcore") == true)
	_ok("герой-котик в окрасе из профиля", Avatar.resolve(look, Profile.Look.COLOR) == 6
			and Avatar.is_cat(look) and Avatar.cat_coat(look) == Avatar.CAT_COATS[6], "look=%d" % look)
	_ok("после меню пауза снята, HUD виден", not paused and (root.get_node("UI") as CanvasLayer).visible)


# ------------------------------------------------------------- «Загрузить» (#132)
## Мир из меню меняется (день 3, метка в инвентаре, выкопанный столбик у героя) и
## сохраняется в слот F5 — «1» (в тестовом прогоне — файл процесса, TestEnv). Дальше —
## меню, тап «Загрузить» → строка → «Загрузить»: мир тот же; затем «Создать игру» →
## «Из сохранения…» → «Выбрать» → «Создать» → «Старт»: хост грузит тот же слот.

## Что сверяем после загрузки: {seed, tiles, day, mark}.
var _saved: Dictionary = {}
## Метка в инвентаре: id и сколько.
var _mark_id: int = 0
const MARK_N: int = 11


func _save_run(sc: Node) -> void:
	print("== «Загрузить» из меню (#132) ==")
	var save_s: GDScript = load("res://scripts/core/save.gd")
	var ids: GDScript = load("res://scripts/core/ids.gd")
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var pl = sc.get("player")
	_mark_id = int(ids.I.SCRAP)
	game.day_number = 3
	pl.inv.add(_mark_id, MARK_N)
	var c: Vector2i = world.world_to_cell(pl.global_position)
	for dy in 3:
		world.set_tile_raw(c.x + 4, c.y + 2 + dy, int(ids.T.AIR))
	save_s.remove("1")
	var ok: bool = save_s.save_game("1")
	_ok("F5-слот «1» записан — файл процесса", ok and save_s.exists("1")
			and save_s.path_for("1").contains(TestEnv.MARK), "%s %s" % [save_s.path_for("1"), save_s.last_error])
	_saved = {"seed": int(world.world_seed), "tiles": (world.tiles as PackedByteArray).duplicate(), "day": 3,
			"mark": int(pl.inv.count_of(_mark_id))}


## Меню — снова текущая сцена (как после выхода из игры): сцена игры уходит.
func _open_menu() -> void:
	var old: Node = current_scene
	root.get_node("Net").session = {}
	_menu = load(MENU_SCENE).instantiate()
	_menu.set("profile_path", TestEnv.file(TMP_PROFILE))
	root.add_child(_menu)
	current_scene = _menu
	if old != null and old != _menu:
		old.queue_free()


func _tap_load() -> void:
	_ok("сохранение есть — «Загрузить» активна", not _menu.load_button.disabled)
	# #119: «Продолжить» — последний одиночный забег, кнопка одна, меню по-прежнему влезает.
	var out: Array = []
	var screen: Rect2 = Rect2(Vector2.ZERO, _menu.size).grow(1.0)
	for c in _menu.find_children("*", "Control", true, false):
		if (c as Control).is_visible_in_tree() and not screen.encloses((c as Control).get_global_rect()):
			out.append("%s %s" % [c.get_class(), str((c as Control).get_global_rect())])
	var n_cont: int = 0
	for b in _menu.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree() and String((b as Button).text).begins_with("Продолжить"):
			n_cont += 1
	_ok("«Продолжить» — этот забег (день 3), одна кнопка, фокус на ней", _menu.continue_button.visible
			and not _menu.continue_button.disabled and _menu.continue_button.text == "Продолжить · день 3"
			and String(_menu.continue_info.get("slot", "")) == "1" and n_cont == 1
			and _menu.get_viewport().gui_get_focus_owner() == _menu.continue_button, _menu.continue_button.text)
	var page_h: float = (_menu.main_page as Control).get_combined_minimum_size().y
	_ok("с «Продолжить» меню помещается в %dx%d и по высоте в 720" % [int(_menu.size.x), int(_menu.size.y)],
			out.is_empty() and page_h <= 720.0, "страница %.0f px %s" % [page_h, str(out.slice(0, 3))])
	_tap(_menu.free_button)
	_ok("тап «Свободная игра» — там «Загрузить»", _menu.current_screen == "free")


## Экран «Свободная игра» свёрстан: тап «Загрузить».
func _tap_load_button() -> void:
	var t0: int = Time.get_ticks_usec()
	_tap(_menu.load_button)
	print("  ЗАМЕР: тап «Загрузить» → список (настоящий файл %.1f КБ) — %.2f мс" % [
			float(FileAccess.get_file_as_bytes(load("res://scripts/core/save.gd").path_for("1")).size()) / 1024.0,
			float(Time.get_ticks_usec() - t0) / 1000.0])


## Экран «load» свёрстан: строка сохранения и тап по ней.
func _tap_load_row() -> void:
	var row: String = _menu.save_buttons[0].text if not _menu.save_buttons.is_empty() else ""
	_ok("тап «Загрузить» — список, строка сохранения: мир № 4242, день 3", _menu.current_screen == "load"
			and _menu.saves.size() == 1 and row.contains("мир № 4242 · день 3"), row.replace("\n", " | "))
	_tap(_menu.save_buttons[0])
	_ok("тап по строке — выбрана", _menu.selected_save == 0 and _menu.save_buttons[0].button_pressed)


## Мир после загрузки — тот же, что в момент сохранения.
func _check_loaded(sc: Node, host: bool) -> void:
	var world: Node = root.get_node("World")
	var game: Node = root.get_node("Game")
	var net: Node = root.get_node("Net")
	var pl = sc.get("player")
	var tiles: PackedByteArray = world.tiles
	var diff: int = 0
	if tiles.size() == (_saved["tiles"] as PackedByteArray).size():
		for i in tiles.size():
			if tiles[i] != _saved["tiles"][i]:
				diff += 1
	else:
		diff = -1
	var who: String = "хост" if host else "одиночная"
	_ok("%s: мир того же сида, клетки совпали" % who, int(world.world_seed) == int(_saved["seed"]) and diff == 0,
			"сид %d, разных клеток %d" % [int(world.world_seed), diff])
	_ok("%s: смена и инвентарь из сохранения" % who, int(game.day_number) == int(_saved["day"])
			and int(pl.inv.count_of(_mark_id)) == int(_saved["mark"]),
			"день %d, метка %d" % [int(game.day_number), int(pl.inv.count_of(_mark_id))])
	if host:
		_ok("хост: сетевая игра, слот из меню в Net.session[load]", net.is_host()
				and String(net.session.get("load", "")) == "1")
	else:
		_ok("одиночная: без хардкора, ключ load снят (перезапуск — новый забег)", sc.get("hardcore") == false
				and not net.session.has("load") and String(net.session.get("mode", "")) == "single")


## «Создать игру» тапами: 12 — форма, 13 — «Из сохранения…», 14 — «Выбрать»,
## 15 — «Создать» (лобби), 16 — «Старт».
func _tap_host(step: int) -> void:
	var net: Node = root.get_node("Net")
	match step:
		12:
			var port: int = 27300 + OS.get_process_id() % 200 * 2
			_menu.net_bind = "127.0.0.1"   # петля — без окна брандмауэра
			_menu.discovery_port = port + 1
			_menu.discovery_targets = PackedStringArray(["127.0.0.1:%d" % (port + 1)])
			_tap(_menu.net_buttons[0])
			_menu.host_port_edit.text = str(port)
			_ok("тап «Создать игру» — форма, «Из сохранения…» активна", _menu.current_screen == "host"
					and not _menu.host_load_button.disabled)
		13:
			_tap(_menu.host_load_button)
			_ok("тап «Из сохранения…» — список", _menu.current_screen == "load" and _menu.saves.size() == 1
					and _menu.load_go_button.text == "Выбрать")
		14:
			_tap(_menu.save_buttons[0])
			_tap(_menu.load_go_button)
			_ok("тап «Выбрать» — форма: номер мира 4242 из файла, поле закрыто", _menu.current_screen == "host"
					and _menu.host_load_slot == "1" and _menu.host_seed_edit.text == "4242"
					and not _menu.host_seed_edit.editable)
		15:
			_tap(_menu.host_create_button)
			_ok("тап «Создать» — лобби хоста, Net.session[load] = слот, сид файла", _menu.current_screen == "lobby"
					and net.is_host() and String(net.session.get("load", "")) == "1"
					and int(net.session.get("seed", -1)) == 4242, _menu.host_error_label.text)
		16:
			_tap(_menu.start_button)


# ------------------------------------------------------------- снимок и листы

## Листы (--sheets=): {"vp": SubViewport, "sheet": Sheet, "file": имя, "groups": клетки}.
var _sheets: Array = []
var _sheets_dir: String = ""


func _shot_step() -> bool:
	_frames += 1
	match _step:
		0:
			DirAccess.make_dir_recursive_absolute(TMP_DIR)
			DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
			var p: Profile = Profile.load_or_create(TestEnv.file(TMP_PROFILE))
			p.save_to(TestEnv.file(TMP_PROFILE))
			# Есть сохранение (#132) — «Загрузить» на снимке активна, как у играющего.
			var save_s: GDScript = load("res://scripts/core/save.gd")
			var f: FileAccess = FileAccess.open(save_s.path_for(SAVE_SLOTS[0]), FileAccess.WRITE)
			f.store_buffer(save_s.encode({"version": save_s.VERSION, "seed": 31337, "game": {"day_number": 4}}))
			f.close()
			var ui: Node = root.get_node_or_null("UI")
			if _shot_ui > 0.0 and ui != null:
				ui.call("set_ui_scale", _shot_ui, false)   # в профиль не пишем: только этот снимок
			if _shot_build != "":
				ProjectSettings.set_setting("application/config/version", _shot_build)
			_menu = load(MENU_SCENE).instantiate()
			_menu.set("profile_path", TestEnv.file(TMP_PROFILE))
			root.add_child(_menu)
			current_scene = _menu
			if _shot_screen == "workshop":
				_menu.show_workshop()   # строки слотов пишет показ экрана
			elif _shot_screen == "atelier":
				# Ателье с готовым рисунком: сердечко на тридцать две нитки, три купленные катушки.
				var atelier: GDScript = load("res://scripts/core/atelier.gd")
				var heart: PackedByteArray = atelier.blank()
				var rows: Array = [".XX..XX.", "XWXXXXXX", "XXXXXXXX", ".XXXXXX.", "..XXXX..", "...XX...", "........"]
				for y in rows.size():
					for x in 8:
						var ch: String = String(rows[y])[x]
						heart[y * 8 + x] = 4 if ch == "X" else (1 if ch == "W" else 0)
				var cfg: ConfigFile = ConfigFile.new()
				Profile.fetch(cfg, TestEnv.file(TMP_PROFILE))
				cfg.set_value("atelier", "spools", 3)
				cfg.set_value("wallet", "fish", 35)
				Profile.store(cfg, TestEnv.file(TMP_PROFILE))
				atelier.write(heart, TestEnv.file(TMP_PROFILE))
				_menu.show_atelier()
			elif _shot_screen == "atelier_guide":
				# Ателье со схемой для вышивки: «котик» вышит наполовину, дальше — точки канвы.
				var atelier2: GDScript = load("res://scripts/core/atelier.gd")
				var cat: PackedByteArray = atelier2.guide_cells(7)
				for i in range(4 * 8, 7 * 8):
					cat[i] = 0
				var cfg2: ConfigFile = ConfigFile.new()
				Profile.fetch(cfg2, TestEnv.file(TMP_PROFILE))
				cfg2.set_value("atelier", "spools", 2)
				cfg2.set_value("wallet", "fish", 12)
				Profile.store(cfg2, TestEnv.file(TMP_PROFILE))
				atelier2.write(cat, TestEnv.file(TMP_PROFILE))
				_menu.show_atelier()
				_menu.atelier_guide = 6
				_menu.atelier_next_guide()
				_menu.atelier_editor.select(5)
			elif _shot_screen == "worlds":
				_menu.show_worlds()   # «Наши миры»: пробы спрашивают миры (свой список — флаг --worlds=)
			elif _shot_screen != "" and _menu.screens.has(_shot_screen):
				_menu.show_screen(_shot_screen)
			_frames = 0
			_step = 1
		1:
			# Превью дышит; снимаем, когда герой стоит лицом вправо. «Наши миры» — когда миры
			# ответили (или вышло время пробы).
			var asking: bool = false
			if _shot_screen == "worlds":
				for p in _menu.world_probes:
					asking = asking or p.busy()
			if (_frames >= 45 and not asking) or _frames >= 600:
				_step = 2
				_save_shot()
		3:
			_menu.queue_free()
			_menu = null
			if _sheets_dir == "":
				_step = 6
			else:
				_sheets_start()
				_frames = 0
				_step = 4
		4:
			if _frames >= 4:
				_step = 5
				_sheets_finish()
		6:
			load("res://scripts/core/save.gd").remove(SAVE_SLOTS[0])
			DirAccess.remove_absolute(TestEnv.file(TMP_PROFILE))
			print("ИТОГ: проверок %d, провалов %d" % [_checks, _fails])
			quit(1 if _fails > 0 else 0)
			return true
	return false


func _save_shot() -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path: String = ProjectSettings.globalize_path(_shot_path)
	var err: Error = img.save_png(path)
	print("СНИМОК МЕНЮ: %s (%dx%d) %s" % [path, img.get_width(), img.get_height(), error_string(err)])
	_ok("снимок меню сохранён", err == OK)
	_step = 3


## Позы листа героя: подпись, фаза шага, доля скорости, дыхание, прыжок, работа,
## урон.
const SHEET_POSES: Array = [
	["стоит", 0.0, 0.0, 0.3, false, false, 0.0],
	["шаг 1", 1.3, 1.0, 0.0, false, false, 0.0],
	["шаг 2", 2.9, 1.0, 0.0, false, false, 0.0],
	["шаг 3", 4.4, 1.0, 0.0, false, false, 0.0],
	["прыжок", 0.0, 0.6, 0.0, true, false, 0.0],
	["копка", 0.0, 0.0, 0.0, false, true, 0.0],
	["урон", 0.0, 0.0, 0.3, false, false, 0.8],
]


func _sheets_start() -> void:
	_sheets.append(_sheet_facing())
	_sheets.append(_sheet_variants())
	for s in _sheets:
		var vp: SubViewport = SubViewport.new()
		vp.size = Vector2i(s["sheet"].size_px)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.add_child(s["sheet"])
		root.add_child(vp)
		s["vp"] = vp


## Лист героя: позы × направления, до V4 и после.
func _sheet_facing() -> Dictionary:
	var sh: Sheet = Sheet.new()
	var cw: float = 150.0
	var x0: float = 230.0
	var sc: float = 6.0
	sh.size_px = Vector2(x0 + cw * SHEET_POSES.size() + 10.0, 1040.0)
	for c in SHEET_POSES.size():
		sh.labels.append([Vector2(x0 + cw * c + 40.0, 40.0), SHEET_POSES[c][0], 22, Sheet.INK])
	var y: float = 60.0
	for legacy in [true, false]:
		sh.labels.append([Vector2(16.0, y + 34.0), "ДО (main): красный герой" if legacy
				else "ПОСЛЕ: скафандр (V4)", 26, Sheet.BAD if legacy else Sheet.GOOD])
		y += 50.0
		for facing in [1, -1]:
			sh.labels.append([Vector2(16.0, y + 110.0), "вправо" if facing > 0 else "влево", 22, Sheet.INK])
			for c in SHEET_POSES.size():
				var p: Array = SHEET_POSES[c]
				var lay: Dictionary
				if legacy:
					lay = Legacy.layout(facing, p[1], p[3], float(p[2]) * 168.0)
				else:
					lay = Avatar.layout(0, facing, p[1], p[3], p[2], p[4], p[5])
				var it: Dictionary = {"pos": Vector2(x0 + cw * c + cw * 0.5, y + 130.0), "scale": sc,
						"lay": lay, "look": 0, "legacy": legacy,
						"state": {"breath": p[3], "flash": p[6]}}
				if p[5]:
					it["pick"] = Vector2(0.0, -6.0) if legacy else (lay["glove"] as Rect2).get_center()
					it["cell"] = Vector2(22.0 * facing, 8.0)
				sh.items.append(it)
			y += 210.0
	return {"sheet": sh, "file": "player_facing.png", "groups": {}}


## Лист вариантов: 16 цветов, 4 шлема, 4 аксессуара, 4 ранца, двойник, «Случайно».
func _sheet_variants() -> Dictionary:
	var sh: Sheet = Sheet.new()
	var cw: float = 100.0
	var ch: float = 150.0
	var sc: float = 4.0
	var x0: float = 20.0
	sh.size_px = Vector2(x0 * 2.0 + cw * 16.0, 40.0 + (ch + 40.0) * 4.0)
	var groups: Dictionary = {"цвет": [], "шлем": [], "аксессуар": [], "ранец": [], "случайные": []}
	var rows: Array = []
	var row0: Array = []
	for i in 16:
		row0.append(["цвет", Profile.Look.pack(PackedInt32Array([i, 0, 0, 0])), 1, {},
				Avatar.variant_name(0, i)])
	rows.append([["Цвет скафандра — 16 (палитра концепта A)"], row0])
	var row1: Array = []
	var hc: Array = [0, 3, 4, 1]
	for h in 4:
		row1.append(["шлем", Profile.Look.pack(PackedInt32Array([hc[h], h, 0, 0])), 1, {},
				Avatar.variant_name(1, h)])
	var ac: Array = [5, 2, 7, 8]
	for a in 4:
		row1.append(["аксессуар", Profile.Look.pack(PackedInt32Array([ac[a], 0, a, 0])), 1, {},
				Avatar.variant_name(2, a)])
	rows.append([["Шлем / визор — 4", "Аксессуар — 4"], row1])
	var row2: Array = []
	var pc: Array = [9, 6, 10, 13]
	for k in 4:
		row2.append(["ранец", Profile.Look.pack(PackedInt32Array([pc[k], 0, 0, k])), 1, {},
				Avatar.variant_name(3, k)])
	var dl: int = Profile.Look.pack(PackedInt32Array([3, 1, 3, 2]))
	row2.append(["", dl, 1, {}, "герой"])
	row2.append(["", dl, -1, {"impostor": true, "lit": true}, "двойник"])
	row2.append(["", dl, -1, {"impostor": true, "lit": false, "tint": Color(0.6, 0.85, 1.0),
			"tint_k": 0.55}, "оглушён"])
	rows.append([["Рюкзак / баллоны — 4", "Двойник — тем же Avatar с видом героя"], row2])
	var row3: Array = []
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 97
	for i in 16:
		row3.append(["случайные", Avatar.random_look(rng), -1 if i % 2 == 1 else 1, {}, ""])
	rows.append([["«Случайно» — 16 видов"], row3])
	var y: float = 10.0
	for row in rows:
		for t in (row[0] as Array).size():
			sh.labels.append([Vector2(x0 + cw * 4.0 * t, y + 26.0), row[0][t], 22, Sheet.INK])
		y += 40.0
		for c in (row[1] as Array).size():
			var cell: Array = row[1][c]
			var pos: Vector2 = Vector2(x0 + cw * c + cw * 0.5, y + 86.0)
			var st: Dictionary = (cell[3] as Dictionary).duplicate()
			st["breath"] = 0.0
			sh.items.append({"pos": pos, "scale": sc, "look": cell[1], "state": st,
					"lay": Avatar.layout(cell[1], cell[2], 0.0, 0.0, 0.0, false, false)})
			sh.labels.append([Vector2(pos.x - cw * 0.5, y + ch - 2.0), cell[4], 13, Sheet.DIM, cw])
			if String(cell[0]) != "":
				(groups[cell[0]] as Array).append(Rect2i(Vector2i(pos) - Vector2i(48, 84), Vector2i(96, 132)))
		y += ch
	return {"sheet": sh, "file": "avatar_variants.png", "groups": groups}


func _sheets_finish() -> void:
	await RenderingServer.frame_post_draw
	for s in _sheets:
		var img: Image = (s["vp"] as SubViewport).get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		var path: String = ProjectSettings.globalize_path(_sheets_dir.path_join(s["file"]))
		var err: Error = img.save_png(path)
		print("ЛИСТ: %s (%dx%d) %s" % [path, img.get_width(), img.get_height(), error_string(err)])
		_ok("лист %s сохранён" % s["file"], err == OK)
		# Каждый вариант рисуется (в клетке есть фигура) и отличается от соседей по части.
		var groups: Dictionary = s["groups"]
		for g in groups:
			var empty: int = 0
			var seen: Dictionary = {}
			for r: Rect2i in groups[g]:
				var crop: Image = img.get_region(r)
				if _ink(crop) < 150:
					empty += 1
				seen[crop.get_data()] = true
			var n: int = (groups[g] as Array).size()
			# «Случайно» может выпасть дважды — там только «рисуется».
			var differ: bool = g == "случайные" or seen.size() == n
			_ok("варианты «%s» рисуются%s" % [g, "" if g == "случайные" else " и различаются"],
					empty == 0 and differ, "клеток %d, пустых %d, разных %d" % [n, empty, seen.size()])
		(s["vp"] as SubViewport).queue_free()
	_sheets.clear()
	_step = 6


## Сколько пикселей клетки (через один) отличаются от фона листа.
func _ink(img: Image) -> int:
	var n: int = 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c: Color = img.get_pixel(x, y)
			if absf(c.r - Sheet.BG.r) + absf(c.g - Sheet.BG.g) + absf(c.b - Sheet.BG.b) > 0.06:
				n += 1
	return n
