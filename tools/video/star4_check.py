"""Проверки съёмки «Звёздного зёрнышка 4». Результаты пишутся только в .work/star4/probe.

    python3 tools/video/star4_check.py timings                # после сборки обоих вариантов
    python3 tools/video/star4_check.py captions --view tall   # реплики и их длительность
    python3 tools/video/star4_check.py frames tower крючок 0 120 204
    python3 tools/video/star4_check.py mix --view wide
    python3 tools/video/star4_check.py words b05 y04          # дополнительно нужен faster-whisper
    python3 tools/video/star4_check.py heard --view wide      # то же по готовому звуку: слышна ли речь поверх музыки

Всё, кроме heard, — проверки третьей части (star3_check.py), наведённые на четвёртую.
"""
import difflib
import re
import sys

import star4_motion as M4  # первым: он настраивает общие модули на четвёртую часть
import star3_check as C3
import star4_voice as V4

D3 = M4.D4.D3
CLEAR = 0.7                      # похожесть распознанного на текст, ниже которой реплику стоит переслушать


def letters(text):
    return re.sub(r"[^а-я ]", "", text.lower().replace("ё", "е")).strip()


def heard(view):
    """Распознать каждую реплику в готовом звуке ролика и сравнить с тем, что должно звучать."""
    from faster_whisper import WhisperModel
    M4.M3.setup()
    cue = C3.S.Cue(view)
    begins = dict(cue.voice)
    if view == "wide":                       # перед фильмом — крючок и заставка, после — призыв
        line = M4.timeline(cue)
        begins = {key: line["film"] + at for key, at in begins.items()}
        begins |= {"yt_hook": M4.HOOK_VOICE, "yt_outro": line["segs"][-1].t0 + M4.OUTRO_VOICE}
    sound = C3.S.load(M4.OUT / f"{M4.NAMES[view]}.wav", "aresample=16000", "aformat=channel_layouts=mono")
    rate = C3.S.SR
    model = WhisperModel("small", device="cpu", compute_type="int8", download_root=str(C3.OUT.parent / "asr"))
    weak = []
    for key, begin in begins.items():
        a, b = begin - 0.25, begin + D3.DUR[key] + 0.35
        piece = sound[max(0, int(a * rate)):int(b * rate)].astype("float32")
        parts, _info = model.transcribe(piece[::rate // 16000], language="ru", beam_size=5)
        got = " ".join(part.text.strip() for part in parts)
        want = M4.LINES[key][2]
        alike = difflib.SequenceMatcher(None, letters(want), letters(got)).ratio()
        weak += [key] if alike < CLEAR else []
        print(f"{key}  {alike:4.2f}  {want}\n{'':11s}{got}", flush=True)
    print(f"Реплик — {len(begins)}, стоит переслушать: {', '.join(weak) or 'ни одной'}")


C3.OUT = D3.BASE.parent / "probe"
C3.V = V4
C3.__doc__ = __doc__

if __name__ == "__main__":
    if sys.argv[1:2] == ["heard"]:
        heard(sys.argv[sys.argv.index("--view") + 1] if "--view" in sys.argv else "wide")
    else:
        C3.main()
