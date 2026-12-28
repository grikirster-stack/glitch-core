class_name UpdateCheck
## Тихая проверка нового релиза (#300). Только чистые функции: сеть и меню —
## в main_menu.gd. Ничего не качает и не пишет в файлы.
##
## GitHub Releases отдаёт `tag_name` вида vX.Y.Z и ссылки на github.com.
## Черновик, пререлиз и чужой адрес отбрасываются целиком.

const RELEASES_URL: String = "https://api.github.com/repos/grikirster-stack/glitch-core/releases/latest"
## Файл игры для каждой системы (OS.get_name()): имя в релизе кончается так (release.yml).
const FILE_ENDS: Dictionary = {
	"Android": "-android.apk",
	"Windows": "-windows-x86_64.zip",
	"Linux": "-linux-x86_64.zip",
}
## Файл стабильного канала (docs/adr/0015-release-channels.md): версия, которая лежит в
## магазинах. Его спрашивает сборка для магазина (Store) — вместо релизов GitHub.
const CHANNEL_URL: String = "https://raw.githubusercontent.com/grikirster-stack/glitch-core/main/channels/stable.json"
const CHANNEL_FORMAT: String = "glitch-channel/1"


## JSON последнего релиза → {tag, html_url, files: {система: ссылка}}. {} при любой проблеме.
static func parse_release(json_text: String) -> Dictionary:
	var text: String = json_text.strip_edges()
	if not text.begins_with("{"):
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	if bool(data.get("draft", false)) or bool(data.get("prerelease", false)):
		return {}
	var tag: String = _version_of(str(data.get("tag_name", "")))
	if tag == "":
		return {}
	var html_url: String = str(data.get("html_url", ""))
	if not _is_github_https(html_url):
		return {}
	var files: Dictionary = {}
	var assets: Variant = data.get("assets", [])
	if typeof(assets) == TYPE_ARRAY:
		for raw in assets:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var asset: Dictionary = raw
			var system: String = system_of(str(asset.get("name", "")))
			var url: String = str(asset.get("browser_download_url", ""))
			if system != "" and not files.has(system) and _is_github_https(url):
				files[system] = url
	return {"tag": tag, "html_url": html_url, "files": files}


## Для какой системы этот файл — по концу имени или ссылки. "" — не файл игры, а страница или заметки.
static func system_of(link: String) -> String:
	for system in FILE_ENDS:
		if link.ends_with(String(FILE_ENDS[system])):
			return system
	return ""


## JSON файла канала → {tag, worlds}. {} — это не файл стабильного канала или версии в нём
## нет. worlds — список миров канала как записан (разбирает его WorldList.read_channel);
## списка в файле нет — пустой.
static func parse_channel(json_text: String) -> Dictionary:
	var text: String = json_text.strip_edges()
	if not text.begins_with("{"):
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	if str(data.get("format", "")) != CHANNEL_FORMAT or str(data.get("channel", "")) != "stable":
		return {}
	if typeof(data.get("build", null)) != TYPE_STRING:
		return {}
	var tag: String = _version_of(String(data["build"]))
	if tag == "":
		return {}
	var worlds: Variant = data.get("worlds", [])
	return {"tag": tag, "worlds": worlds if typeof(worlds) == TYPE_ARRAY else []}


## tag новее current. «dev», пусто и мусор — не новее. 0.6.10 > 0.6.9.
static func is_newer(current: String, tag: String) -> bool:
	var a: PackedInt32Array = _parts(current)
	var b: PackedInt32Array = _parts(tag)
	if a.is_empty() or b.is_empty():
		return false
	for i in 3:
		if b[i] != a[i]:
			return b[i] > a[i]
	return false


## Релизную сборку с окном имеет смысл спросить. Headless и «dev» — нет.
static func should_check(version: String, headless: bool) -> bool:
	if headless:
		return false
	return not _parts(version).is_empty()


## «v1.2.3» / «1.2.3» → «1.2.3»; иначе пусто. Лишние куски (v1.2.3-rc) — не тег.
static func _version_of(raw: String) -> String:
	var s: String = raw.strip_edges()
	if s.begins_with("v") or s.begins_with("V"):
		s = s.substr(1)
	if _parts(s).is_empty():
		return ""
	return s


static func _parts(raw: String) -> PackedInt32Array:
	var s: String = raw.strip_edges()
	if s.begins_with("v") or s.begins_with("V"):
		s = s.substr(1)
	var bits: PackedStringArray = s.split(".")
	if bits.size() != 3:
		return PackedInt32Array()
	var out: PackedInt32Array = PackedInt32Array()
	for bit in bits:
		if bit == "" or not bit.is_valid_int():
			return PackedInt32Array()
		if bit.length() > 1 and bit.begins_with("0"):
			return PackedInt32Array()
		out.append(int(bit))
	return out


## Только https и хост github.com: иначе ссылку не открываем.
static func _is_github_https(url: String) -> bool:
	if not url.begins_with("https://"):
		return false
	var rest: String = url.substr(8)
	var slash: int = rest.find("/")
	var host: String = rest if slash < 0 else rest.substr(0, slash)
	var at: int = host.rfind("@")
	if at >= 0:
		host = host.substr(at + 1)
	var colon: int = host.find(":")
	if colon >= 0:
		host = host.substr(0, colon)
	return host == "github.com"
