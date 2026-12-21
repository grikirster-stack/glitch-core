extends ScenarioBase
## Язык игры, этап Л3в (docs/adr/0013-localization.md): почтовая площадка и письма краёв
## по-английски. Строки хозяину — Tr.pack: их переводит тот, кому их говорят.
##  * строки E площадки: заказ края и мира («Order for Snow: Log × 30 — they pay 4 fish, …»),
##    «донеси к площадке», ход цены, сундука нет, ракета в пути — без кириллицы;
##  * подсказка над хотбаром во всех состояниях, «площадка ничья» и «закрыта», чужая площадка;
##  * рассвет — одной строкой хозяину: ракета вернулась с рыбками и письмом края, улетела с
##    заказами, не улетела без угля; письмо мира созвездия — с именем соседа;
##  * все письма краёв и письмо о зелье переведены; по-русски строки прежние, снова по-русски — те же;
##  * герою строки по E идут по частям, и каждая на любом языке влезает в три ряда ленты.
## Мир созвездия — «nowhere»: его карточки нет ни в какой папке, имя и сосед не из чужого прогона.

const EN: String = "en"

var _pad: MailPad = null


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	clear_input()
	var row: int = stand_in_corridor(1) - 1
	_pad = put_machine("Mail", Vector2i(World.beacon_cell.x + 6, row), 0) as MailPad
	if _pad == null:
		finish()
		return
	_pad.set_process(false)
	_pad.stamp(player)
	var ru: Array = _texts()
	Tr.set_language(EN, false)
	var en: Array = _texts()
	var letters: PackedStringArray = _letters()
	Tr.set_language(Tr.SOURCE, false)
	var back: Array = _texts()
	ok("по-русски строка заказа прежняя: «%s»" % _first(ru, "e"),
			_first(ru, "e") == "Снегу нужно: Бревно × 30 — заплатят 4 рыбки, уже лежит в сундуке рядом.")
	var bad: PackedStringArray = PackedStringArray()
	for t in en:
		if has_cyrillic(String(t[1])):
			bad.append("%s: «%s»" % [t[0], t[1]])
	ok("почта по-английски: строк %d, без кириллицы" % en.size(), bad.is_empty() and en.size() >= 18, " | ".join(bad.slice(0, 6)))
	var e: PackedStringArray = _all(en, "e")
	ok("строки E: «%s»" % e[0], e[0] == "Order for Snow: Log × 30 — they pay 4 fish, already in the chest nearby."
			and e[1].contains("more than %d squares from the pad" % Balance.WORK_CHEST_CELLS) and e[1].ends_with(" Not shipped for a while — they pay more.")
			and e[2].begins_with("Order for the Mountains: ")
			and e[2].ends_with(" Shipped recently — they pay less. The rocket also needs %d coal for launch." % Balance.MAIL_FUEL)
			and e[3].begins_with("Order for the world “nowhere”: ") and e[3].ends_with("This is a real world: the parcel goes to its neighbor.")
			and e[4].begins_with("The rocket leaves at dawn"), " | ".join(e))
	var e2: PackedStringArray = _all(en, "e2")
	ok("сундука нет, ракета в пути: «%s»" % e2[e2.size() - 1], e2.has("Place a chest next to the pad: the rocket takes parcels from it.")
			and e2[e2.size() - 1].begins_with("The rocket is on the way — it will be back at dawn"), " | ".join(e2))
	ok("подсказки над хотбаром: «%s»" % " / ".join(_all(en, "hint")), _all(en, "hint") == PackedStringArray([
			"[E] — mail: what other lands ask for", "[E] — the rocket is on the way, back at dawn", "Place a chest for parcels nearby",
			"[E] — take the fish from the mailbox: 4", "Nobody's pad: take it down, place it yourself", "Pad closed: another one of yours works"])
			and _first(en, "status").begins_with("This pad is nobody's.") and _first(en, "denied") == "This is Tim's mail pad")
	var dawn: String = _first(en, "dawn")
	ok("рассвет одной строкой: «%s»" % dawn, dawn.begins_with("The mail rocket is back: 4 fish. Letter from Snow: “")
			and dawn.contains("The rocket took off: Snow — Log × 30, the Mountains — Coal × 20. It will be back at dawn with fish.")
			and dawn.ends_with("The rocket didn't take off: launch needs %d coal in the chest by the pad." % Balance.MAIL_FUEL))
	ok("письмо мира созвездия — с именем соседа: «%s»" % _first(en, "world_letter"),
			_first(en, "world_letter") == "Letter from the world “nowhere”: “The neighbor: thank you! The parcel is already in use.”")
	ok("письма краёв и письмо о зелье переведены: %d" % letters.size(), letters.size() == Mail.LETTERS.size() * 4 + 1
			and not has_cyrillic("".join(letters)), " | ".join(letters.slice(0, 3)))
	ok("снова по-русски — те же строки", back == ru, "%d → %d строк" % [ru.size(), back.size()])
	_feed_fit()
	remove_machine(_pad.cell)
	finish()


## Герою строки по E идут по частям (MailPad.info_packs): заказ, ход цены, «зелье варят в котле»,
## «настоящий мир», обмен излишками и уголь на старт. На каждом языке каталога каждая часть влезает в
## три ряда ленты на ПК и на телефоне — и у самых длинных заказов: уголь из дальних сундуков от мира
## с самым длинным именем (32 знака без пробела), с ходом цены и обменом. Одной строкой такой заказ
## обрезался «…», а приписка про уголь на старт в той же строке не влезала на es, pt и id.
func _feed_fit() -> void:
	_pad.why = MailPad.Why.NO_CHEST
	_pad.away = true
	_pad.till = 0
	_pad.orders = [[Biomes.MOUNTAINS, IDs.I.COAL, 30, 6, MailPad.OF_UP | MailPad.OF_STOCK],
			[Biomes.MUSHROOM, IDs.I.MOUSE_POTION, Balance.MAIL_POTION_COUNT, Balance.MAIL_POTION_FISH, MailPad.OF_DOWN],
			[Mail.WORLD + "dolina-ognennih-kristallov-snega", IDs.I.COAL, 20, 4, MailPad.OF_STOCK | MailPad.OF_UP,
					Biomes.MUSHROOM, IDs.I.STONE, 8]]
	var shape: PackedStringArray = PackedStringArray()
	for parts in _pad.info_packs():
		shape.append(str((parts as Array).size()))
	var joined: bool = true
	var packs: Array = _pad.info_packs()
	var lines: PackedStringArray = _pad.info_lines()
	for i in packs.size():
		var said: PackedStringArray = PackedStringArray()
		for raw in packs[i]:
			said.append(Tr.shown(String(raw)))
		joined = joined and i < lines.size() and Tr.shown(lines[i]) == " ".join(said)
	ok("строки по E — по частям: заказ, ход цены, зелье, настоящий мир и обмен — своими строками ленты",
			"/".join(shape) == "3/3/5/1/2" and joined, "частей %s" % "/".join(shape))
	var cut: PackedStringArray = PackedStringArray()
	var seen: int = 0
	for lang in Tr.languages():
		Tr.set_language(String(lang), false)
		for parts in _pad.info_packs():
			for raw in parts:
				seen += 1
				var line: String = Tr.shown(String(raw))
				if not fits_feed(line):
					cut.append("%s: %s" % [lang, line])
	Tr.set_language(Tr.SOURCE, false)
	ok("на всех языках (%d) каждая строка почты по E влезает в три ряда ленты на ПК и на телефоне" % Tr.languages().size(),
			cut.is_empty() and Tr.languages().size() >= 6, "строк %d, не влезли: %s" % [seen, " | ".join(cut)])


## Все проверяемые строки площадки: [что, текст]; упакованные — так, как их покажут.
func _texts() -> Array:
	var out: Array = []
	_pad.owner_nick = "Tim"
	_pad.why = MailPad.Why.READY
	_pad.away = false
	_pad.till = 0
	_pad.orders = [[Biomes.SNOW, IDs.I.LOG, 30, 4, MailPad.OF_READY],
			[Biomes.HELL, IDs.I.LAMP, 7, 5, MailPad.OF_UP | MailPad.OF_STOCK],
			[Biomes.MOUNTAINS, IDs.I.COAL, 20, 3, MailPad.OF_DOWN], [Mail.WORLD + "nowhere", IDs.I.RUBBER, 6, 2, 0]]
	for line in _pad.info_lines():
		out.append(["e", Tr.shown(line)])
	_pad.why = MailPad.Why.NO_CHEST
	_pad.away = true
	for line in _pad.info_lines():
		out.append(["e2", Tr.shown(line)])
	for st in [[MailPad.Why.READY, false, 0], [MailPad.Why.READY, true, 0], [MailPad.Why.NO_CHEST, false, 0],
			[MailPad.Why.READY, false, 4], [MailPad.Why.NOBODY, false, 0], [MailPad.Why.SPARE, false, 0]]:
		_pad.why = int(st[0])
		_pad.away = bool(st[1])
		_pad.till = int(st[2])
		out.append(["hint", _pad.logic_hint()])
	_pad.why = MailPad.Why.NOBODY
	out.append(["status", Tr.shown(_pad.status_line())])
	_pad.why = MailPad.Why.SPARE
	out.append(["status", Tr.shown(_pad.status_line())])
	_pad.why = MailPad.Why.READY
	_pad.away = false
	_pad.till = 0
	var other: int = _pad.owner_uid
	_pad.owner_uid = WormPets.uid_of(player) + 1000
	out.append(["denied", Tr.shown(_pad.pickup_denied_for(player))])
	_pad.owner_uid = other
	var res: Dictionary = {"back": 4, "letter": Mail.letter(Biomes.SNOW, 1), "letter_word": Tr.word(Mail.letter(Biomes.SNOW, 1)),
			"from": Biomes.SNOW, "sent": [[Biomes.SNOW, IDs.I.LOG, 30, 4, 0], [Biomes.MOUNTAINS, IDs.I.COAL, 20, 3, 0]],
			"why": "fuel", "chests": []}
	out.append(["dawn", Tr.shown(MailPad.dawn_text(res))])
	var from_world: Dictionary = {"back": 2, "letter": "x", "letter_word": Mail.world_letter_word("nowhere", 0),
			"from": Mail.WORLD + "nowhere", "sent": [], "why": "", "chests": []}
	var told: String = Tr.shown(MailPad.dawn_text(from_world))
	out.append(["world_letter", told.substr(told.find(". ") + 2)])
	return out


## Все письма краёв и письмо о зелье на языке игры.
func _letters() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for b in Mail.LETTERS:
		for i in (Mail.LETTERS[b] as Array).size():
			out.append(Tr.shown(Tr.word(Mail.letter(String(b), i))))
	out.append(Tr.shown(Tr.word(Mail.POTION_LETTER)))
	return out


func _first(texts: Array, kind: String) -> String:
	for t in texts:
		if String(t[0]) == kind:
			return String(t[1])
	return ""


func _all(texts: Array, kind: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t in texts:
		if String(t[0]) == kind:
			out.append(String(t[1]))
	return out
