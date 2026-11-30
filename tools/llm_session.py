"""Клиент файлового протокола llm_play.gd. Один экземпляр управляет одним героем."""
import json
import os
from pathlib import Path
import subprocess
import time


class PlayerSession:
    def __init__(self, godot, project, directory, *, nick, look, role="single",
                 seed=31337, port=24700, movie=False, fps=30, resolution="1280x720",
                 harness="res://tools/llm_play.gd"):
        self.directory = Path(directory).resolve()
        self.directory.mkdir(parents=True, exist_ok=False)
        self.seq = 0
        self.log = self.directory / "godot.log"
        # В Windows _console.exe — обёртка, которая оставляет движок жить после kill().
        executable = Path(godot)
        if executable.name.endswith("_console.exe"):
            engine = executable.with_name(executable.name.removesuffix("_console.exe") + ".exe")
            if engine.is_file():
                godot = str(engine.resolve())
        cmd = [godot, "--path", str(Path(project).resolve()), "--audio-driver", "Dummy",
               "--log-file", str(self.log)]
        if movie:
            cmd += ["--rendering-method", "gl_compatibility", "--resolution", resolution,
                    "--write-movie", str(self.directory / "take.avi"), "--fixed-fps", str(fps)]
        else:
            cmd += ["--headless"]
            if role == "single":
                cmd += ["--fixed-fps", str(fps)]
        cmd += ["--script", str(harness), "--", f"--mp={role}",
                f"--nick={nick}", f"--look={look}", f"--seed={seed}", f"--port={port}",
                f"--res={resolution}", f"--io={self.directory.as_posix()}"]
        if role == "single":
            cmd.append("--step")
        # Движок пишет логи и тестовый профиль в каталог этого дубля.
        env = {**os.environ, "APPDATA": str(self.directory), "XDG_DATA_HOME": str(self.directory)}
        with (self.directory / "console.log").open("wb") as log:
            self.process = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT, env=env)

    def wait(self, filename, predicate=bool, timeout=120):
        path = self.directory / filename
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.process.poll() is not None:
                break
            try:
                value = json.loads(path.read_bytes())
                if predicate(value):
                    return value
            except (FileNotFoundError, PermissionError, json.JSONDecodeError):
                pass
            time.sleep(0.02)
        console = (self.directory / "console.log").read_text(encoding="utf-8", errors="replace")
        raise RuntimeError(f"Нет ожидаемого {filename}, seq={self.seq}. {self.log}\n{console[-1800:]}")

    def status(self):
        return self.wait("status.json", lambda s: "player" in s)

    def submit(self, actions, **fields):
        self.seq += 1
        tmp = self.directory / "cmd.tmp"
        tmp.write_text(json.dumps({"seq": self.seq, "actions": actions, **fields}), encoding="utf-8")
        deadline = time.monotonic() + 3
        while True:
            try:
                tmp.replace(self.directory / "cmd.json")
                return self.seq
            except PermissionError:
                if time.monotonic() > deadline:
                    raise
                time.sleep(0.02)

    def result(self):
        ack = self.wait("ack.json", lambda a: a["seq"] == self.seq)
        return ack, ack["status"]

    def play(self, actions, **fields):
        self.submit(actions, **fields)
        return self.result()

    def close(self):
        if self.process.poll() is None:
            try:
                self.submit([], quit=True)
                self.process.wait(timeout=12)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()
                raise RuntimeError(f"Движок не завершил запись: {self.log}")
        if self.process.returncode:
            raise RuntimeError(f"Godot завершился с кодом {self.process.returncode}: {self.log}")
