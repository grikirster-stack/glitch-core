extends ScenarioBase
## Клавиши, названные в тексте без скобок (KeyWords, docs/adr/0031-key-remap.md,
## docs/adr/0032-gamepad.md): «нажми E» с геймпадом — «нажми X», на переназначенной клавише —
## она. Главное — каталог: в каждом переводе узнаются те же клавиши, что в русской строке, иначе
## кто-то прочтёт «aperte E» у кнопки X или увидит кнопку посреди обычного слова.

const LANGS: Array = ["en", "es", "id", "pt", "tr"]
## Строки, где отличие верное: буквы шкалы и ноты, а не клавиши; подпись самой клавиши (её меняет
## KeyMap.relabel_keys); две строки справки «Управление» (на геймпаде у неё свои).
const NOT_KEYS: Array = ["Д", "МИ", "пробел", "Пробел дважды"]   # i18n: нет — ключи каталога
const CTX: String = "\u0004"


func run() -> void:
	_pad()
	_remapped()
	_catalogs()
	_notes()
	KeyMap.reset()
	GamePad.reset()
	finish()


func _pad() -> void:
	var pairs: Dictionary = {
		"Подойди к ней и нажми E.": "Подойди к ней и нажми X.",
		"Машину забирают обратно клавишей X — смело переставляй.": "Машину забирают обратно клавишей R3 — смело переставляй.",
		"Импульс (Q) её оглушит.": "Импульс (B) её оглушит.",
		"держи W": "держи ↑",
		"пробел — выпрыгнуть": "A — выпрыгнуть",
		"Лети, пока перо светится: W, A, S, D.": "Лети, пока перо светится: левый стик.",
		"Катись с горки! A / D — толкаться · S — тормоз": "Катись с горки! левый стик — толкаться · ↓ — тормоз",
		"E у норы, [E] у печки": "X у норы, [X] у печки",
	}
	var bad: Array = []
	for from in pairs:
		if GamePad.relabel(String(from)) != String(pairs[from]):
			bad.append(GamePad.relabel(String(from)))
	ok("геймпад: клавиша без скобок — его кнопкой, буквы «идти» — стиком, разом со скобками", bad.is_empty(), str(bad))
	ok("не клавиши — как были: «буквы A–F», «Ctrl+C», «(G)», «порог 2»",
			GamePad.relabel("После девятки идут буквы A–F (Ctrl+C), рамкой (G)") == "После девятки идут буквы A–F (Ctrl+C), рамкой (G)")
	ok("«T-rex» — тирекс, а не клавиша T", KeyWords.found("RAWR! I'm a T-rex too! T-Rex-ball", "en").is_empty()
			and Array(KeyWords.found("press T", "en")) == ["T"])


func _remapped() -> void:
	KeyMap.reset()
	ok("клавиши свои — строка прежняя", KeyMap.relabel("нажми E") == "нажми E")
	KeyMap.assign(KeyMap.IDS.find("use"), KEY_A)
	KeyMap.assign(KeyMap.IDS.find("jump"), KEY_L)
	ok("«Действие» на A: «нажми E» — «нажми A», «W, A, S, D» — «W, E, S, D»; прыжок на L — «L — выпрыгнуть»",
			KeyMap.relabel("нажми E") == "нажми A" and KeyMap.relabel("Лети: W, A, S, D.") == "Лети: W, E, S, D."
			and KeyMap.relabel("пробел — выпрыгнуть") == "L — выпрыгнуть", KeyMap.relabel("Лети: W, A, S, D."))
	KeyMap.reset()


## Клавиши строки без порядка: в переводе фраза перестраивается. Подстановка «%s» на экране уже
## раскрыта, поэтому буква «s» рядом с клавишей — не сосед слова.
func _sorted(text: String, lang: String) -> Array:
	var out: Array = Array(KeyWords.found(text.replace("%s", " ").replace("%d", " "), lang))
	for i in out.size():
		out[i] = String(out[i]).replace(" ", "")
	out.sort()
	return out


func _catalogs() -> void:
	for code in LANGS:
		var catalog: Translation = TranslationServer.get_translation_object(String(code))
		var bad: PackedStringArray = []
		var with_keys: int = 0
		for message in catalog.get_message_list():
			var key: String = String(message)
			var context: String = ""
			if key.contains(CTX):
				context = key.get_slice(CTX, 0)
				key = key.get_slice(CTX, 1)
			var shown: String = String(catalog.get_message(key, context))
			if key == "" or shown == "" or NOT_KEYS.has(key):
				continue
			var want: Array = _sorted(key, Tr.SOURCE)
			var got: Array = _sorted(shown, String(code))
			with_keys += 1 if not want.is_empty() else 0
			if want != got:
				bad.append("%s %s ≠ %s: %s" % [code, str(want), str(got), shown.left(90)])
		ok("%s: в переводе узнаются те же клавиши, что в русской строке (%d строк с клавишами)" % [code, with_keys],
				with_keys > 200 and bad.is_empty(), "\n".join(bad.slice(0, 12)))


## Заметка о вещи в рюкзаке и в журнале — с кнопками геймпада.
func _notes() -> void:
	var id: int = IDs.I.BURNER
	player.inv.mark_seen(id)
	GamePad.active = true
	var raw: PackedStringArray = KeyWords.found(ItemNotes.about(id), Tr.SOURCE)
	var shown: String = str(UI.journal.find_lines(id))
	ok("карточка горелки в журнале с геймпадом — «X с углём», а не «E»", raw.has("E")
			and shown.contains(GamePad.relabel(ItemNotes.about(id))) and not shown.contains(ItemNotes.about(id)), shown.left(300))
	var tip: String = str(UI.panel._about_lines(id))
	ok("и в подсказке ячейки рюкзака", tip.contains(GamePad.relabel(ItemNotes.about(id))), tip.left(300))
	GamePad.active = false
