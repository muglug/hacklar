"""Exercise the public front controller over HTTP on an ephemeral SQLite database."""
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

root = Path(__file__).resolve().parents[1]
hhvm = shutil.which(os.environ.get("HHVM_BIN", "hhvm"))
if not hhvm:
    raise SystemExit("Set HHVM_BIN to the HHVM executable")
repo_flags = ["-vRepo.Authoritative=true", f"-vRepo.Path={root / 'build/hhvm.hhbc'}", f"-vServer.SourceRoot={root}"]
with tempfile.TemporaryDirectory() as directory:
    env = dict(os.environ, DB_CONNECTION="sqlite", DB_DATABASE=directory + "/app.sqlite")
    subprocess.run([hhvm, *repo_flags, "artisan.hack", "migrate"], check=True, cwd=root, env=env)
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    command = [hhvm, "-m", "server", *repo_flags, "-vServer.Type=proxygen", "-vServer.IP=127.0.0.1",
               f"-vServer.Port={port}", "-vAdminServer.Port=0", "-vServer.ThreadCount=2",
               "-vServer.GlobalDocument=/example/public/index.php"]
    with tempfile.TemporaryFile(mode="w+") as log:
        server = subprocess.Popen(command, cwd=root, env=env, stdout=log, stderr=log)
        def request(path, data=None):
            req = Request(f"http://127.0.0.1:{port}{path}", data=json.dumps(data).encode() if data else None,
                          headers={"Content-Type": "application/json"})
            try:
                response = urlopen(req, timeout=3)
            except HTTPError as error:
                response = error
            with response:
                return response.status, json.load(response)
        try:
            deadline = time.monotonic() + 10
            while True:
                try:
                    assert request("/up") == (200, {"status": "ok"})
                    break
                except URLError:
                    if server.poll() is not None or time.monotonic() >= deadline:
                        raise
                    time.sleep(0.05)
            user = {"id": 1, "name": "Ada", "email": "ada@example.org"}
            row = dict(user, score=0, bio=None)
            assert request("/users", user) == (201, row)
            assert request("/users/1") == (200, row)
            assert request("/users?page=1") == (200, [{"id": 1, "name": "Ada"}])
            assert request("/users/999")[0] == 404
            print("HTTP create, list, model binding and 404 passed")
        except Exception:
            log.seek(0)
            print(log.read())
            raise
        finally:
            server.terminate()
            try:
                server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait()
