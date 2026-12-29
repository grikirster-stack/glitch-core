"""Подписи шортсов по-русски: переносы строк и длинные реплики частями. Общее для физики, информатики,
робототехники, «Капитала», «Антенн» и «Ленина» (physics_shorts_motion.py, informatics_shorts_motion.py,
robotics_shorts_motion.py, capital_shorts_motion.py, antenna_shorts_motion.py, lenin_shorts_motion.py).

Сам вид подписи — кегль, табличка, место в кадре — в star_shorts_motion.py; здесь — то, как слова ложатся в строки.
Звук своей серии (…_shorts_score.py) импортируйте раньше: он переводит на неё сценарий и голоса.
"""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402
import star_shorts_motion as M  # noqa: E402

STICKY = {"А", "В", "И", "К", "О", "С", "У", "Я", "НЕ"}          # держатся за следующее слово


def words_of(text):
    """Слова подписи: тире держится за слово перед ним, короткие слова — за следующее (не висят на краю строки)."""
    words, glue = [], False
    for word in text.upper().split():
        if words and (glue or word in ("—", "–")):
            words[-1] += " " + word
        else:
            words.append(word)
        glue = word in STICKY
    return words


def fit(text, size=M.SIZE, room=M.RIGHT - M.LEFT):
    """Как в «Звёздном зёрнышке» (одна строка, если влезает кеглем ONE_LINE, иначе две поровну), но строки рвутся
    по-русски: тире не начинает строку, «и», «в», «не» не остаются в конце."""
    words = words_of(text)
    width = lambda line, px: M.E.font("black", px).getlength(line) + 20          # noqa: E731  (с обводкой)
    whole = " ".join(words)
    for px in range(size, min(size, M.ONE_LINE) - 1, -4):
        if width(whole, px) <= room:
            return [whole], px
    lines = [whole]
    for px in range(size, M.SMALLEST - 1, -4):
        if len(words) > 1:
            cut = min(range(1, len(words)),
                      key=lambda k: max(width(" ".join(words[:k]), px), width(" ".join(words[k:]), px)))
            lines = [" ".join(words[:cut]), " ".join(words[cut:])]
            if max(width(line, px) for line in lines) <= room:
                return lines, px
    return lines, M.SMALLEST


def split_rows(codes, split):
    """Длинные реплики — несколькими подписями подряд: split — ключ → [(секунда голоса, текст)].
    Без своей подписи (QUIET), вместо неё — части (EXTRA)."""
    quiet, extra = {}, {}
    for code in codes:
        _shots, said, _total = M.SS.script(code)
        for at, key, _actor in said:
            if key not in split:
                continue
            name, color = M.who(key)
            parts = split[key]
            end = at + ENV.duration(M.SD.VOICE / f"{key}.wav")
            quiet.setdefault(code, set()).add(key)
            for k, (start, text) in enumerate(parts):
                stop = at + parts[k + 1][0] - 0.05 if k + 1 < len(parts) else end
                extra.setdefault(code, []).append((at + start, stop, name, color, text))
    return quiet, extra
