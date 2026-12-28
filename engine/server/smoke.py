"""Проба сервера: поднять, пустить котиков, остановить сигналом, поднять снова и остановить файлом.

    python3 -B engine/server/smoke.py <mur-server> <visitors>

`visitors` — пример из этого крейта: котики, которые бегают и копают.
"""
import pathlib
import re
import signal
import subprocess
import sys
import tempfile
import time

PORT = 25642
# По этим строкам о сервере судят и наши службы (tools/server).
READY = r"^СЕРВЕР: «Проба» ждёт игроков на порту %d \(мест 8\)$" % PORT
HEALTH = r"^СЕРВЕР: игроков \d+/8 · такт ср .* · тактов (\d+)\.\d/с · .* · смена \d+$"


class Server:
    """Сервер в своей папке. Журнал читаем из файла: так видно и то, что сказано в последний миг."""

    def __init__(self, program, folder):
        self.log = folder / "журнал.txt"
        self.output = self.log.open("a", encoding="utf-8")
        self.from_byte = self.log.stat().st_size
        self.process = subprocess.Popen(
            [program, f"--server={PORT}", "--mp-bind=127.0.0.1", "--name=Проба", "--max=8", "--seed=31337",
             f"--folder={folder}", "--server-stats=2"],
            stdout=self.output, stderr=subprocess.STDOUT)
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

    def finish(self, stop):
        """Попросить остановиться: он всех предупредит, запишет мир и выйдет сам."""
        stop()
        code = self.process.wait(timeout=20)
        self.output.close()
        if code or "СЕРВЕР: мир записан, выхожу" not in self.text():
            raise SystemExit(f"код {code}, журнал:\n{self.text()}")


def main():
    program, visitors = sys.argv[1:3]
    with tempfile.TemporaryDirectory() as folder:
        folder = pathlib.Path(folder)
        server = Server(program, folder)
        subprocess.run([visitors, f"127.0.0.1:{PORT}", "4", "10"], check=True, timeout=60)
        rate = int(server.wait(HEALTH)[1])
        server.wait(r"^СЕРВЕР: никого нет, мир стоит до первого котика$")
        print(server.text())
        # Один котик ещё играет, когда приходит сигнал.
        guest = subprocess.Popen([visitors, f"127.0.0.1:{PORT}", "1", "30"], stderr=subprocess.DEVNULL)
        server.wait(r"(?s)мир стоит.*вошёл Пушок")
        server.finish(lambda: server.process.send_signal(signal.SIGTERM))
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
        assert rate >= 50, f"сервер отстаёт: {rate} тактов в секунду"


if __name__ == "__main__":
    main()
