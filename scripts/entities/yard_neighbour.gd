class_name YardNeighbour
extends Node2D
## Пушок-сосед (ADR-012, этап Д3б, docs/home-yard.md): дремлет на крыльце домика на ветке
## Большого дерева. Первое задание в игре — от котика, а не от экрана: «угости яблочком».
## Угостили — спасибо, рыбки и дорога в Мурград; дальше Пушок подсказывает занятия двора.
##
## Рисуется тем же Avatar, что герой и жители Мурграда. Дремлет и просыпается у каждого игрока
## своё: подошёл свой герой или позвонили в колокольчик (YardBell) — проснулся, отошли —
## задремал. Задание одно на мир: его считает хост (Game.neighbour_state, Game.neighbour_talk),
## клиенту оно приходит в пакете GLOBAL. Разговор — та же цель E, что у жителя (Player.ET_CAT,
## номер Village.NEIGHBOUR): по сети — команда InvOp.TALK.

## Габарит рисунка от лап: имя, метка и реплика над головой (OnScreen).
const REACH: Rect2 = Rect2(-150.0, -130.0, 300.0, 150.0)

## Ближе — Пушок просыпается и смотрит на героя, px.
const NOTICE: float = 72.0
## Отошли дальше — через столько секунд задремал снова.
const DOZE_AFTER: float = 6.0
## Сколько секунд висит облачко реплики и сколько символов в строке облачка.
const SAY_TIME: float = 8.0
const SAY_COLS: int = 26
## Имя — только вблизи (как у жителей).
const NAME_DIST: float = 64.0
## Пол крыльца разобрали или клетку заложили (#1471) — Пушок встаёт на ближайший пол по тому же
## столбцу, не дальше стольких клеток: не висит в воздухе и не сидит в стене. Место
## проверяется раз в PERCH_EVERY секунд.
const PERCH_REACH: int = 40
const PERCH_EVERY: float = 0.5

## Задание (Game.neighbour_state): ещё не знакомы, попросил яблочко, угостили.
enum St { ASLEEP, ASKED, DONE }

## Реплики. Ключи — переводит облачко и уведомление (Tr.shown); с подстановкой — Tr.pack.
# i18n: таблица
const HELLO: String = "Мур-р… Ой, проснулся! Я Пушок, твой сосед. Угостишь яблочком? Яблоня — внизу у лагеря, слева: потряси её [E]."
const WAIT: String = "Яблочко! Потряси яблоню у лагеря [E] — или загляни в сундук у меня в домике."   # i18n: таблица
const THANKS: String = "Ням! Вкуснотища! Держи рыбки за угощение. А теперь — в Мурград: %s Там Бабушка Мурлыка ждёт помощников!"   # i18n: таблица
const BELL_WAKE: String = "Мур? Кто звонит? А, это ты! Залезай ко мне на крыльцо по лиане!"   # i18n: таблица
## Куда идти в Мурград — подставляется в THANKS и в подсказку TIP_VILLAGE.
const WAY_LEFT: String = "налево, по табличкам «← Мурград»."   # i18n: таблица
const WAY_RIGHT: String = "направо, по табличкам «Мурград →»."   # i18n: таблица
const WAY_SKY_LEFT: String = "налево по табличкам, а там — на остров в небе, по лиане."   # i18n: таблица
const WAY_SKY_RIGHT: String = "направо по табличкам, а там — на остров в небе, по лиане."   # i18n: таблица
const WAY_DEEP_LEFT: String = "налево по табличкам, а там — глубоко под землю."   # i18n: таблица
const WAY_DEEP_RIGHT: String = "направо по табличкам, а там — глубоко под землю."   # i18n: таблица
const TIP_VILLAGE: String = "Мурград — %s"   # i18n: таблица
## Дерево разобрали почти целиком — Пушок не пропадает молча, а прощается; отстроили — вернулся
## (World._yard_cell_changed, #1471).
const GONE: String = "Пушок-сосед ушёл: от Большого дерева почти ничего не осталось. Отстрой дерево — и он вернётся."   # i18n: таблица
const BACK: String = "Пушок-сосед вернулся на Большое дерево!"   # i18n: таблица
## Подсказки после задания — по кругу: занятия двора (этап Д3а) и вид с макушки.
const TIPS: Array = [
	"В луже у лагеря плавает рыбка — подойди и лови лапкой [E]!",   # i18n: таблица
	"Видишь батут слева от лагеря? Держи прыжок — улетишь выше домика!",   # i18n: таблица
	"Залезь на макушку дерева — оттуда видно далеко, карта откроется сама.",   # i18n: таблица
	"В домике сундук с гостинцами — бери, это тебе!",   # i18n: таблица
]
## Ещё одна в тот же круг, когда у озера ждёт лапа (StarEcho, Glint).
const TIP_GLINT: String = "Увижу солнечного зайчика — лапы сами прыгают! А большая лапа в озере так умеет? Посвети лучом на воду рядом с ней!"   # i18n: таблица

## Номер для цели E и разговора (Player.ET_CAT, InvOp.TALK): Пушок — не житель Мурграда.
var index: int = Village.NEIGHBOUR
var look: int = 0
var facing: int = -1
var breath: float = 0.0
## Чары склянки зелья (ADR-029, § 25; null — он котик).
var spell: NpcSpell = null
## Не спит (у этого игрока): свой герой рядом или позвонили в колокольчик.
var awake: bool = false
var show_name: bool = false
var marker: String = ""
var say_text: String = ""
var say_t: float = 0.0
var _say_lines: PackedStringArray = PackedStringArray()
var _doze_t: float = 0.0
var _marker_t: float = 0.0
var _perch_t: float = 0.0


static func create(at: Vector2) -> YardNeighbour:
	var n: YardNeighbour = YardNeighbour.new()
	n.look = Village.npc_look(Village.NEIGHBOUR)
	n.position = at
	return n


func _ready() -> void:
	add_to_group("yard_neighbour")
	z_index = 4


func _process(delta: float) -> void:
	# Мир пересобрали — этот сосед уже не его.
	if World.yard_neighbour != self:
		queue_free()
		return
	# Крыльцо стоит, пока стоит дерево: в файле, записанном до двора, его нет — нет и соседа.
	visible = World.yard_stands()
	if not visible:
		return
	_perch_t -= delta
	if _perch_t <= 0.0:
		_perch_t = PERCH_EVERY
		position = HomeYard.stand_pos(perch_cell(HomeYard.at(World.beacon_cell, HomeYard.NEIGHBOUR_X,
				HomeYard.NEIGHBOUR_H)))
	breath += delta
	if say_t > 0.0:
		say_t = maxf(0.0, say_t - delta)
	var hero = UI.player
	var hp: Vector2 = hero.global_position if hero != null and is_instance_valid(hero) else Vector2.INF
	var near: bool = hp.is_finite() and hp.distance_to(global_position) < NOTICE
	if near:
		wake()
		facing = 1 if hp.x >= global_position.x else -1
	elif awake and say_t <= 0.0:
		_doze_t += delta
		if _doze_t >= DOZE_AFTER:
			awake = false
	show_name = near and hp.distance_to(global_position) < NAME_DIST
	_marker_t -= delta
	if _marker_t <= 0.0:
		_marker_t = 0.25
		marker = marker_for(hero.inv if hero != null and is_instance_valid(hero) else null)
	if OnScreen.sees(self, REACH):
		queue_redraw()


## Где стоять (#1471): на крыльце home, если клетка пуста и под ней пол. Пол разобрали —
## ближайшая такая клетка ниже по тому же столбцу, потом выше; клетку заложили — сначала выше.
static func perch_cell(home: Vector2i) -> Vector2i:
	if _can_stand(home):
		return home
	var first: int = -1 if World.is_solid_cell(home) else 1
	for dir in [first, -first]:
		for k in range(1, PERCH_REACH + 1):
			var c: Vector2i = home + Vector2i(0, k * int(dir))
			if _can_stand(c):
				return c
	return home


static func _can_stand(c: Vector2i) -> bool:
	return World.in_bounds(c.x, c.y) and World.in_bounds(c.x, c.y + 1) and not World.is_solid_cell(c) \
			and World.is_solid_cell(c + Vector2i(0, 1))


## Дерево перестало узнаваться (gone) или узналось снова (World._yard_cell_changed): строка
## тому, кто видит, — у каждого игрока своя.
func moved_out(gone: bool) -> void:
	Game.notify(GONE if gone else BACK, Color(1.0, 0.92, 0.75))


## Проснуться (герой рядом, колокольчик): заново отсчитывать дрёму.
func wake() -> void:
	awake = true
	_doze_t = 0.0


## Метка над головой: «!» — есть задание, «?» — яблоко в рюкзаке, можно угощать; после
## задания — без метки.
static func marker_for(inv) -> String:
	match Game.neighbour_state:
		St.ASLEEP:
			return "!"
		St.ASKED:
			return "?" if inv != null and int(inv.count_of(IDs.I.APPLE)) > 0 else "!"
	return ""


## Реплика облачком над головой. Реплика — ключ или Tr.pack (Game.neighbour_talk): переводит
## облачко. Слова клавиш — как в ленте: на телефоне их нет.
func say(text: String) -> void:
	wake()
	text = HUD.device_words(Tr.shown(text))
	say_text = text
	say_t = SAY_TIME
	_say_lines = SpeechBubble.wrap(text, SAY_COLS)


## Дорога в Мурград словами — Tr.pack: переведёт тот, кто прочтёт. Налево или направо от
## лагеря, а спрятанный Мурград — в небе или под землёй (World.village_mode).
static func way_pack() -> String:
	var left: bool = World.village_cell.x >= 0 and World.village_cell.x < World.beacon_cell.x
	var way: String = WAY_LEFT if left else WAY_RIGHT
	match World.village_mode:
		World.V_SKY:
			way = WAY_SKY_LEFT if left else WAY_SKY_RIGHT
		World.V_DEEP:
			way = WAY_DEEP_LEFT if left else WAY_DEEP_RIGHT
	return Tr.word(way)


func _draw() -> void:
	# Дремлет — сидит, глаза закрыты, над головой «z Z». Проснулся — стоит и смотрит на героя.
	var lay: Dictionary = Avatar.layout(look, facing, 0.0, breath, 0.0, false, false,
			Avatar.POSE_STAND if awake else Avatar.POSE_SIT)
	if spell == null:   # заколдованного рисует NpcSpell
		Avatar.draw(self, lay, look, {"breath": breath, "outfit": BiomeStyle.outfit(World.biome)})
		if not awake:
			_draw_closed_eyes(lay)
	if Game.rivalry_available() and Game.yard_truce.enrolled and Game.neighbour_state == St.DONE:
		_draw_practice_sign()
	var font: Font = ThemeDB.fallback_font
	var top: float = -26.0
	if show_name:
		var nm: String = Village.shown_name(Village.NEIGHBOUR)
		var w: float = font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 7).x
		draw_rect(Rect2(-w * 0.5 - 2.0, top - 7.0, w + 4.0, 9.0), Color(0.13, 0.10, 0.13, 0.75))
		draw_string(font, Vector2(-w * 0.5, top), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(1.0, 0.95, 0.8))
		top -= 10.0
	if not awake:
		_draw_zzz(Vector2(6.0, top + 2.0))
	if marker != "" and say_t <= 0.0:
		var mc: Color = Color("#8CF08C") if marker == "?" else Color("#FFE27A")
		var bob: float = roundf(sin(breath * 3.0))
		var mw: float = font.get_string_size(marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var mp: Vector2 = Vector2(-mw * 0.5, top - (8.0 if not awake else 0.0) + bob)
		for o in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
			draw_string(font, mp + o, marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.13, 0.10, 0.13))
		draw_string(font, mp, marker, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, mc)
	if say_t > 0.0:
		SpeechBubble.draw(self, _say_lines, top - 2.0, clampf(say_t / SpeechBubble.FADE, 0.0, 1.0),
				(SAY_TIME - say_t) / SpeechBubble.GROW)


## Учебный реквизит не является блоком и не попадает в добычу.
func _draw_practice_sign() -> void:
	var upset: bool = Game.yard_truce.upset
	var face: Rect2 = Rect2(14.0, -13.0, 16.0, 8.0)
	draw_rect(Rect2(21.0, -10.0, 2.0, 10.0), Color("#947153"))
	draw_rect(face, Color("#b17860") if upset else Color("#687f65"))
	draw_rect(face, Color("#4b382d"), false)
	var font: Font = ThemeDB.fallback_font
	draw_string(font, Vector2(18.0, -6.0), "…" if upset else "↔", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 8, Color("#fff0cc"))


## Глазки закрыты: шерсть поверх глаза и тёмная чёрточка (как у спящего героя).
func _draw_closed_eyes(lay: Dictionary) -> void:
	if not Avatar.is_cat(look):
		return
	var coat: Color = Avatar.cat_coat(look)["base"]
	for key in ["eye_b", "eye_f"]:
		var e: Rect2 = lay.get(key, Rect2())
		if e.size == Vector2.ZERO:
			continue
		draw_rect(e, coat)
		draw_rect(Rect2(e.position.x, e.end.y - 1.0, e.size.x, 1.0), Color("#2A1E24"))


## «z Z» над спящим — белые пиксельные буквы, плывут вверх.
func _draw_zzz(at: Vector2) -> void:
	var t: float = fmod(breath * 0.5, 2.0)
	var c: Color = Color(0.88, 0.92, 1.0, 1.0)
	_z_glyph((at + Vector2(0.0, -t * 4.0)).round(), 4.0, c)
	_z_glyph((at + Vector2(6.0, -9.0 - t * 4.0)).round(), 5.0, Color(c, 1.0 - t * 0.35))


func _z_glyph(p: Vector2, s: float, c: Color) -> void:
	draw_rect(Rect2(p, Vector2(s, 1.0)), c)
	for k in range(1, int(s) - 1):
		draw_rect(Rect2(p + Vector2(s - 1.0 - float(k), float(k)), Vector2(1.0, 1.0)), c)
	draw_rect(Rect2(p + Vector2(0.0, s - 1.0), Vector2(s, 1.0)), c)
