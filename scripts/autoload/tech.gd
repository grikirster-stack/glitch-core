extends Node
## Журнал (ADR-005 § 7.1, #169): прочитанные главы дневника Первой семёрки, кусочки её писем и
## найденные записки. Дерево технологий T1–T5 и «данные» сняты — открытие рецептов ведут чертежи
## (`Game.blueprints`, `Game.has_blueprint`). Имя автозагрузки оставлено: на Tech
## ссылаются журнал, терминалы и сохранения.
##
## Главы и письма (ADR-039) читаются на терминалах (`read_terminal`), записки лежат в шкатулках теней
## и на небесном чердаке (`add_fragment`). Журнал (J, `JournalPanel`) берёт отсюда,
## что открыто, а тексты — из `Lore`.
##
## Глава и кусочек письма — страницы одного списка `read_chapters`: 0–8 — главы, дальше письма
## (`SevenLetters.page`). Поэтому письма сохраняются, летят в другой край и едут по сети вместе с главами.
##
## Состояние живёт один забег: `Game.reset_run()` зовёт `reset()`.

## Прочитана новая страница журнала: глава (0..8) или кусочек письма (SevenLetters.land_of).
signal chapter_read(i: int)
## Найден новый обрывок (текст уже в `fragments`).
signal fragment_found(text: String)

## Что рассказал терминал (read_terminal).
enum Page { NONE, CHAPTER, LETTER, NOTE }
## Записка терминала: свой поток случайных чисел от сида мира и номера терминала.
const NOTE_SALT: int = 0x4E4F5445        ## «NOTE»

## Номера прочитанных страниц — глав и кусочков писем — в порядке прочтения.
var read_chapters: Array = []
## Найденные обрывки (тексты) в порядке находки.
var fragments: Array = []


## Новый забег: журнал пуст.
func reset() -> void:
	read_chapters = []
	fragments = []


# ------------------------------------------------------------------ ЖУРНАЛ

## Терминал главы chapter прочитан: что он рассказал (Page). В чужом краю любой терминал отдаёт
## следующий кусочек здешнего письма, пока оно не сложено, — искать нужный не приходится. Дальше
## терминал читает свою главу дневника; её уже прочли — ту, которой ещё нет; прочли все — записку.
func read_terminal(chapter: int) -> Page:
	var piece: int = next_letter_page()
	if piece >= 0:
		read_chapter(piece)
		return Page.LETTER
	if read_chapter(chapter):
		return Page.CHAPTER
	if chapter < 0 or WorldPack.active():
		return Page.NONE   # терминал без главы (редактор карты) или мир со своим дневником
	for i in Lore.chapter_count():
		if read_chapter(i):
			return Page.CHAPTER
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = World.world_seed ^ NOTE_SALT ^ (chapter * 7919)
	return Page.NOTE if add_fragment(Lore.note(rng)) else Page.NONE


## Отметить страницу прочитанной: главу или кусочек письма. true — страница новая (повторное чтение
## ничего не даёт). Номер — 0..SevenLetters.page_total()-1.
func read_chapter(i: int) -> bool:
	if i < 0 or i >= SevenLetters.page_total() or read_chapters.has(i):
		return false
	read_chapters.append(i)
	chapter_read.emit(i)
	var land: int = SevenLetters.land_of(i)
	if land < 0:
		Game.notify(Tr.f("Журнал: глава «{title}» (J)", {"title": Lore.chapter_title(i)}), Color(0.85, 0.85, 0.6))
	elif letter_done(land):
		var lap: bool = land != Lore.letter_land() and Game.voyage.planet_locked()
		Game.notify(Lore.lap_hint(land) if lap else Tr.f("{title} — сложено! Прочитай в журнале (J)",
				{"title": Lore.letter_title(land)}), Color(1.0, 0.9, 0.55))
		if lap or land == Lore.letter_land():
			Chronicle.note("letter", "", SevenLetters.TITLES[land])   # хроника края помнит своё письмо
	elif land == Lore.letter_land():   # кусочек из другого края молчит, пока письмо не сложено
		Game.notify(Tr.f("{title}: кусочек {n} из {all} (J)", {"title": Lore.letter_title(land),
				"n": letter_parts(land), "all": SevenLetters.PARTS}), Color(1.0, 0.95, 0.75))
	return true


## Прочитана ли страница i.
func is_chapter_read(i: int) -> bool:
	return read_chapters.has(i)


## Сколько глав дневника прочитано — без писем.
func chapters_read() -> int:
	var n: int = 0
	for i in read_chapters:
		if int(i) < Lore.chapter_count():
			n += 1
	return n


# --- ПИСЬМА ПЕРВОЙ СЕМЁРКИ (ADR-039, SevenLetters): land — номер края, 0 — Снег … 6 — Костяной край

## Сколько кусочков письма land найдено.
func letter_parts(land: int) -> int:
	var n: int = 0
	for part in SevenLetters.PARTS:
		if read_chapters.has(SevenLetters.page(land, part)):
			n += 1
	return n


## Письмо land сложено: ответит на перекличке тот, кто его писал.
func letter_done(land: int) -> bool:
	return letter_parts(land) >= SevenLetters.PARTS


## Сколько писем сложено.
func letters_done() -> int:
	var n: int = 0
	for land in SevenLetters.LANDS.size():
		if letter_done(land):
			n += 1
	return n


## Начат ли хоть один листок: пока нет, журнал о письмах молчит.
func has_letters() -> bool:
	for i in read_chapters:
		if SevenLetters.land_of(int(i)) >= 0:
			return true
	return false


## Следующий кусочек письма этого края — номер страницы. −1 — писем тут нет или письмо сложено.
func next_letter_page() -> int:
	var land: int = Lore.letter_land()
	if land < 0:
		return -1
	for part in SevenLetters.PARTS:
		if not read_chapters.has(SevenLetters.page(land, part)):
			return SevenLetters.page(land, part)
	return -1


## Терминалов в краю меньше, чем не хватает кусочков: их прочли до того, как в игре появились письма.
## Недостающие отдаём сразу — письмо не должно потеряться. Зовёт посадка (Voyage._landed), считает хост.
func find_lost_letter() -> void:
	var land: int = Lore.letter_land()
	if land < 0 or not Net.is_authority():
		return
	while SevenLetters.PARTS - letter_parts(land) > World.terminals.size():
		read_chapter(next_letter_page())


## Сервер одного края (Voyage.planet_locked): до других краёв оттуда не долететь, а писем Первой семёрки ждёт
## перекличка. Поэтому письмо залетает в окно на облёте планеты: один облёт — одно письмо, по порядку краёв.
func lap_letter() -> void:
	if not Lore.letters_on():
		return
	for land in SevenLetters.LANDS.size():
		if not letter_done(land):
			for part in SevenLetters.PARTS:
				read_chapter(SevenLetters.page(land, part))
			return


## Записать найденный обрывок (чёрный ящик, самописец). Пустые и повторы не пишутся.
func add_fragment(text: String) -> bool:
	if text == "" or fragments.has(text):
		return false
	# Та же записка из старого сохранения — без хвоста (Lore.note).
	if text.contains(Tr.NOTE) and fragments.has(text.get_slice(Tr.NOTE, 0)):
		return false
	fragments.append(text)
	fragment_found.emit(text)
	return true


# ------------------------------------------------------------------ СОХРАНЕНИЕ (#37)

## Только журнал. Поле "unlocked" старых сохранений (дерево T0–T5) игнорируется:
## открытие рецептов теперь в `Game.blueprints`.
func save_state() -> Dictionary:
	return {
		"read_chapters": read_chapters.duplicate(),
		"fragments": fragments.duplicate(),
	}


## Без сигналов: загрузка не пишет в HUD «Журнал: глава…».
func load_state(d: Dictionary) -> void:
	read_chapters = Array(d.get("read_chapters", [])).duplicate()
	fragments = Array(d.get("fragments", [])).duplicate()


# ------------------------------------------------------------------ СЕТЬ (ADR-002)
## Главы и обрывки — общие для команды (§ 4.7, D10; MP-G #91). Считает хост;
## клиенту они приходят событием TECH (InvOps). Чертежи в сеть ещё не вынесены:
## битовая маска в global ждёт очереди PROTO (C1 → … → D2, эпик #182).

## Клиент: событие с хоста — то же, что у хоста (сигналы, уведомление).
## UNLOCK дерева больше не применяется (пакет старого клиента молча пропускается).
func net_apply(kind: int, arg: int, text: String) -> void:
	match kind:
		NetCodec.TechEv.CHAPTER:
			read_chapter(arg)
		NetCodec.TechEv.FRAGMENT:
			add_fragment(text)
