extends RefCounted
## Значки вражды с соседом-ботом (docs/adr/0034-neighbor-rivalry.md, #1516). Лежат в книге двора
## (NeighborFair, поле marks), остаются после мира и новой вражды, очков и рыбок не дают. Журнал
## показывает полученные одной строкой, а следующий — только пока вражда идёт.

const CATCH: int = 1    ## поймал лазутчика — всё равно как
const LIGHT: int = 2    ## лазутчика поймал замок, который захлопнулся сам (FairSpy)
const PAWS: int = 4     ## удачная вылазка к самому хитрому замку (FairHeist)
const TOY: int = 8      ## рыбок у соседа снял заводной котик (FairHeist.toy)
const ALL: int = CATCH | LIGHT | PAWS | TOY

const ORDER: Array[int] = [CATCH, LIGHT, TOY, PAWS]
# i18n: таблица
const NAMES := {
	CATCH: "Ловец лазутчиков",
	LIGHT: "Световой капкан",
	PAWS: "Тихие лапы",
	TOY: "Железные лапы",
}
# i18n: таблица
const HOW := {
	CATCH: "поймай лазутчика соседа",
	LIGHT: "пусть лазутчика поймает замок, который захлопнулся сам",
	PAWS: "обчисти копилку, где на замке пять крючков",
	TOY: "пусть рыбок у соседа снимет заводной котик",
}


## Хост: выдать значок двору y. Второй раз — молча.
static func give(y: Dictionary, mark: int) -> void:
	var has: int = int(y.get("marks", 0))
	if has & mark:
		return
	y["marks"] = has | mark
	Game.fair._dirty = true
	Game.fair._notify(y["id"], Tr.pack("Новый значок: %s!", [Tr.word(NAMES[mark])]))


## Строки журнала: что получено и, во вражде, что можно получить следующим.
static func lines(me: Dictionary, feud: bool) -> PackedStringArray:
	var out: PackedStringArray = []
	var has: int = int(me.get("marks", 0))
	var got: PackedStringArray = []
	var next: int = 0
	for mark in ORDER:
		if has & mark:
			got.append(Tr.s(NAMES[mark]))
		elif next == 0:
			next = mark
	if not got.is_empty():
		out.append(Tr.s("Значки вражды · %s.") % ", ".join(got))
	if feud and next != 0:
		out.append(Tr.s("Ещё можно открыть: %s") % ("%s — %s" % [Tr.s(NAMES[next]), Tr.s(HOW[next])]))
	return out
