"""Проба сервера: поднять, пустить котиков, остановить сигналом, поднять снова и остановить файлом. Потом — тот же мир
домом вселенной, а за ним сервер, у которого замер диск. Потом — разговор: реплики читает настоящая служба
tools/server/moderator.py, подставная у неё только модель. В конце — новая версия на место прежней (renew_smoke.py) и набор
для наших миров (kit_smoke.py).

    python3 -B engine/server/smoke.py <mur-server> <visitors>

`visitors` — пример из этого крейта: котики, которые бегают, копают и говорят.
"""
import json
import os
import pathlib
import re
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time

TOOLS = pathlib.Path(__file__).resolve().parents[2] / "tools" / "server"
sys.path.insert(0, str(TOOLS))

import kit_smoke  # noqa: E402
import moderator  # noqa: E402
import renew_smoke  # noqa: E402

# Так останавливают службы и контейнеры. В Windows такого сигнала нет: там окно закрывают, а в консоли жмут Ctrl+C.
STOP = signal.CTRL_BREAK_EVENT if os.name == "nt" else signal.SIGTERM
PORT = 25642
# По этим строкам о сервере судят и наши службы (tools/server).
READY = r"^СЕРВЕР: «Проба» ждёт игроков на порту %d \(мест 8\)$" % PORT
HEALTH = r"^СЕРВЕР: игроков \d+/8 · такт ср .* · тактов (\d+)\.\d/с · .* · смена \d+$"


class Server:
    """Сервер в своей папке. Журнал читаем из файла: так видно и то, что сказано в последний миг."""

    def __init__(self, program, folder, *flags):
        self.log = folder / "журнал.txt"
        self.output = self.log.open("a", encoding="utf-8")
        self.from_byte = self.log.stat().st_size
        self.process = subprocess.Popen(
            [program, f"--server={PORT}", "--mp-bind=127.0.0.1", "--name=Проба", "--max=8", "--seed=31337",
             f"--folder={folder}", "--server-stats=2", *flags],
            stdout=self.output, stderr=subprocess.STDOUT,
            # Иначе сигнал в Windows получила бы и сама проба.
            creationflags=getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0))
        self.wait(READY)

    def text(self):
        with self.log.open("rb") as log:
            log.seek(self.from_byte)
            return log.read().decode("utf-8", "replace")

    def wait(self, pattern, seconds=30):
        end = time.time() + seconds
        while time.time() < end:
            found = re.search(pattern, self.text(), re.M)
            if found:
                return found
            time.sleep(0.1)
        raise SystemExit(f"в журнале нет «{pattern}»:\n{self.text()}")

    def interrupt(self):
        self.process.send_signal(STOP)

    def fail(self, why):
        """Что-то не так: показать журнал, пока папка с ним цела."""
        code = self.process.poll()
        self.process.kill()
        self.process.wait()
        self.output.close()
        raise SystemExit(f"{why}. Сервер: код {code}, журнал:\n{self.text()}")

    def finish(self, stop):
        """Попросить остановиться: он всех предупредит, запишет мир и выйдет сам."""
        stop()
        code = self.process.wait(timeout=20)
        self.output.close()
        if code or "СЕРВЕР: мир записан, выхожу" not in self.text():
            raise SystemExit(f"код {code}, журнал:\n{self.text()}")


def knock(build):
    """Постучаться, как игра этой версии (Packet::Knock), и услышать ответ."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as wire:
        wire.settimeout(5)
        wire.sendto(b"MG\x02" + (7).to_bytes(4, "little") + build.to_bytes(4, "little"), ("127.0.0.1", PORT))
        return wire.recv(100)


def model(_settings, messages):
    """Вместо модели: судит по слову, поэтому проба не зависит ни от сети, ни от ключа."""
    rules, asked = messages[0]["content"], messages[1]["content"]
    if rules == moderator.load_retell_policy():
        answer = {"say": "не трогай мою ферму, мяу"}
    elif "НОВАЯ реплика:" in asked:
        line = asked.split("НОВАЯ реплика:")[1]
        category = "bullying" if "никто не играет" in line else "rude" if "криворукий" in line else ""
        answer = {"v": "bad", "category": category, "confidence": 0.9} if category else {"v": "ok"}
    else:
        answer = {"violations": []}
    return moderator.Reply(json.dumps(answer, ensure_ascii=False))


def talk(program, visitors):
    """Обычную реплику слышно словами, обидную — мурчанием, грубую по делу — пересказом."""
    said = ["пойдём копать руду", "уходи, с тобой никто не играет", "ты совсем криворукий, не трогай мою ферму"]
    with tempfile.TemporaryDirectory() as folder:
        folder = pathlib.Path(folder)
        server = Server(program, folder)
        settings = moderator.Settings(links=folder, key="проба", mode="act")
        policies = moderator.load_policy(), moderator.load_line_policy(), moderator.load_retell_policy()
        service = threading.Thread(target=moderator.run_forever, args=(settings, *policies, model), daemon=True)
        service.start()
        # Сервер узнаёт о службе из её файла, а служба о мире — из окна, которое он пишет сразу.
        time.sleep(4)
        guests = subprocess.run([visitors, f"127.0.0.1:{PORT}", "2", "18", *said], stdout=subprocess.PIPE,
                                check=True, timeout=60)
        heard = re.findall(r"^(слышно|поправка) (\d+): (.*?)\r?$", guests.stdout.decode("utf-8"), re.M)
        server.finish((folder / "server_stop").touch)
        print(server.text(), *heard, sep="\n")
        # На медленной машине ответ службы приходит позже срока: реплику уже услышали, и следом сервер шлёт поправку.
        # Это законный исход, поэтому судим по последнему, что осталось в окне разговора.
        assert [n for kind, n, _ in heard if kind == "слышно"] == ["1", "2", "3"], heard
        last = {n: words for _, n, words in heard}
        assert last["1"] == said[0] and last["3"] == "не трогай мою ферму, мяу", heard
        assert re.fullmatch(r"((мяу|мур|мрр|фыр|мяф) ?){6}", last["2"]), heard
        assert "травля. Реплика замурлыкана" in server.text(), server.text()
        assert "грубость. Реплика пересказана" in server.text(), server.text()
        # В журнал сервера слова детей не попадают.
        assert not any(words in server.text() for words in said), server.text()


def universe(program, visitors):
    """Мир сервера с одним краем становится домом вселенной и остаётся им после перезапуска."""
    with tempfile.TemporaryDirectory() as folder:
        folder = pathlib.Path(folder)
        for flags in ["--universe=off"], [], []:
            server = Server(program, folder, *flags)
            subprocess.run([visitors, f"127.0.0.1:{PORT}", "2", "4"], check=True, timeout=60)
            if not flags:
                server.wait(r"^ВСЕЛЕННАЯ: края — «Мурград». Остальные откроет котолёт$")
            server.wait(r"^СЕРВЕР: никого нет, мир стоит до первого котика$")
            server.finish((folder / "server_stop").touch)
            print(server.text())
        assert "СЕРВЕР: продолжаю мир" in server.text(), server.text()


def stuck_disk(program, visitors):
    """Диск замер: список запретов входа — канал, из которого нечего прочесть. Гости доигрывают, будто ничего не было, а
    владелец узнаёт об этом из журнала."""
    with tempfile.TemporaryDirectory() as folder:
        folder = pathlib.Path(folder)
        server = Server(program, folder)
        bans = folder / "moderation" / "bans.json"
        os.mkfifo(bans)
        subprocess.run([visitors, f"127.0.0.1:{PORT}", "2", "16"], check=True, timeout=60)
        server.wait(r"^СЕРВЕР: диск не отвечает: ")
        bans.write_text("{}", encoding="utf-8")
        bans.unlink()
        server.wait(r"^СЕРВЕР: диск ответил через \d+ с$")
        server.finish((folder / "server_stop").touch)
        print(server.text())
        # Место кончилось, и журналу писаться некуда. Мир при этом живёт.
        with open("/dev/full", "wb") as full:
            mute = subprocess.Popen(
                [program, f"--server={PORT}", "--mp-bind=127.0.0.1", "--name=Проба", f"--folder={folder}"],
                stdout=full, stderr=full)
            time.sleep(1)
            subprocess.run([visitors, f"127.0.0.1:{PORT}", "1", "3"], check=True, timeout=60)
            (folder / "server_stop").touch()
            assert mute.wait(timeout=20) == 0, "без журнала сервер упал"


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    program, visitors = sys.argv[1:3]
    with tempfile.TemporaryDirectory() as folder:
        folder = pathlib.Path(folder)
        server = Server(program, folder)
        # Версий с номером ноль не бывает: игра узнаёт, что дело в ней, а владелец сервера — кого не впустили.
        assert knock(build=0) == b"MG\x03\x07\0\0\0\0", "чужой версии отвечают отказом"
        server.wait(r"^ДВЕРЬ: отказов 1 — у гостя другая версия игры$")
        guests = subprocess.run([visitors, f"127.0.0.1:{PORT}", "4", "10"], timeout=60)
        if guests.returncode:
            server.fail("гостей не пустили")
        rate = int(server.wait(HEALTH)[1])
        server.wait(r"^СЕРВЕР: никого нет, мир стоит до первого котика$")
        print(server.text())
        # Один котик ещё играет, когда приходит сигнал.
        guest = subprocess.Popen([visitors, f"127.0.0.1:{PORT}", "1", "30"], stderr=subprocess.DEVNULL)
        server.wait(r"(?s)мир стоит.*вошёл Пушок")
        server.finish(server.interrupt)
        guest.kill()

        world = folder / "Проба.mgw"
        assert "СЕРВЕР: пишу мир — остановка" in server.text(), server.text()
        written = world.stat().st_mtime_ns

        # Пустой мир после перезапуска продолжают, но не переписывают: срок отдыха не сбивается.
        server = Server(program, folder)
        assert "СЕРВЕР: продолжаю мир" in server.text(), server.text()
        time.sleep(1.1)
        server.finish((folder / "server_stop").touch)
        print(server.text())
        assert world.stat().st_mtime_ns == written, "пустой сервер переписал мир"

        # Сервер простоял трое суток: войти было нельзя, и хозяевам это время в срок не идёт.
        stamp = world.with_suffix(".alive")
        assert abs(int(stamp.read_text()) - time.time()) < 60, stamp.read_text()
        gone = int(time.time()) - 3 * 86_400 - 60
        stamp.write_text(str(gone))
        os.utime(world, (gone, gone))
        server = Server(program, folder)
        assert "СЕРВЕР: сервер стоял 3 дн. — это время в срок хозяев не идёт" in server.text(), server.text()
        server.finish((folder / "server_stop").touch)
        assert world.stat().st_mtime > gone + 86_400, "сроки сдвинулись, а мир не записан"
        assert rate >= 50, f"сервер отстаёт: {rate} тактов в секунду"
    universe(program, visitors)
    if hasattr(os, "mkfifo"):
        stuck_disk(program, visitors)
    talk(program, visitors)
    renew_smoke.main(Server, program, visitors, PORT)
    kit_smoke.main(program)


if __name__ == "__main__":
    main()
