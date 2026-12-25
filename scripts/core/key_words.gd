class_name KeyWords
extends RefCounted
## Клавиши, названные в тексте без скобок: «нажми E», «держи W», «пробел — выпрыгнуть», «(J)».
## Подсказка с клавишей в скобках («[E] — открыть») узнаётся сама; здесь — остальные: заметки о
## вещах, история, лента. Строка приходит уже на языке игрока, поэтому буква, которая бывает
## словом, — не клавиша:
##   * A, D, I меняем только в связке («W, A, S, D», «A / D»): по-английски A и I — слова,
##     а D — ещё и «D-pad»;
##   * по-португальски «E» — ещё и «и»: клавишей считаем ту, что стоит после «aperte», «segure»
##     или перед местом действия («E no poste», «E —»);
##   * «T-rex» — тирекс, а не клавиша T.
## Сценарий key_words сверяет это со всем каталогом: в переводе должны найтись те же клавиши, что
## в русской строке. Новая строка его не прошла — поставьте клавишу в скобки или поменяйте слово.
## docs/adr/0031-key-remap.md, docs/adr/0032-gamepad.md.

const SPACE: String = "Пробел"   # i18n: нет — ключ подписи (GamePad.LABELS), не текст
const _LEFT: String = r"(?<![\p{L}\p{N}_\[+’'{./])"
const _RIGHT: String = r"(?=$|['’]\p{Ll}|[^\p{L}\p{N}_\]+’'}/.]|\.(?:\s|$))"
const _CLUSTER: String = r"W[, ]+A[, ]+S[, ]+D|A ?/ ?D"
const _LETTERS: String = "[XQWSJNKP]|T(?!-[Rr]ex)|Tab|Esc"   # i18n: нет — клавиши
const _E: String = "E"
const _E_PT: String = r"(?:(?<=aperte )|(?<=Aperte )|(?<=segure )|(?<=Segure )|(?<=tecla )|(?<=botão )|(?<=toque )|(?<=Toque ))E|E(?= (?:no|na|num|nele|nela|com|perto|ou) | (?:zera|abre)[.:]| (?:acende|chama) | —|[,.:;)]| /|$)"   # i18n: нет — слова перевода
const _SPACE_WORDS: String = r"(?:[Пп]робел|(?<!dua )[Ss]pasi|Space|Espacio|Espaço(?! (?:trancado|de pedido))|Boşluk|(?:(?<=^)|(?<=[·…/,] )|(?<=segure ))(?:space|espacio|espaço|boşluk)(?= —)|boşluğu(?= basılı)|boşluğa(?= bir daha))(?![\p{L}\p{N}_])"   # i18n: нет — слова переводов

static var _res: Dictionary = {}   ## португальский ли (bool) → RegEx


static func _regex(lang: String) -> RegEx:
	var portuguese: bool = lang == "pt"
	if not _res.has(portuguese):
		_res[portuguese] = RegEx.create_from_string("%s(?:(?<all>%s)%s|(?<key>%s|%s)%s|(?<space>%s))" % [
				_LEFT, _CLUSTER, _RIGHT, _LETTERS, _E_PT if portuguese else _E, _RIGHT, _SPACE_WORDS])
	return _res[portuguese]


## Клавиши строки на языке lang по порядку: буква, SPACE или связка целиком («W, A, S, D»).
static func found(text: String, lang: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for m in _regex(lang).search_all(text):
		out.append(_name(m))
	return out


static func _name(m: RegExMatch) -> String:
	return SPACE if m.get_string("space") != "" else m.get_string()


## Строка с другими подписями клавиш: names — подпись → подпись (чего нет — остаётся), stick —
## чем назвать связку букв «идти»; пустой — меняем в ней каждую букву. Всё за один проход,
## поэтому обмен местами не путает подписи.
static func swap(text: String, names: Dictionary, stick: String = "") -> String:
	var out: String = ""
	var at: int = 0
	for m in _regex(Tr.language()).search_all(text):
		var was: String = m.get_string()
		var now: String = String(names.get(_name(m), was))
		if m.get_string("all") != "":
			now = stick
			if stick == "":
				for ch in was:
					now += String(names.get(ch, ch))
		out += text.substr(at, m.get_start() - at) + now
		at = m.get_end()
	return out + text.substr(at)
