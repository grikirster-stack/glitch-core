class_name Chapters
extends RefCounted
## Кампания глазами меню (ADR-004): какие главы есть, какая открыта, как называется и о чём. Сами
## главы — сцены со своей базой, задачами и ночами — создаёт Campaign, наследник: ему нужна вся
## игра, а экрану «Кампания» — только слова (быстрый старт, #1516).
##
## Пройденные главы — в профиле (Profile.campaign_done): следующая открывается, когда пройдена
## предыдущая.

## Тексты глав. Те же, что берёт сама глава (first_flight.gd, configure).
const BOOK = preload("res://scripts/campaign/flight_script.gd")
## Мир кампании. На нём сняты картинки README; база глав рассчитана на его рельеф.
const SEED: int = 31337
const CHAPTERS: Array[String] = ["postcard", "post_radio", "post_cargo", "post_launch", "post_snow"]


static func has(id: String) -> bool:
	return CHAPTERS.has(id)


## Описание главы для меню: {id, chapter, title, brief, teaches}. Неизвестный id — {}.
static func info(id: String) -> Dictionary:
	if not has(id):
		return {}
	var number: int = CHAPTERS.find(id) + 1
	var book: Dictionary = BOOK.chapter(number)
	return {"id": id, "chapter": number, "title": book["title"], "brief": book["brief"], "teaches": book["teaches"]}


## Следующая глава ("" — последняя или id неизвестен).
static func next_of(id: String) -> String:
	var i: int = CHAPTERS.find(id)
	if i < 0 or i + 1 >= CHAPTERS.size():
		return ""
	return CHAPTERS[i + 1]


## Открыта ли глава: первая — всегда, остальные — после предыдущей.
static func unlocked(id: String, done: PackedStringArray) -> bool:
	var i: int = CHAPTERS.find(id)
	if i < 0:
		return false
	return i == 0 or done.has(CHAPTERS[i - 1])
