extends ScenarioBase
## Песок у лагеря (#1615, docs/economy.md § 7): в каждом краю в 200 колонках от лагеря не
## меньше World.SAND_NEAR_MIN клеток песка — на стекло для заданий трёх жителей и поручения
## ратуши, — и из них в World.SAND_CLOSE_COLS (80) колонках не меньше World.SAND_CLOSE_MIN
## (20): песок под рукой, на первое стекольное задание. Карманы песка ставятся раньше деревни
## и города, и Мурград с улицами их срезают.
##  * все края этого сида;
##  * Город на сиде 2024: Мурград и улицы оставили у лагеря 43 клетки — мир досыпал линзы,
##    и не у лагеря, не под Мурградом, не в фундаментах;
##  * Костяной край на сиде 1001: деревня края съела три западных кармана, восточные легли в
##    84–105 колонках, ближе 80 колонок песка не было вовсе — мир досыпал линзу под рукой;
##  * Город на сиде 31337: песка хватает — мир не тронут.

const THIN_SEED: int = 2024
const CLOSE_SEED: int = 1001
const RICH_SEED: int = 31337

var _seed0: int = 0
var _biome0: String = ""


func run() -> void:
	_seed0 = World.world_seed
	_biome0 = World.biome
	var thin: Array = []
	var far: Array = []
	for b in Biomes.ORDER:
		make_biome(b, _seed0)
		var n: int = World.sand_near_camp()
		if n < World.SAND_NEAR_MIN:
			thin.append("%s: %d" % [Biomes.name_of(b), n])
		var close: int = World.sand_near_camp(World.SAND_CLOSE_COLS)
		if close < World.SAND_CLOSE_MIN:
			far.append("%s: %d" % [Biomes.name_of(b), close])
	ok("в каждом краю у лагеря хватает песка на стекло для заданий (сид %d)" % _seed0, thin.is_empty(), str(thin))
	ok("в каждом краю песок под рукой: в %d колонках от лагеря не меньше %d клеток (сид %d)" % [
			World.SAND_CLOSE_COLS, World.SAND_CLOSE_MIN, _seed0], far.is_empty(), str(far))
	make_biome(Biomes.CITY, THIN_SEED)
	var near: int = World.sand_near_camp()
	ok("Город, сид %d: Мурград и улицы съели карманы — мир досыпал песок" % THIN_SEED,
			not World.sand_added.is_empty() and near >= World.SAND_NEAR_MIN,
			"досыпано %d, у лагеря %d" % [World.sand_added.size(), near])
	var bad: Array = _misplaced()
	ok("досыпанный песок — не у лагеря, не под Мурградом и не в фундаментах", bad.is_empty(), str(bad))
	make_biome(Biomes.BONES, CLOSE_SEED)
	var close_n: int = World.sand_near_camp(World.SAND_CLOSE_COLS)
	ok("Костяной край, сид %d: деревня съела западные карманы — мир досыпал песок под рукой" % CLOSE_SEED,
			not World.sand_added.is_empty() and close_n >= World.SAND_CLOSE_MIN,
			"досыпано %d, в %d колонках %d, в %d колонках %d" % [World.sand_added.size(), World.SAND_CLOSE_COLS,
			close_n, World.SAND_NEAR_COLS, World.sand_near_camp()])
	var off: Array = _misplaced()
	for c in World.sand_added:
		if absi(c.x - World.W / 2) >= World.SAND_CLOSE_COLS:
			off.append("%s дальше %d колонок" % [str(c), World.SAND_CLOSE_COLS])
	ok("песок под рукой — в %d колонках, не у лагеря, не под деревней и не в фундаментах" % World.SAND_CLOSE_COLS,
			off.is_empty(), str(off))
	make_biome(Biomes.CITY, RICH_SEED)
	ok("Город, сид %d: песка хватает — мир не тронут" % RICH_SEED, World.sand_added.is_empty(),
			"досыпано %d, у лагеря %d" % [World.sand_added.size(), World.sand_near_camp()])
	make_biome(_biome0, _seed0)
	finish()


## Досыпанные клетки, которые легли не туда (или уже не песок).
func _misplaced() -> Array:
	var out: Array = []
	var vx: int = World.village_cell.x
	for c in World.sand_added:
		var why: String = ""
		if World.get_tile_v(c) != IDs.T.SAND:
			why = "не песок"
		elif absi(c.x - World.W / 2) < 20:
			why = "у лагеря"
		elif vx >= 0 and c.x > vx - World.VILLAGE_HALF - 3 and c.x < vx + World.VILLAGE_HALF + 4:
			why = "под Мурградом"
		elif World.is_protected(c):
			why = "в фундаменте"
		if why != "":
			out.append("%s %s" % [str(c), why])
	return out
