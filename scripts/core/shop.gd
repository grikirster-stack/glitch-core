class_name Shop
extends RefCounted
## Котячья лавка (хотелка детей: «получать монетки и менять скин, добавлять
## уникальность»). Монетки — **рыбки**: ими платят жители Мурграда за задания,
## их дают сбитые птицы, рассеянные фантомы, пережитые ночи и звёзды глав.
## Рыбки и купленное живут в профиле (не в мире): переходят из забега в забег.
##
## Платные — только варианты котика: часть окрасов, головы с кисточками и
## вислоушки, одёжка и плащ. Оба рисунка ребёнка (Пятныш и Зелёнчик с усиками)
## и скафандр — бесплатно. Купленное — в профиле [shop] owned ("часть:индекс").

## Цена варианта котика: часть → [цена индекса 0, 1, …]. 0 — бесплатно.
const PRICES: Dictionary = {
	0: [0, 0, 0, 0, 0, 10, 15, 20, 10, 25, 20, 20, 40, 25, 15, 60],   # окрасы
	1: [0, 0, 0, 0, 0, 0, 20, 20],                                    # головы (4–7 — котик)
	2: [10, 10, 0, 25, 20],                                           # шарфик, бантик, без, очки, грибная шляпка
	3: [0, 10, 30, 0],                                                # рюкзачок, сумка, плащ, ничего
}


## Цена части i с индексом idx у вида look (скафандр — бесплатно).
static func price(look: int, i: int, idx: int) -> int:
	var cat: bool = Avatar.is_cat(Profile.Look.with_part(look, i, idx)) if i == Profile.Look.HELMET \
			else Avatar.is_cat(look)
	if not cat:
		return 0
	var row: Array = PRICES.get(i, [])
	return int(row[idx]) if idx >= 0 and idx < row.size() else 0


static func key(i: int, idx: int) -> String:
	return "%d:%d" % [i, idx]


## Куплен ли (или бесплатен) вариант.
static func owns(owned: PackedStringArray, look: int, i: int, idx: int) -> bool:
	return price(look, i, idx) == 0 or owned.has(key(i, idx))


## Что в виде look ещё не куплено: [[часть, индекс, цена], …].
static func locked_parts(owned: PackedStringArray, look: int) -> Array:
	var out: Array = []
	for i in Profile.Look.PARTS:
		var idx: int = Avatar.resolve(look, i)
		if not owns(owned, look, i, idx):
			out.append([i, idx, price(look, i, idx)])
	return out


## Сколько рыбок стоит докупить всё в виде look.
static func cost(owned: PackedStringArray, look: int) -> int:
	var sum: int = 0
	for e in locked_parts(owned, look):
		sum += int(e[2])
	return sum


## Купить всё недостающее в виде look: хватает рыбок — списать, записать покупки.
## Возвращает потраченное (0 — нечего покупать или не хватило; см. can_buy).
static func buy(look: int, path: String = "") -> int:
	var owned: PackedStringArray = Profile.read_owned(path)
	var need: int = cost(owned, look)
	if need <= 0 or Profile.read_fish(path) < need:
		return 0
	for e in locked_parts(owned, look):
		owned.append(key(int(e[0]), int(e[1])))
	Profile.write_shop(Profile.read_fish(path) - need, owned, path)
	return need


## Всё в виде отметить купленным даром (переход старого профиля: свой вид не теряется).
static func grant(look: int, path: String = "") -> void:
	var owned: PackedStringArray = Profile.read_owned(path)
	var added: bool = false
	for e in locked_parts(owned, look):
		owned.append(key(int(e[0]), int(e[1])))
		added = true
	if added:
		Profile.write_shop(Profile.read_fish(path), owned, path)
