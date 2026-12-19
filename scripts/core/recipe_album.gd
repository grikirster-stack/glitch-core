class_name RecipeAlbum
extends RefCounted
## Книга рецептов (docs/adr/0029-cauldron.md, § 11): в каких краях котик уже сварил зелье по
## секретному рецепту мира — по строке на край котолёта (Biomes.ORDER). Рецепт у каждого мира
## свой, а в книге — края: сварил в Мурграде, лети в Снег, там рецепт другой и дары другие.
## Книга лежит в профиле игрока (раздел "brews"): она одна на все миры, как птичий альбом,
## рыбки и навыки. Страница — в карточках котла и зелья (JournalPanel.recipe_album_lines).
## Наград, кроме салюта за полную книгу, нет.
##
## Профиль — файл: читаем его один раз на путь профиля и дальше держим в памяти.

const SECTION: String = "brews"

## Что уже в книге: край → true. _path — для какого файла профиля это прочитано.
static var _known: Dictionary = {}
static var _path: String = ""


## Края по порядку страницы — края котолёта.
static func lands() -> Array:
	return Array(Biomes.ORDER)


static func _load() -> void:
	var path: String = Profile.default_path()
	if path == _path:
		return
	_path = path
	_known = {}
	for b in lands():
		if Profile.read_flag(SECTION, String(b)):
			_known[String(b)] = true


## Варил ли котик зелье по рецепту края biome.
static func has(biome: String) -> bool:
	_load()
	return _known.has(biome)


static func count() -> int:
	_load()
	var n: int = 0
	for b in lands():
		if _known.has(String(b)):
			n += 1
	return n


static func full() -> bool:
	return count() >= lands().size()


## Имя края: «Снег».
static func land_name(biome: String) -> String:
	return Tr.s(String(Biomes.NAMES.get(biome, Biomes.NAMES[Biomes.MEADOW])))


## Записать край biome. Возвращает строку герою о новой записи; "" — край уже в книге или
## такого края нет.
static func note(biome: String) -> String:
	if not lands().has(biome) or has(biome):
		return ""
	Profile.write_flag(SECTION, biome)
	_known[biome] = true
	return Tr.f("В книге рецептов новый край: {name}. Собрано {n} из {all}.",
			{"name": land_name(biome), "n": count(), "all": lands().size()})


## Заголовок страницы: «КНИГА РЕЦЕПТОВ: 2 ИЗ 6».
static func title() -> String:
	return Tr.s("КНИГА РЕЦЕПТОВ: %d ИЗ %d") % [count(), lands().size()]


## Края, которых в книге ещё нет, — именами через запятую: «Снег, Горы».
static func missing() -> String:
	var out: PackedStringArray = PackedStringArray()
	for b in lands():
		if not has(String(b)):
			out.append(land_name(String(b)))
	return ", ".join(out)


## Бит края biome в маске книги — по порядку краёв котолёта (0 — такого края нет).
static func bit(biome: String) -> int:
	var i: int = lands().find(biome)
	return (1 << i) if i >= 0 else 0


## Книга маской краёв (Т1): её клиент называет хосту в приветствии — по ней котёл у хоста берёт
## дары чужих краёв, рецепты которых герой клиента уже открыл.
static func mask() -> int:
	var m: int = 0
	for b in lands():
		if has(String(b)):
			m |= bit(String(b))
	return m


## Есть ли край biome в книге-маске m.
static func in_mask(m: int, biome: String) -> bool:
	var b: int = bit(biome)
	return b != 0 and (m & b) != 0


## Забыть прочитанное: профиль сменили или стёрли (тесты).
static func forget() -> void:
	_path = ""
	_known = {}
