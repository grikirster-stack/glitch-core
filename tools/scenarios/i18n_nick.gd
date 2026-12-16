extends ScenarioBase
## Язык игры, этап Л3 (docs/adr/0013-localization.md): ник с буквами других алфавитов.
##  * ник латиницей с надстрочными знаками испанского, португальского, турецкого, немецкого и
##    французского («Íñigo», «Şule», «João») проходит правила ника (Net.nick_error); Ø, Æ, ß,
##    иероглифы и буквы других кириллиц — нет, как раньше;
##  * фильтр читает такие буквы простой латиницей (ChatFilter.LAT_FOLD): «Fück» — не ник, в чате
##    «fück» — кошачий звук, а «¡Hola, Şule!» остаётся как есть, буква в букву;
##  * шрифт движка рисует каждую такую букву — им написаны ник над головой, лента и списки;
##  * ник едет по сети как есть: приветствие (HELLO) и список игроков (ROSTER); «Şule» и «şule» —
##    один ник: хост разведёт их «şule 2».

const NICKS_OK: Array = ["Íñigo", "Şule", "João", "Zoë", "Çağla Öz", "Ömer-2", "Ana María", "Élodie"]
const NICKS_BAD: Array = ["Ølaf", "Æsa", "ßa", "日本", "Ӂук", "Fück", "Pídor", "_Şule"]


func run() -> void:
	var ok_failed: Array = []
	for n in NICKS_OK:
		if Net.nick_error(String(n)) != "":
			ok_failed.append("%s: %s" % [n, Net.nick_error(String(n))])
	var bad_passed: Array = []
	for n in NICKS_BAD:
		if Net.nick_error(String(n)) == "":
			bad_passed.append(n)
	ok("ники с надстрочными знаками проходят: %s" % ", ".join(PackedStringArray(NICKS_OK)), ok_failed.is_empty(), str(ok_failed))
	ok("Ø, Æ, ß, иероглифы, другие кириллицы и грубое слово со знаками — нет", bad_passed.is_empty(), str(bad_passed))
	var rude: Dictionary = ChatFilter.clean("fück you")
	var kind: Dictionary = ChatFilter.clean("¡Hola, Şule! João é legal")
	ok("в чате «fück» — кошачий звук, «¡Hola, Şule! João é legal» — как есть: «%s», «%s»" % [rude["text"], kind["text"]],
			int(rude["hits"]) == 1 and not String(rude["text"]).contains("fück") and int(kind["hits"]) == 0
			and String(kind["text"]) == "¡Hola, Şule! João é legal")
	var font: Font = ThemeDB.fallback_font
	var missing: PackedStringArray = PackedStringArray()
	for u in ChatFilter.LAT_FOLD:
		if not font.has_char(int(u)):
			missing.append(String.chr(int(u)))
	ok("шрифт движка рисует все %d букв с надстрочными знаками" % ChatFilter.LAT_FOLD.size(), missing.is_empty(),
			"".join(missing))
	var hello: Dictionary = NetCodec.decode_hello(NetCodec.encode_hello({"proto": Net.PROTO, "build": "dev", "uid": 7,
			"nick": "Çağla Öz", "look": 0, "skills": 0, "chest": "", "light": 0}))
	var roster = NetCodec.decode_roster(NetCodec.encode_roster([{"slot": 1, "peer": 2, "uid": 7, "look": 0, "nick": "Íñigo"}]))
	ok("ник едет по сети как есть: «%s», «%s»" % [hello.get("nick", ""), (roster[0] as Dictionary).get("nick", "") if roster is Array and not (roster as Array).is_empty() else ""],
			String(hello.get("nick", "")) == "Çağla Öz" and roster is Array and String((roster as Array)[0]["nick"]) == "Íñigo")
	ok("«Şule» и «şule» — один ник: хост разводит «%s»" % Net.unique_nick("şule", ["Şule"]),
			Net.unique_nick("şule", ["Şule"]) == "şule 2" and Net.unique_nick("Şule", ["Sule"]) == "Şule")
	finish()
