"""Сводка дневников сессий сервера — показатели тестовой аудитории (#1481, docs/server.md).

Сервер пишет строку JSON на каждую сессию игрока в user://diary/sessions.jsonl (ServerDiary).
Здесь — что из них видно про всех сразу:

  * игроков (по метке — хэшу uid; без метки — по нику), сессий, часов игры;
  * длина сессии: медиана, среднее, 90 % сессий короче;
  * кто вернулся: на следующий день после первого и в течение недели;
  * на что уходит время у всех (занятия) и где бывают (места);
  * что строят, ставят, копают, делают, с кем говорят;
  * какая доля игроков что впервые взяла в лапы (воронка вещей);
  * гибели по причинам;
  * таблица по игрокам: сессий, время, любимое занятие, первый и последний день.

    python3 -B tools/server/diary_report.py sessions.jsonl [ещё.jsonl …] [--out report.md]

На сервере файл лежит в папке данных игры: ~/.local/share/godot/app_userdata/Мур-Глитч/diary/.
У сервера на Rust — в его папке миров (--folder), тоже в diary/. Поля и метки те же, файлы читаются вместе.
"""
import argparse
import json
import statistics
import sys
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

CAUSES = {"fall": "упал с высоты", "lava": "лава", "drown": "утонул", "shadow": "тени", "ninja": "ниндзя",
          "worm": "Большой червь", "giant": "Большой Мур", "": "причина неизвестна"}
KIND_TITLES = [("build", "Постройки"), ("place", "Блоки"), ("dig", "Копали"), ("chop", "Рубили"),
               ("craft", "Делали"), ("plant", "Сажали"), ("eat", "Ели"), ("kill", "Теней рассеяно"),
               ("fish", "Откуда рыбки")]
TOP = 10


def load(paths):
    """Записи из файлов; битые строки пропускаются (их число — во втором значении)."""
    records, bad = [], 0
    for path in paths:
        for line in Path(path).read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except ValueError:
                bad += 1
                continue
            if isinstance(rec, dict) and int(rec.get("sec", 0)) > 0:
                records.append(rec)
            else:
                bad += 1
    return records, bad


def player_of(rec):
    key = str(rec.get("key", ""))
    return key if key else "ник:" + str(rec.get("who", "?"))


def day_of(stamp):
    return datetime.fromtimestamp(int(stamp), tz=timezone.utc).date()


def clock(sec):
    sec = int(round(sec))
    if sec >= 3600:
        return f"{sec // 3600}:{sec % 3600 // 60:02d}:{sec % 60:02d}"
    return f"{sec // 60}:{sec % 60:02d}"


def percent(part, whole):
    return f"{round(100.0 * part / whole)} %" if whole else "—"


def returns(records):
    """Доли игроков, вернувшихся назавтра после первого дня и в течение недели (2–7 день)."""
    days = defaultdict(set)
    for rec in records:
        days[player_of(rec)].add(day_of(rec.get("from", 0)))
    players = len(days)
    next_day = week = 0
    for seen in days.values():
        first = min(seen)
        later = {(d - first).days for d in seen}
        if 1 in later:
            next_day += 1
        if any(1 <= gap <= 7 for gap in later):
            week += 1
    return players, next_day, week


def summary(records, bad=0):
    lines = ["# Дневники сессий: показатели", ""]
    if not records:
        lines.append("Записей нет.")
        return "\n".join(lines) + "\n"
    players = {player_of(r) for r in records}
    total = sum(int(r["sec"]) for r in records)
    lengths = sorted(int(r["sec"]) for r in records)
    p90 = lengths[min(len(lengths) - 1, int(round(0.9 * (len(lengths) - 1))))]
    first = min(int(r.get("from", 0)) for r in records)
    last = max(int(r.get("to", r.get("from", 0))) for r in records)
    lines += [
        f"- игроков: **{len(players)}**, сессий: **{len(records)}**, игры всего: **{clock(total)}**",
        f"- с {day_of(first)} по {day_of(last)}" + (f"; битых строк: {bad}" if bad else ""),
        f"- сессия: медиана **{clock(statistics.median(lengths))}**, среднее {clock(statistics.mean(lengths))},"
        f" 90 % сессий короче {clock(p90)}",
    ]
    n, next_day, week = returns(records)
    lines.append(f"- вернулись назавтра: **{percent(next_day, n)}** ({next_day} из {n}),"
                 f" в течение недели: **{percent(week, n)}** ({week} из {n})")
    lines.append("")

    acts = Counter()
    areas = Counter()
    for r in records:
        acts.update({k: int(v) for k, v in r.get("activity", {}).items()})
        areas.update({k: int(v) for k, v in r.get("areas", {}).items()})
    act_total = sum(acts.values())
    lines += ["## На что уходит время", "", "| занятие | время | доля |", "|---|---|---|"]
    for name, sec in acts.most_common():
        lines.append(f"| {name} | {clock(sec)} | {percent(sec, act_total)} |")
    lines.append("")
    area_total = sum(areas.values())
    lines += ["## Где бывают", "", "| место | время | доля |", "|---|---|---|"]
    for name, sec in areas.most_common(TOP):
        lines.append(f"| {name} | {clock(sec)} | {percent(sec, area_total)} |")
    lines.append("")

    lines += ["## Что делают", ""]
    for kind, title in KIND_TITLES:
        counts = Counter()
        who = defaultdict(set)
        for r in records:
            for name, n_ in r.get("did", {}).get(kind, {}).items():
                counts[name] += int(n_)
                who[name].add(player_of(r))
        if not counts:
            continue
        top = ", ".join(f"{name} ×{n_} ({len(who[name])} игр.)" for name, n_ in counts.most_common(TOP))
        lines.append(f"- **{title}:** {top}")
    talked = Counter()
    for r in records:
        talked.update({k: int(v) for k, v in r.get("talked", {}).items()})
    if talked:
        lines.append("- **Говорили:** " + ", ".join(f"{k} ×{v}" for k, v in talked.most_common(TOP)))
    lines.append("")

    got = defaultdict(set)
    for r in records:
        for item in r.get("firsts", []):
            if isinstance(item, list) and len(item) == 2:
                got[str(item[1])].add(player_of(r))
    if got:
        lines += ["## Что впервые попало в лапы — доля игроков", "", "| вещь | игроков | доля |", "|---|---|---|"]
        for name, who in sorted(got.items(), key=lambda kv: (-len(kv[1]), kv[0]))[:15]:
            lines.append(f"| {name} | {len(who)} | {percent(len(who), len(players))} |")
        lines.append("")

    deaths = Counter()
    for r in records:
        deaths.update({CAUSES.get(k, k): int(v) for k, v in r.get("deaths", {}).items()})
    if deaths:
        hours = total / 3600.0
        lines += ["## Гибели", "",
                  f"Всего {sum(deaths.values())}, на час игры — {sum(deaths.values()) / hours:.1f}: "
                  + ", ".join(f"{k} ×{v}" for k, v in deaths.most_common()), ""]

    lines += ["## По игрокам", "", "| игрок | сессий | время | любимое занятие | первый день | последний день |",
              "|---|---|---|---|---|---|"]
    by_player = defaultdict(list)
    for r in records:
        by_player[player_of(r)].append(r)
    for key, recs in sorted(by_player.items(), key=lambda kv: -sum(int(r["sec"]) for r in kv[1])):
        nick = str(recs[-1].get("who", "?")) or "?"
        fav = Counter()
        for r in recs:
            fav.update({k: int(v) for k, v in r.get("activity", {}).items() if k != "стоял"})
        best = fav.most_common(1)[0][0] if fav else "—"
        lines.append(f"| {nick} | {len(recs)} | {clock(sum(int(r['sec']) for r in recs))} | {best} |"
                     f" {day_of(min(int(r.get('from', 0)) for r in recs))} | {day_of(max(int(r.get('from', 0)) for r in recs))} |")
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description="Сводка дневников сессий сервера (#1481)")
    parser.add_argument("files", nargs="+", help="sessions.jsonl (можно несколько, и .old тоже)")
    parser.add_argument("--out", help="записать сводку в файл, а не на экран")
    args = parser.parse_args(argv)
    records, bad = load(args.files)
    text = summary(records, bad)
    if args.out:
        Path(args.out).write_text(text, encoding="utf-8")
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
