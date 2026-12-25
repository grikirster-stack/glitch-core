class_name SnapFeed
extends RefCounted
## Снимок мира частями с докачкой (ADR-002, «Снимок частями»; #1516).
##
## Снимок входа — 30–300 КБ. Раньше он шёл одной надёжной посылкой ENet. На плохой мобильной связи
## она не доходила минутами: клиент перед этим секунды строит мир, ENet принимает эту заминку за
## огромную задержку сети и потерянный кусок повторяет очень редко. Игрок всё это время стоял в
## мире-заготовке, а место героя и рюкзак были уже настоящие — кот оказывался внутри породы.
## Теперь части идут ненадёжным каналом, а чего не хватает, клиент говорит сам раз в ASK_MS.
##
## Здесь обе стороны: сам SnapFeed — приёмник клиента, SnapFeed.Out — отправка одному игроку.
## Когда снимок просить, собирать и применять, решает NetWorld.

## Байт снимка в одной части: с заголовками она влезает в один пакет сети.
const PART_BYTES: int = 1100
## Клиент: как часто говорить хосту, чего не хватает, мс.
const ASK_MS: int = 250
## Хост: одну часть — не чаще раза в столько мс (просьбы идут быстрее, чем доходят части).
const RESEND_MS: int = 240
## Хост: частей одному игроку за физический кадр — около 260 КБ/с.
const PARTS_PER_FRAME: int = 4
## Хост: игрок столько не просил частей — снимок из памяти убрать, мс.
const IDLE_MS: int = 60000
## Клиент: сколько раз сказать «всё получено» — одно слово может потеряться.
const DONE_TIMES: int = 4

## Номер просьбы: новая просьба — новый снимок.
var want: int = 0
## Номер последнего кадра каналов 0 и 2, который хост отправил до сборки снимка; −1 — частей ещё нет.
var after: int = -1
var size: int = 0
var parts: Array[PackedByteArray] = []
var have: PackedByteArray = PackedByteArray()
var got: int = 0


## Новая просьба: собранное раньше не годится.
func begin() -> void:
	want = (want + 1) & 0xFFFF
	_clear(-1, 0, 0)


func _clear(new_after: int, count: int, new_size: int) -> void:
	after = new_after
	size = new_size
	got = 0
	parts = []
	parts.resize(count)
	have = PackedByteArray()
	have.resize((count + 7) / 8)


func ask(done: bool = false) -> PackedByteArray:
	return NetCodec.encode_snap_ask(want, after, parts.size(), have, done)


## Принять часть (NetCodec.decode_snap_part). false — чужая, повтор или от прежней сборки.
func take(d: Dictionary) -> bool:
	if d.is_empty() or int(d["want"]) != want or int(d["after"]) < after:
		return false
	var count: int = int(d["parts"])
	var total: int = int(d["size"])
	if count != part_count(total):
		return false
	if int(d["after"]) > after:   # первая часть — или хост собрал снимок этой просьбы заново
		_clear(int(d["after"]), count, total)
	var i: int = int(d["i"])
	if count != parts.size() or total != size or have[i >> 3] & (1 << (i & 7)) != 0:
		return false
	if (d["data"] as PackedByteArray).size() != mini(PART_BYTES, size - i * PART_BYTES):
		return false
	parts[i] = d["data"]
	have[i >> 3] |= 1 << (i & 7)
	got += 1
	return true


func complete() -> bool:
	return after >= 0 and got == parts.size()


func bytes() -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	for p in parts:
		out.append_array(p)
	return out


## Снимок применён: сам он больше не нужен, а что получен — помним (ask с done).
func forget() -> void:
	parts = []
	have = PackedByteArray()
	got = 0


## Сколько получено, 0..1.
func progress() -> float:
	return float(got) / float(parts.size()) if not parts.is_empty() else 0.0


static func part_count(total: int) -> int:
	return (total + PART_BYTES - 1) / PART_BYTES


## Хост: снимок одному игроку.
class Out:
	var want: int = 0
	var after: int = 0
	var bytes: PackedByteArray = PackedByteArray()
	var count: int = 0
	## Отправлять больше нечего: игрок подтвердил (confirmed) или давно не просит.
	var done: bool = false
	var confirmed: bool = false
	var asked_ms: int = 0
	## Частей ушло всего (с повторами) — для журнала.
	var sent: int = 0
	var _sent_ms: PackedInt32Array = PackedInt32Array()
	var _queue: PackedInt32Array = PackedInt32Array()
	var _at: int = 0

	func _init(new_want: int, new_after: int, data: PackedByteArray, now: int) -> void:
		want = new_want
		after = new_after
		bytes = data
		count = SnapFeed.part_count(data.size())
		asked_ms = now
		_sent_ms.resize(count)
		_sent_ms.fill(-1000000)
		for i in count:
			_queue.append(i)

	## Просьба игрока (NetCodec.decode_snap_ask): чего у него нет — в очередь.
	func asked(d: Dictionary, now: int) -> void:
		asked_ms = now
		if done:
			return
		if bool(d["done"]):
			confirmed = true
			finish()
			return
		if _at < _queue.size():
			return   # первый проход ещё идёт
		_queue.clear()
		_at = 0
		var known: bool = int(d["after"]) == after and int(d["parts"]) == count
		var have: PackedByteArray = d["have"]
		for i in count:
			if known and have[i >> 3] & (1 << (i & 7)) != 0:
				continue
			if now - _sent_ms[i] >= RESEND_MS:
				_queue.append(i)

	## Кадры к отправке сейчас — не больше limit.
	func take(limit: int, now: int) -> Array[PackedByteArray]:
		var out: Array[PackedByteArray] = []
		while out.size() < limit and _at < _queue.size():
			var i: int = _queue[_at]
			_at += 1
			_sent_ms[i] = now
			sent += 1
			out.append(NetCodec.encode_snap_part(want, after, i, count, bytes.size(),
					bytes.slice(i * PART_BYTES, (i + 1) * PART_BYTES)))
		return out

	func finish() -> void:
		done = true
		bytes = PackedByteArray()
		_queue.clear()
		_at = 0
