class_name Creative
extends CreativeSlots
## Мастерская — режим «креатив» (docs/adr/0011-workshop.md, этап М1). Владелец, 09.12.2026:
## «режим креатив, чтобы игрок мог создавать свою карту сам и проверял схемы — разные, как
## они работают». В мастерской всё есть и ничего не грозит:
##   * в окне рюкзака вместо рецептов — каталог: каждая вещь игры, тап — стопка в рюкзак;
##   * ночи без теней, мобов нет, усталости и урона нет (WorldPack.peaceful, Player.damage);
##   * рыбки и навыки профиля не меняются: рыбок не дают и не берут, навыки не учат;
##   * свои сохранения — названные слоты «Мастерская 1…3».
## С этапа М5 мастерская открывается редактором карты (MapEditor): котика на карте нет,
## блоки — из палитры (EditorPalette); прежний режим с котиком — «пройтись котиком».
## Флаг режима — Game.creative (живёт в сохранении). Здесь — каталог, слова, игра на карте
## (play_map) и возврат из неё в редактор (back_to_editor). Слоты, холсты и номер мира — в
## основе, CreativeSlots: их спрашивает меню, пока самой игры ещё нет.

## Один тап по строке каталога кладёт в рюкзак целую стопку, но не больше стольких.
const BATCH: int = 99
## Служебные вещи: в каталог не идут.
const HIDDEN: Array[int] = [IDs.I.LOOT_BAG]
## Что герой слышит при входе в мастерскую. Строки короткие (не длиннее HUD.NOTE_LONG): лента
## показывает их разом, без «…» и без очереди на разворот. Третья и четвёртая — про полёт и
## часы: на мониторе это клавиши, на телефоне — кнопки (intro()).
# i18n: таблица — строки ленты: переводит Game.notify
const INTRO: Array[String] = [
	"Мастерская: всё есть и ничего не грозит.",
	"Открой рюкзак: там все вещи игры, бери даром.",
]
# i18n: таблица — строки ленты: переводит Game.notify
const INTRO_KEYS: Array[String] = [
	"Прыжок дважды — полёт: W и S — вверх и вниз.",
	"T — время суток: утро, день, ночь.",
]
## На телефоне строка ленты короче (кегль крупнее): не длиннее 30 знаков.
# i18n: таблица — строки ленты: переводит Game.notify
const INTRO_TOUCH: Array[String] = [
	"Кнопка «полёт» — летать.",
	"Кнопка «время» — день и ночь.",
]


## Строки при входе в мастерскую — для монитора или для телефона.
static func intro(touch: bool) -> Array[String]:
	var out: Array[String] = INTRO.duplicate()
	out.append_array(INTRO_TOUCH if touch else INTRO_KEYS)
	return out


## Редактор карты (этап М5): что слышит игрок, когда мастерская открылась редактором.
# i18n: таблица — строки ленты: переводит Game.notify
const EDITOR_INTRO: Array[String] = [
	"Редактор карты: выбери блок слева и рисуй.",
	"Колесо — масштаб, W A S D — камера.",
	"«Играть» — обычная игра на этой карте.",
]
# i18n: таблица — строки ленты: переводит Game.notify
const EDITOR_INTRO_TOUCH: Array[String] = [
	"Редактор карты: выбери блок и рисуй.",
	"Два пальца — двигать и масштаб.",
	"«Играть» — обычная игра на карте.",
]
## Что слышит игрок, когда на карте началась обычная игра.
# i18n: таблица — строки ленты: переводит Game.notify
const PLAY_INTRO: Array[String] = [
	"Обычная игра на твоей карте: рюкзак стартовый.",
	"Esc — пауза: там кнопка «В редактор».",
	"Сохрани игру (F5) — она останется в «Загрузить».",
]
# i18n: таблица — строки ленты: переводит Game.notify
const PLAY_INTRO_TOUCH: Array[String] = [
	"Обычная игра на твоей карте.",
	"«меню» — там «В редактор».",
	"Сохрани игру — останется в «Загрузить».",
]


static func editor_intro(touch: bool) -> Array[String]:
	return EDITOR_INTRO_TOUCH if touch else EDITOR_INTRO


## Где мастерская (#1523): край и номер мира — строка ленты при входе в редактор. Тот же номер
## в том же краю — тот же мир: его можно повторить или сказать другу.
static func world_line() -> String:
	return Tr.f("Край: {krai} · мир № {n}", {"krai": Tr.s(Biomes.name_of(World.biome)), "n": World.world_seed})


static func play_intro(touch: bool) -> Array[String]:
	return PLAY_INTRO_TOUCH if touch else PLAY_INTRO


## Кнопка времени (этап М2), её положения: часы идут сами или стоят на утре, дне, ночи.
## CLOCK_TIMES — время суток (доля цикла), на которое встают часы; у «идёт само» его нет.
const CLOCK_RUN: int = 0
const CLOCK_MORNING: int = 1
const CLOCK_DAY: int = 2
const CLOCK_NIGHT: int = 3
const CLOCK_TIMES: Array[float] = [-1.0, 0.10, 0.42, 0.85]
const CLOCK_NAMES: Array[String] = ["идёт само", "утро", "день", "ночь"]   # i18n: таблица


## Название карты, в которую превращается мастерская («Играть на этой карте»): название
## сохранения — на языке игрока, как имя файла.
const MAP_TITLE: String = "Моя карта"   # i18n: таблица
const MAP_TITLES_MAX: int = 99


## Файл мира холста (текст JSON для WorldPack.apply_text). "" — обычный мир. biome — край новой
## мастерской (#1523): ровная площадка Снега — снежная.
static func canvas_text(canvas: String, biome: String = Biomes.MEADOW) -> String:
	if canvas != "flat":
		return ""
	return JSON.stringify({
		"format": WorldPack.FORMAT, "id": "canvas_flat", "title": Tr.s("Ровная площадка"), "author": Tr.s("Мастерская"),
		"description": Tr.s("Холст мастерской: ровная земля без холмов, пещер и руды."),
		"world": {"biome": biome if Biomes.is_known(biome) else Biomes.MEADOW, "height": 44, "hills": 0.0, "caves": 0.0,
			"tunnels": 0, "lava": 0.0,
			"trees": 0.0, "lakes": 0.0,
			"ores": {"coal": 0.0, "copper": 0.0, "iron": 0.0, "crystal": 0.0, "scrap": 0.0, "sulfur": 0.0},
			"plants": {"density": 0.0}},
	})


## Край, в котором начинается мир по сессии меню: новая мастерская — выбранный край; мир из
## файла, глава и обычная игра — "" (край придёт из файла или останется Мурградом).
static func start_biome(session: Dictionary) -> String:
	if int(session.get("creative", 0)) <= 0 or session.has("load"):
		return ""
	var b: String = String(session.get("biome", ""))
	return b if Biomes.is_known(b) and b != Biomes.MEADOW else ""


## Свободное название для карты из мастерской: «Моя карта», «Моя карта 2», …
static func free_map_title() -> String:
	for n in range(1, MAP_TITLES_MAX + 1):
		var t: String = Tr.s(MAP_TITLE) if n == 1 else "%s %d" % [Tr.s(MAP_TITLE), n]
		if not Save.exists(Save.title_slot(t)):
			return t
	return ""


## «Играть на этой карте» (этап М4). Мастерская записана и остаётся как была, а игра
## продолжается в её копии — обычной игрой в своём названном сохранении «Моя карта»:
## постройки на месте, смена первая, рассвет, рюкзак стартовый (вещи из мастерской в игру
## не вынести). Так карту и зовут друзей: «Создать игру → Из сохранения…».
## Возвращает название нового сохранения; "" — не вышло (почему — Save.last_error).
static func play_map(p: Player, scene: Node) -> String:
	if not Game.creative or Net.is_online() or p == null or not is_instance_valid(p):
		Save.last_error = Tr.s("это не мастерская")
		return ""
	if not Save.save_game(Save.slot):
		return ""
	var from_slot: String = Save.slot
	var from_title: String = Save.title
	var title: String = free_map_title()
	if title == "":
		Save.last_error = Tr.s("слишком много карт с названием «%s» — удали лишние в «Загрузить»") % Tr.s(MAP_TITLE)
		return ""
	if not Save.save_as(title):
		return ""
	p.set_flying(false)
	for i in p.inv.slots.size():
		p.inv.slots[i] = ItemStack.new()
	p.inv.selected = 0
	Game.creative = false   # часы пошли, опасности вернулись, рюкзак — по навыкам
	Game.handmade = true    # карта нарисована руками: номер мира её не повторит (ADR-023)
	Game.day_number = 1
	Game.nights_survived = 0
	Game.wave = 0
	Game.time_of_day = Balance.START_TIME
	Threat.reset()
	if scene != null and scene.has_method("give_starter_kit"):
		scene.give_starter_kit(p)
	p.hp = p.max_hp()
	p.inv.changed.emit()
	if not Save.save_game(Save.slot):
		return ""
	# Откуда пришли: из этой игры можно вернуться в редактор (back_to_editor).
	origin_slot = from_slot
	origin_title = from_title
	play_slot = Save.slot
	play_writes = Save.writes
	return title


# ------------------------------------------------------------------ ИГРА НА КАРТЕ И НАЗАД (этап М5)
## Редактор карты и игра на ней — один круг: нарисовал, «Играть», увидел, что не так,
## «Вернуться в редактор», поправил. Чтобы круг не оставлял по сохранению на каждую пробу,
## игра на карте — проба, пока её ни разу не записали (F5, пауза, рассвет): вернулся в
## редактор — её нет. Записанная игра остаётся в «Загрузить» как «Моя карта».

## Мастерская, из которой началась игра на карте в этом запуске: слот и название ("" — нет).
static var origin_slot: String = ""
static var origin_title: String = ""
## Сохранение этой игры и счёт записей (Save.writes) сразу после её начала.
static var play_slot: String = ""
static var play_writes: int = -1


## Идёт игра на карте из мастерской, и мастерская на месте: можно вернуться в редактор.
static func can_return() -> bool:
	return origin_slot != "" and not Game.creative and not Net.is_online() and Save.slot == play_slot \
			and Save.exists(origin_slot)


## Эту игру ещё ни разу не записали: вернёшься в редактор — и её не останется.
static func is_trial() -> bool:
	return can_return() and Save.writes == play_writes


## «Вернуться в редактор»: записанная игра сохраняется и остаётся в «Загрузить», проба
## стирается; на экране снова мастерская — такой, какой была перед «Играть». false — не
## вышло (почему — Save.last_error), игра идёт дальше.
static func back_to_editor() -> bool:
	if not can_return():
		Save.last_error = Tr.s("эта игра началась не из мастерской")
		return false
	var trial: bool = is_trial()
	var game_slot: String = play_slot
	if not trial and Save.save_blocker() == "" and not Save.save_game(game_slot):
		return false
	var title0: String = Save.title
	Save.slot = origin_slot
	if not Save.load_game(origin_slot):
		Save.slot = game_slot
		Save.title = title0
		return false
	Save.title = origin_title
	if trial:
		Save.delete_world(game_slot)
	origin_slot = ""
	origin_title = ""
	play_slot = ""
	play_writes = -1
	return true


## Вещь есть в каталоге: настоящая, не снятая, не прокатная и не служебная.
static func listed(id: int) -> bool:
	return id != IDs.I.NONE and DB.item_defs.has(id) and not DB.item_legacy(id) and not Balance.rented(id) \
			and not HIDDEN.has(id)


## Сколько штук вещи id кладёт один тап.
static func batch(id: int) -> int:
	return clampi(DB.item_max_stack(id), 1, BATCH)


## Строка каталога — в том же виде, что рецепт без входов: окно рюкзака рисует и «делает» её
## как рецепт. cat — раздел списка (CraftCats); free — это каталог, а не рецепт.
static func row(id: int) -> Dictionary:
	return {"out": id, "amount": batch(id), "in": {}, "station": "hand", "time": 0.0, "name": "", "reveal": "",
			"free": true, "cat": CraftCats.of(id) if CraftCats.known(id) else CraftCats.RAW}


## Каталог мастерской: сначала всё, что делают лапками, в порядке рецептов (так же идут
## разделы), потом сырьё и находки — по номеру предмета.
static func catalog() -> Array:
	var out: Array = []
	var taken: Dictionary = {}
	for r in DB.recipes_for("hand"):
		var id: int = int(r["out"])
		if listed(id) and not taken.has(id):
			taken[id] = true
			out.append(row(id))
	var rest: Array = DB.item_defs.keys()
	rest.sort()
	for id in rest:
		if listed(int(id)) and not taken.has(int(id)):
			out.append(row(int(id)))
	return out
