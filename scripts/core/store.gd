class_name Store
extends RefCounted
## Вариант сборки: откуда игра пришла к игроку (docs/adr/0015-release-channels.md, этап В3).
##
## "" — сборка с GitHub: кнопка «Обновить» зовёт на свежий релиз, как было. "getapps",
## "rustore", "gplay" — сборка для магазина: обновление приходит из него же. Игра читает файл
## канала (UpdateCheck.CHANNEL_URL — версия, которая лежит в магазинах) и ведёт игрока на свою
## страницу в магазине; ссылок на GitHub в такой сборке нет.
##
## Признак — метка экспорта (custom feature) с тем же именем: её ставит выпуск
## (.github/workflows/release.yml, поле «сборки для магазинов»). Флаг --store=имя подставляет
## её там, где метки нет: в проверках и при запуске из исходников.
## От автозагрузок класс не зависит: его зовут инструменты под --script.

const IDS: PackedStringArray = ["getapps", "rustore", "gplay"]
## Имя пакета Android — то же, что в export_presets.cfg (сверяет tools/menu_test.gd).
const PACKAGE: String = "com.glitchcore.game"
## Страница игры в магазине: в его приложении и в браузере. %s — имя пакета.
const LINKS: Dictionary = {
	"getapps": ["mimarket://details?id=%s", "https://global.app.mi.com/details?id=%s"],
	"rustore": ["rustore://apps.rustore.ru/app/%s", "https://www.rustore.ru/catalog/app/%s"],
	"gplay": ["market://details?id=%s", "https://play.google.com/store/apps/details?id=%s"],
}

## Проверки: вариант сборки без флага и метки ("?" — не задан).
static var test_id: String = "?"


## Вариант сборки: имя магазина или "" — сборка с GitHub.
static func id() -> String:
	if test_id != "?":
		return test_id if IDS.has(test_id) else ""
	for known in IDS:
		if OS.has_feature(known):
			return known
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--store="):
			var named: String = a.substr(8).strip_edges().to_lower()
			return named if IDS.has(named) else ""
	return ""


static func is_store() -> bool:
	return id() != ""


## Куда вести игрока за обновлением: [страница в приложении магазина, она же в браузере].
## Пусто — это не сборка магазина (или такого магазина нет).
static func links(store: String = "") -> PackedStringArray:
	if store == "":
		store = id()
	if not LINKS.has(store):
		return PackedStringArray()
	return PackedStringArray([String(LINKS[store][0]) % PACKAGE, String(LINKS[store][1]) % PACKAGE])
