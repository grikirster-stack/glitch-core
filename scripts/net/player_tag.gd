class_name PlayerTag
extends RefCounted
## Метка игрока для других игроков (docs/adr/0014-kids-safety.md, слой 4).
##
## Чтобы «не слушать» пережило новый ник и перезаход, устройству нужно узнавать игрока.
## uid для этого не годится: он — единственный ключ к герою на сервере, и другим игрокам его
## не раздают (Net.roster_for). Ник меняется одним нажатием. Поэтому хост даёт каждому игроку
## метку: начало хэша от тайны сервера и uid.
##
##   * одна и та же, пока тот же сервер и тот же профиль игрока — и после смены ника;
##   * у миров одного созвездия тайна общая (лежит в его папке): метка та же в любом из них;
##   * по метке не узнать ни uid, ни ник: без тайны сервера хэш не подобрать;
##   * у профиля без uid метки нет ("") — такого игрока не слушают по нику, до выхода из игры.
##
## От автозагрузок не зависит: таблицу проверяет tools/net_test.gd.

## Знаков в метке (шестнадцатеричных): 48 бит — совпадений у игроков одного сервера не будет.
const LEN: int = 12
## Тайна сервера: столько случайных байт, в файле — вдвое больше шестнадцатеричных знаков.
const SECRET_BYTES: int = 16
const SECRET_FILE: String = "tag_secret.txt"


## Метка игрока с таким uid на сервере с такой тайной ("" — нет uid или нет тайны).
static func of(secret: String, uid: int) -> String:
	if secret == "" or uid == 0:
		return ""
	return ("%s:%d" % [secret, uid]).sha256_text().left(LEN)


## Похоже ли это на метку: столько знаков, только 0–9 и a–f. Чужому хосту верим не на слово.
static func valid(tag: String) -> bool:
	if tag.length() != LEN:
		return false
	for i in tag.length():
		var u: int = tag.unicode_at(i)
		if not ((u >= 0x30 and u <= 0x39) or (u >= 0x61 and u <= 0x66)):
			return false
	return true


## Тайна сервера из файла path; нет файла — придумать и записать. "" — файл не пишется:
## меток не будет, «не слушать» работает по нику.
static func load_secret(path: String) -> String:
	if FileAccess.file_exists(path):
		var saved: String = FileAccess.get_file_as_string(path).strip_edges()
		if saved.length() >= SECRET_BYTES * 2 and saved.is_valid_hex_number():
			return saved
	var fresh: String = Crypto.new().generate_random_bytes(SECRET_BYTES).hex_encode()
	var folder: String = path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(folder) if folder.begins_with("user://") else folder)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(fresh + "\n")
	f.close()
	# Два мира созвездия могли придумать тайну разом: берём ту, что осталась в файле.
	var kept: String = FileAccess.get_file_as_string(path).strip_edges()
	return kept if kept.length() >= SECRET_BYTES * 2 and kept.is_valid_hex_number() else fresh
