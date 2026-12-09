class_name Creative
extends RefCounted
## Мастерская — режим «креатив» (docs/adr/0011-workshop.md, этап М1). Владелец, 09.12.2026:
## «режим креатив, чтобы игрок мог создавать свою карту сам и проверял схемы — разные, как
## они работают». В мастерской всё есть и ничего не грозит:
##   * в окне рюкзака вместо рецептов — каталог: каждая вещь игры, тап — стопка в рюкзак;
##   * ночи без теней, мобов нет, усталости и урона нет (WorldPack.peaceful, Player.damage);
##   * рыбки и навыки профиля не меняются: рыбок не дают и не берут, навыки не учат;
##   * свои сохранения — названные слоты «Мастерская 1…3».
## Флаг режима — Game.creative (живёт в сохранении). Здесь — слоты, каталог и слова.

## Сколько мастерских в меню.
const SLOTS: int = 3
## Один тап по строке каталога кладёт в рюкзак целую стопку, но не больше стольких.
const BATCH: int = 99
## Служебные вещи: в каталог не идут.
const HIDDEN: Array[int] = [IDs.I.LOOT_BAG]
## Что герой слышит при входе в мастерскую. Строки короткие (не длиннее HUD.NOTE_LONG): лента
## показывает их разом, без «…» и без очереди на разворот. Третья и четвёртая — про полёт и
## часы: на мониторе это клавиши, на телефоне — кнопки (intro()).
const INTRO: Array[String] = [
	"Мастерская: всё есть и ничего не грозит.",
	"Открой рюкзак: там все вещи игры, бери даром.",
]
const INTRO_KEYS: Array[String] = [
	"Прыжок дважды — полёт: W и S — вверх и вниз.",
	"T — время суток: утро, день, ночь.",
]
## На телефоне строка ленты короче (кегль крупнее): не длиннее 30 знаков.
const INTRO_TOUCH: Array[String] = [
	"Кнопка «полёт» — летать.",
	"Кнопка «время» — день и ночь.",
]


## Строки при входе в мастерскую — для монитора или для телефона.
static func intro(touch: bool) -> Array[String]:
	var out: Array[String] = INTRO.duplicate()
	out.append_array(INTRO_TOUCH if touch else INTRO_KEYS)
	return out


## Кнопка времени (этап М2), её положения: часы идут сами или стоят на утре, дне, ночи.
## CLOCK_TIMES — время суток (доля цикла), на которое встают часы; у «идёт само» его нет.
const CLOCK_RUN: int = 0
const CLOCK_MORNING: int = 1
const CLOCK_DAY: int = 2
const CLOCK_NIGHT: int = 3
const CLOCK_TIMES: Array[float] = [-1.0, 0.10, 0.42, 0.85]
const CLOCK_NAMES: Array[String] = ["идёт само", "утро", "день", "ночь"]


## Название мастерской k (1…SLOTS) — оно же название сохранения.
static func title(k: int) -> String:
	return "Мастерская %d" % clampi(k, 1, SLOTS)


## Слот сохранения мастерской k: названный, как у «Сохранить как…».
static func slot(k: int) -> String:
	return Save.title_slot(title(k))


## Сессия новой мастерской k для main.gd (формат Net.session).
static func session(k: int) -> Dictionary:
	return {"mode": "single", "seed": -1, "hardcore": false, "creative": clampi(k, 1, SLOTS)}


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
