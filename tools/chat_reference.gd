extends SceneTree
## Эталон чата для Rust (ADR-037): фильтр слов ChatFilter и решения хоста ChatRules.judge.
##
##   python3 -B tools/engine_check.py chat
##
## Слова берём из самих списков фильтра и портим так, как портят их дети: растягиваем, режем на слоги,
## подменяем буквы, прячем в них невидимые знаки. Новое слово в списке попадает сюда само.

const SEEDS := [31337, 4242, 12345]
const OUTPUT := "res://engine/target/chat.bin"
const MESSAGES := 800
const TALKS := 1200
const PLAIN := [
	"привет, как дела?", "Я нашёл руду!", "иди сюда", "хлеба хочешь?", "корабля нет", "сабля", "не психуй",
	"застрахуй дом", "у меня 250 монет", "дай 10 угля", "раз два три", "*машет лапой*", "как тебя зовут?",
	"ты откуда пришёл", "good game", "her name", "blueberry", "Привет!как дела", "УРА!!!", "¡Hola! ¿Qué tal?",
	"João é legal", "families", "scale", "here we go", "А где Мурзик?", "Мне 5 руды",
]
const TRICKY := [
	"+7 (916) 123-45-67", "8 916 123 45 67", "89161234567", "1234567 89 10", "8.9.1.6.1.2.3.4.5", "12345678",
	"8  916  123  45  67", "8   916   123   45   67", "https://example.com/x y", "http://a", "http://", "www.", "www.site.ru/?a=1 ok",
	"имя.рф", "a.b.com", "vk.com/id1", "site.comma", "-abc.ru", "почта vasya@mail.ru", "@vasya", "сайт точка ру",
	"восемь девять один шесть один два", "1 2 3 4 5 6 7 8 9 0", "один 2 three 4 пять 6", "мне 9 лет", "мне девять годиков",
	"я в 3 классе", "ты откуда?", "откуда ты", "ху й", "иди на ху й", "на х", "с.у.к.а", "п и з д а", "а б в г д е ж з и к",
	"п!зда", "!сука!", "с*ка", "***", "с*", "*сука*", "$ука", "5 $", "су\u200bка", "с\u0301ука", "су\u00a0ка",
	"  привет\n\tвсем  ", "\u2003а\u2003б", "", " \n ", "!!!", "Су_ка", "Х.У.Й", "ПРИВЕТ ВСЕМ!", "УХОДИ, С ТОБОЙ НИКТО НЕ ИГРАЕТ!",
]
const SEPARATORS := [" ", ".", "-", "_", "  ", ", ", "\u200b", "*", "!"]
const ENDS := ["", "", "", "!", "?", "...", " )", " :)", ", иди сюда", " лол"]

var _words := PackedStringArray()
var _bad := PackedStringArray()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_gather()
	var lines := PackedStringArray(PLAIN + TRICKY)
	lines.append_array(_bad)
	# Каждый знак посреди грубого слова: разрывает он его, прячется или сам читается как буква.
	var signs: Array = []
	for code in range(1, 0x600) + range(0x1E00, 0x2150) + range(0x2DE0, 0x2E00) + range(0xA640, 0xA6A0) \
			+ range(0xFE00, 0xFE10) + range(0xFF00, 0xFF60) + range(0xE0000, 0xE0010):
		var word := "су%sка" % String.chr(code)
		signs.append([word, ChatFilter.clean(word)["text"]])
	for seed_value: int in SEEDS:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		for i in MESSAGES:
			lines.append(_message(rng))
	var hits := 0
	var filtered: Array = []
	for line in lines:
		var answer := _ask(line)
		hits += int(answer[2] > 0)
		filtered.append(answer)
	var talks: Array = []
	for seed_value: int in SEEDS:
		talks.append(_talk(seed_value, lines))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes({
		"lines": filtered, "signs": signs, "talks": talks, "phrases": Array(ChatRules.PHRASES),
	}))
	var is_written := file.get_error() == OK
	file.close()
	print("Чат — %d сообщений, заменено в %d, разговоров %d" % [lines.size(), hits, talks.size()])
	quit(0 if is_written else 1)


## Слова фильтра и обычные слова из описаний вещей.
func _gather() -> void:
	for list: PackedStringArray in [
		ChatFilter.RU_WORD, ChatFilter.RU_PERSONAL_WORD, ChatFilter.RU_PERSONAL_HEAD, ChatFilter.EN_WORD, ChatFilter.EN_HEAD,
		ChatFilter.EN_PERSONAL_WORD, ChatFilter.EN_PERSONAL_ANY, ChatFilter.EN_SAFE, ChatFilter.NUMBER_WORDS, ChatFilter.RU_PREFIX,
	]:
		_bad.append_array(list)
	for roots: Dictionary in [ChatFilter.RU_ANY, ChatFilter.RU_HEAD, ChatFilter.RU_START, ChatFilter.EN_ANY]:
		for root: String in roots:
			_bad.append_array([root, "ЗА%sКА" % root.to_upper()])
			for safe: String in roots[root]:
				_bad.append_array([safe, root + safe, safe + root])
	for i in ChatFilter.RU_PREFIX.size():
		var prefix := ChatFilter.RU_PREFIX[i]
		for stem: String in ChatFilter.RU_START:
			_bad.append(prefix + stem)
		_bad.append_array(["недо%sсрал" % prefix, "недо%sпосрал" % prefix])
	for phrases: Array in [ChatFilter.PHRASES_PERSONAL, ChatFilter.PHRASES_RUDE]:
		for phrase: Array in phrases:
			_bad.append(" ".join(PackedStringArray(phrase)).replace(" $", "").replace("*", "ю").replace("#", "7"))
	# Скрипт грузится раньше автозагрузок, а описаниям вещей нужен каталог.
	for about: String in load("res://scripts/core/item_notes.gd").ABOUT.values():
		_words.append_array(about.split(" ", false))


func _message(rng: RandomNumberGenerator) -> String:
	var parts := PackedStringArray()
	for i in rng.randi_range(1, 6):
		match rng.randi_range(0, 9):
			0, 1, 2:
				parts.append(_spoil(rng, _bad[rng.randi() % _bad.size()]))
			3:
				parts.append(_bad[rng.randi() % _bad.size()])
			4:
				parts.append(str(rng.randi_range(0, 10 ** rng.randi_range(1, 9))))
			5:
				parts.append(TRICKY[rng.randi() % TRICKY.size()])
			_:
				parts.append(_words[rng.randi() % _words.size()])
	return " ".join(parts) + ENDS[rng.randi() % ENDS.size()]


## Испортить слово: растянуть, разорвать, подменить буквы.
func _spoil(rng: RandomNumberGenerator, word: String) -> String:
	var out := ""
	var how := rng.randi_range(0, 5)
	var gap: String = SEPARATORS[rng.randi() % SEPARATORS.size()]
	for i in word.length():
		var letter := word[i]
		match how:
			0:
				letter = letter.repeat(rng.randi_range(1, 3))
			1:
				letter += gap
			2:
				letter = _twin(letter, ChatFilter.VISUAL)
			3:
				letter = _twin(_twin(letter, ChatFilter.DIGIT_RU), ChatFilter.DIGIT_EN)
			4:
				letter = _twin(letter, ChatFilter.SOUND)
			5:
				if rng.randi_range(0, 2) == 0:
					letter = gap + letter.to_upper()
		out += letter
	return out


## Знак, который читается как эта буква.
func _twin(letter: String, table: Dictionary) -> String:
	for twin: String in table:
		if table[twin] == letter:
			return twin
	return letter


func _ask(line: String) -> Array:
	var clean := ChatFilter.clean(line)
	var digits := ChatFilter.mask_digits(line)
	return [
		line, clean["text"], clean["hits"], clean["personal"], ChatFilter.clean(line, 48)["text"], ChatFilter.name_ok(line),
		ChatFilter.purr(line), ChatFilter.digits_in(line), digits["text"], digits["hits"],
	]


## Один игрок говорит то часто, то редко, то повторяется, то ругается.
func _talk(seed_value: int, lines: PackedStringArray) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var memory := ChatRules.new_sender()
	var now := 0.0
	var line := ""
	var steps: Array = []
	for i in TALKS:
		# Полчаса тишины: и штраф проходит, и старые слова забываются.
		now += 1800.0 if rng.randi_range(0, 150) == 0 else rng.randf_range(0.0, 5.0)
		var mode: int = ChatRules.Mode.TEXT if rng.randi_range(0, 9) > 1 else rng.randi_range(0, 2)
		var phrase := rng.randi_range(0, ChatRules.PHRASES.size()) if rng.randi_range(0, 4) == 0 else -1
		if rng.randi_range(0, 3) > 0:
			var is_plain := rng.randi_range(0, 2) > 0
			line = PLAIN[rng.randi() % PLAIN.size()] if is_plain else lines[rng.randi() % lines.size()]
		var answer := ChatRules.judge(memory, now, mode, phrase < 0, maxi(phrase, 0), ChatFilter.tidy(line))
		steps.append([now, mode, phrase, line, answer["ok"], answer["text"] if answer["ok"] else "",
				answer["note"] if answer["ok"] else answer["why"]])
	return steps
