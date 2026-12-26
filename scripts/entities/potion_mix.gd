class_name PotionMix
extends RefCounted
## Смесь двух зелий (ADR-029 § 24): тело одного превращения, голова другого — «тирекспингвин».
##
## Вид превращения — число 1…8, порядок Brew.FLASK_POTIONS: мышка, саламандра, пингвин, крот, улитка,
## мячик, белка, ящерица. Тело двигает героя как обычно (Player: mouse_t, penguin_t…), голова
## (Player.mix_head) добавляет один подарок. Песок в смеси — не ящерка, а тирекс: так смешнее.

const MOUSE: int = 1
const FIRE: int = 2
const ICE: int = 3
const MOLE: int = 4
const SNAIL: int = 5
const BALL: int = 6
const SQUIRREL: int = 7
const TREX: int = 8
const COUNT: int = 8

## Первая половина имени смеси — голова, вторая — тело (_body). Вместе — одно слово: «мышкопингвин».
## В переводе артикль и дефис — у головы: «a mouse-» + «penguin».
const HEADS: Array = ["", "мышко", "саламандро", "пингвино", "крото", "улитко", "мячико", "белко", "тирекс"]   # i18n: таблица
## Что даёт голова.
# i18n: таблица
const GIFTS: Array = ["", "Тени тебя не замечают.", "Лава тебя не жжёт.", "Под водой воздух не кончается.",
		"Чуешь руду сквозь камень.", "Падаешь мягко.", "Прыгаешь выше.", "Видишь шишки и грибы издалека.",
		"Чуешь кости, а от рыка тени бегут!"]

## То же, когда голова ещё и чихает на Q (§ 27). С телом тирекса она рычит — тогда слова из GIFTS.
# i18n: таблица
const SNEEZE_GIFTS: Dictionary = {FIRE: "Лава тебя не жжёт, а чих поджигает фитили!",
		ICE: "Под водой воздух не кончается, а чих морозит воду!"}

## Из чего делают «Расколдунчик» (рецепты с reveal "cure", в этом же порядке): что есть в земле
## любого края. Какой из них нужен, решает Player._pick_cure — то, что лежит рядом с героем.
const CURES: Array = [IDs.I.CLAY, IDs.I.STONE, IDs.I.SAND, IDs.I.SNOW]

## Форма героя в пакетах сети (Player.FORM_*) → вид тела. Формы «без срока» головы не носят.
const FORM_BODIES: Dictionary = {1: MOUSE, 3: FIRE, 5: ICE, 7: MOLE, 8: SNAIL, 9: BALL, 10: TREX, 12: SQUIRREL}


## Вид превращения от зелья potion (0 — такого нет).
static func kind_of(potion: int) -> int:
	return Brew.FLASK_POTIONS.find(potion) + 1


## Что даёт голова head, если у смеси голос voice (Player.mix_voice).
static func gift(head: int, voice: int) -> String:
	return String(SNEEZE_GIFTS[head]) if voice == head and SNEEZE_GIFTS.has(head) else String(GIFTS[head])


## Зелье вида kind.
static func potion_of(kind: int) -> int:
	return int(Brew.FLASK_POTIONS[clampi(kind, 1, COUNT) - 1])


## Во что может превратиться герой с телом body и головой head (0 — головы нет) от зелья kind:
## [[тело, голова], …]. Пусто — это же зелье на нём уже действует. Одно зелье достаётся телу или
## голове; третье меняет одну половину, а знакомое меняет половины местами.
static func ways(body: int, head: int, kind: int) -> Array:
	if body == 0 or kind == 0:
		return []
	if head == 0:
		return [] if kind == body else [[body, kind], [kind, body]]
	if kind == body or kind == head:
		return [[head, body]]
	return [[body, kind], [kind, head]]


## Голова в байте формы (NetCodec.FORM_HEAD_MASK, три бита): 1…7 — на сколько видов она дальше
## тела по кругу, 0 — головы нет. Голова с телом не совпадает никогда — поэтому трёх бит хватает.
static func head_code(body: int, head: int) -> int:
	return 0 if head == 0 or body == 0 else posmod(head - body, COUNT)


static func head_of(body: int, code: int) -> int:
	return 0 if code == 0 or body == 0 else posmod(body - 1 + code, COUNT) + 1


## Имя смеси для _notify: переводит получатель.
static func name_pack(body: int, head: int) -> String:
	return Tr.join([Tr.word(String(HEADS[head])), _body(body)], "")


## То же — сразу на языке игрока (плашка HUD).
static func name_here(body: int, head: int) -> String:
	return Tr.shown(name_pack(body, head))


## Тело — вторая половина имени. Свой контекст перевода: в «ты пингвин» у слова в других языках
## артикль («a penguin»), а в «тирекспингвине» его быть не должно.
static func _body(kind: int) -> String:
	match kind:
		MOUSE:
			return Tr.pack("мышка", [], "смесь")
		FIRE:
			return Tr.pack("саламандра", [], "смесь")
		ICE:
			return Tr.pack("пингвин", [], "смесь")
		MOLE:
			return Tr.pack("крот", [], "смесь")
		SNAIL:
			return Tr.pack("улитка", [], "смесь")
		BALL:
			return Tr.pack("мячик", [], "смесь")
		SQUIRREL:
			return Tr.pack("белка", [], "смесь")
		TREX:
			return Tr.pack("тирекс", [], "смесь")
	return ""
