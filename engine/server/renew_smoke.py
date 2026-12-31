"""Проба самообновления (src/renew.rs): сервер узнаёт о новой версии, та играет на копии мира и встаёт на место прежней, а мир
идёт дальше. Потом — выпуск с чужой программой и версия, которая с копией справилась, а с настоящим миром не поднялась.

Зовёт её smoke.py. Вместо GitHub — сайт на этом же компьютере, а новая программа — та же самая под номером повыше: своего
номера у сборки из PR нет, поэтому, встав на место, она уже ни о чём не спрашивает.
"""
import http.server
import json
import os
import pathlib
import platform
import shutil
import subprocess
import sys
import threading

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "release"))

import release  # noqa: E402

IS_WINDOWS = os.name == "nt"
BUILD = "server-windows" if IS_WINDOWS else f"server-linux-{platform.machine()}"
OLD, NEW = "0.1.0", "0.2.0"


class Site:
    """Файл канала и архив с сервером, как их кладёт выпуск."""

    def __init__(self, folder):
        self.folder = folder
        handler = type("Handler", (http.server.SimpleHTTPRequestHandler,), {"log_message": lambda *_: None})
        serve = http.server.ThreadingHTTPServer(("127.0.0.1", 0), lambda *rest: handler(*rest, directory=str(folder)))
        self.address = f"http://127.0.0.1:{serve.server_address[1]}"
        threading.Thread(target=serve.serve_forever, daemon=True).start()

    def release(self, program):
        """Выпустить версию с такой программой."""
        name = "server.zip" if IS_WINDOWS else "server.tar.gz"
        files = [("mur-server.exe" if IS_WINDOWS else "mur-server", program, 0o755), ("Прочти меня.txt", b"", 0o644)]
        (release.zip_up if IS_WINDOWS else release.tar_up)(self.folder / name, files, 1_800_000_000)
        news = release.channel("grikirster-stack/glitch-core", NEW, {BUILD: self.folder / name})
        news["files"][BUILD]["url"] = f"{self.address}/{name}"
        release.write_channel(self.folder / "rust.json", news)


def main(server_of, program, visitors, port):
    if os.environ.get("MUR_VERSION"):
        print("Самообновление проверяют сборки без номера: своей версии и своего канала выпуск не назовёт")
        return
    program = pathlib.Path(program).resolve()
    # Не во временной папке: оттуда программу открывают прямо из архива, и обновлять её незачем.
    folder = program.parent / "renew-smoke"
    shutil.rmtree(folder, ignore_errors=True)
    (folder / "site").mkdir(parents=True)
    site = Site(folder / "site")
    own = folder / program.name

    def start(name, *flags):
        shutil.copy2(program, own)
        (folder / name).mkdir()
        return server_of(own, folder / name, f"--version={OLD}", f"--channel={site.address}/rust.json", *flags)

    def visit():
        subprocess.run([visitors, f"127.0.0.1:{port}", "2", "4"], check=True, timeout=60)

    def finish(server, stop=None):
        """Мир жив, а рядом с программой и миром не осталось ничего лишнего."""
        visit()
        server.finish(stop or (server.log.parent / "server_stop").touch)
        print(server.text())
        assert not (server.log.parent / ".mur-renew").exists()
        # Windows отдаёт файл прежней программы, только когда закроется окно.
        extra = [path.name for path in folder.iterdir() if path.is_file() and path != own and ".old" not in path.name]
        assert not extra, extra

    # Хвост программе не мешает, а отличить новую от прежней по нему можно.
    good = program.read_bytes() + b"new"
    site.release(good)
    server = start("good")
    server.wait(rf"^СЕРВЕР: версия {OLD}, новую поставлю сам, когда в мире никого")
    server.wait(rf"^ОБНОВЛЕНИЕ: {NEW} справилась с копией мира, отдаю ей настоящий$", 90)
    server.wait(r"(?s)мир записан, выхожу.*продолжаю мир из.*ждёт игроков на порту.*^ОБНОВЛЕНИЕ: сервер обновился$")
    assert own.read_bytes() == good, "на месте прежняя программа"
    assert list((folder / "good").glob("*.history/*-до-обновления.mgw")), "мир перед обновлением не отложен"
    # Служба знает сервер по номеру процесса: сигнал и теперь находит того, кто держит мир.
    finish(server, server.interrupt)

    other = r"C:\Windows\System32\where.exe" if IS_WINDOWS else "/bin/false"
    site.release(pathlib.Path(other).read_bytes())
    server = start("other")
    server.wait(rf"^ОБНОВЛЕНИЕ: версия {NEW} не подошла: .*\. Остаюсь на {OLD}$", 90)
    finish(server)

    # Новая версия забыла флаг, без которого проба обходится: у копии мира соседей нет.
    forgetful = program.read_bytes().replace(b"--link-a", b"--link-o")
    own.write_bytes(forgetful)
    said = subprocess.run([own, "--link-addr=a.b:1", "--max=0"], capture_output=True, stdin=subprocess.DEVNULL, timeout=20)
    if "--link-addr" not in said.stderr.decode("utf-8"):
        print("На этом процессоре флаг спрятан в самих командах: возврат прежней версии проверят на остальных")
    else:
        site.release(forgetful)
        server = start("forgetful", "--link-addr=a.b:1")
        server.wait(r"(?s)^СЕРВЕР: не поднялся\. неподдерживаемый флаг.*^ОБНОВЛЕНИЕ: возвращаю прежнюю версию$", 90)
        server.wait(rf"^ОБНОВЛЕНИЕ: версия {NEW} не поднялась, мир снова держит прежняя$")
        assert own.read_bytes() == program.read_bytes(), "на месте не прежняя программа"
        finish(server)
    shutil.rmtree(folder, ignore_errors=True)
