"""Exercise the public front controller over HTTP on an ephemeral SQLite database."""
from accounts import exercise_accounts
from concurrent.futures import ThreadPoolExecutor
from email import policy
from email.parser import BytesParser
from email.utils import formatdate
import base64
import http.client
import hashlib
import hmac
import json
import os
import re
import sqlite3
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Event, Thread
import shutil
import socket
import subprocess
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
from urllib.parse import urlencode

root = Path(__file__).resolve().parents[1]
hhvm = shutil.which(os.environ.get("HHVM_BIN", "hhvm"))
if not hhvm:
    raise SystemExit("Set HHVM_BIN to the HHVM executable")
repo_flags = ["-vRepo.Authoritative=true", f"-vRepo.Path={root / 'build/hhvm.hhbc'}", f"-vServer.SourceRoot={root}"]

def exercise_local_fixture(document, make_request, check_response):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    command = [hhvm, "-m", "server", *repo_flags, "-vServer.Type=proxygen",
               "-vServer.IP=127.0.0.1", f"-vServer.Port={port}",
               "-vAdminServer.Port=0", "-vServer.ThreadCount=2",
               f"-vServer.GlobalDocument=/tests/{document}.hack"]
    request = make_request(f"http://127.0.0.1:{port}")
    with tempfile.TemporaryFile(mode="w+") as log:
        server = subprocess.Popen(command, cwd=root, stdout=log, stderr=log)
        try:
            deadline = time.monotonic() + 10
            while True:
                try:
                    with urlopen(request, timeout=3) as response:
                        check_response(response)
                    return
                except URLError as error:
                    if isinstance(error, HTTPError) or server.poll() is not None or time.monotonic() >= deadline:
                        log.seek(0)
                        raise AssertionError(log.read()) from error
                    time.sleep(0.05)
        finally:
            server.terminate()
            server.wait(timeout=10)

def exercise_multipart_input():
    boundary = "larahack-multipart-input"
    parts = []
    for name, value in [("rows[blank]", "  "), ("rows[kept]", "typed value")]:
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n{value}\r\n')
    for name, filename in [("rows[blank]", "blank.txt"), ("rows[kept]", "kept.txt"), ("list[]", "list.txt")]:
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; filename="{filename}"\r\n\r\ncontent\r\n')
    # A 1x1 PNG for the image and dimension rules.
    png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")
    parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="avatar"; filename="avatar.png"\r\n\r\n' + png.decode("latin-1") + "\r\n")
    parts.append(f"--{boundary}--\r\n")
    def make_request(base):
        return Request(base + "/?page=2", data="".join(parts).encode("latin-1"),
                       headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})
    def check_response(response):
        assert json.load(response) == {"ok": True}
    exercise_local_fixture("request_multipart", make_request, check_response)

def exercise_response_trait():
    def check_response(response):
        assert response.status == 202 and response.read() == b"first second"
        assert response.headers.get_all("X-Sequence") == ["direct", "two", "three"]
        assert response.headers.get_all("X-Replaced") == ["current"]
        assert response.headers.get_all("X-Direct-Removal") is None
        assert response.headers.get_all("X-Typed-Removal") is None
        secret, clear, expired = response.headers.get_all("Set-Cookie")
        assert secret.startswith("secret=") and not secret.startswith("secret=encrypted;")
        assert clear == "clear=visible; Path=/"
        assert expired.startswith("expired=") and "; Path=/fixture;" in expired and "; Max-Age=0" in expired
    exercise_local_fixture("response_trait", lambda base: Request(base + "/"), check_response)

def exercise_health_route():
    def make_request(base):
        return Request(base + "/probe?check=1", headers={"Accept": "application/json", "X-Down": "1"})

    def check_response(response):
        assert response.status == 200 and json.load(response) == {"status": "up"}
        assert response.headers["X-Diagnoses"] == "1" and response.headers["X-Diagnostic-Reports"] == "0"
        base = response.geturl().split("/probe", 1)[0]

        def probe(path, headers, method="GET"):
            request = Request(base + path, headers=headers, method=method)
            try:
                return urlopen(request, timeout=3)
            except HTTPError as error:
                return error

        for path in ("/work", "/probe/other"):
            with probe(path, {"X-Down": "1"}) as blocked:
                assert blocked.status == 503 and json.load(blocked) == {"message": "maintenance"}
                assert "X-Diagnoses" not in blocked.headers
        with probe("/probe", {"X-Down": "1"}, "HEAD") as head:
            assert head.status == 200 and head.read() == b"" and head.headers["X-Diagnoses"] == "1"
        with probe("/probe", {"Accept": "text/html"}) as page:
            assert page.status == 200 and b"Application up" in page.read()
        with probe("/probe", {"Accept": "application/json", "X-Fail": "1"}) as degraded:
            assert degraded.status == 500 and json.load(degraded) == {"status": "down"}
            assert degraded.headers["X-Diagnoses"] == "1" and degraded.headers["X-Diagnostic-Reports"] == "1"
        with probe("/probe", {"Accept": "text/html", "X-Fail": "1"}) as page:
            body = page.read()
            assert page.status == 500 and b"Application experiencing problems" in body
            assert b"diagnostic private detail" not in body
        with probe("/probe", {"Accept": "application/json", "X-Fail": "1", "X-Debug": "1"}) as debug:
            assert debug.status == 500 and json.load(debug)["message"] == "diagnostic private detail"

    exercise_local_fixture("health_check", make_request, check_response)

exercise_health_route()
exercise_response_trait()
exercise_multipart_input()

with tempfile.TemporaryDirectory() as directory:
    env = dict(os.environ, DB_CONNECTION="sqlite", DB_DATABASE=directory + "/app.sqlite",
               SESSION_DRIVER="database", SESSION_DATABASE_METADATA="true")
    env.pop("APP_NAME", None)
    env["EXAMPLE_PASSWORD_HASH"] = "$2y$04$aMyXIlpYcHDg5hNza2e8duK7jkWKHWiJ7vOovLFLT2/gfo.nYERCO"
    mailbox = Path(directory) / 'mail'
    mailbox.mkdir(mode=0o700)
    env['MAIL_DIRECTORY'] = str(mailbox)
    env['MAIL_MAILER'] = 'file'
    assets = Path(directory) / "assets"
    assets.mkdir()
    (assets / "assets/chunks").mkdir(parents=True)
    (assets / "manifest.json").write_text(json.dumps({
        "resources/js/app.tsx": {"file": "assets/chunks/app-test.js", "css": ["app-test.css"]},
    }))
    (assets / "assets/chunks/app-test.js").write_text("export {};")
    (assets / "app-test.css").write_text("body{}")
    (assets / "assets/private.js").write_text("unlisted file")
    env["ASSET_DIRECTORY"] = str(assets)
    env["MAINTENANCE_DIRECTORY"] = directory
    env["STORAGE_ROOT"] = directory
    env["STORAGE_UPLOAD_LIMIT"] = "1048576"
    def artisan(*args, data=None, timeout=None):
        return subprocess.check_output(
            [hhvm, *repo_flags, "artisan.hack", *args],
            cwd=root, env=env, input=data, timeout=timeout,
        )

    env.update(LOG_CHANNEL="stderr,daily", LOG_FORMAT="json", LOG_DAILY_FORMAT="text",
               LOG_DIRECTORY=str(Path(directory) / "logs"))
    artisan("migrate:install")
    assert re.search(rb"012_form_flash \.+ Pending", artisan("migrate:status"))
    artisan("migrate", "--force")
    assert re.search(rb"012_form_flash \.+ \[1\] Ran", artisan("migrate:status"))
    log = next((Path(directory) / "logs").glob("laravel-*.log")).read_text()
    assert 'level=info message="Command completed"' in log and '"command":"migrate"' in log
    del env["LOG_CHANNEL"]
    artisan("storage:put", "test.txt", "disk contents")
    assert artisan("storage:get", "test.txt") == b"disk contents"
    assert json.loads(artisan("storage:stat", "test.txt"))["size"] == len(b"disk contents")
    assert "test.txt" in json.loads(artisan("storage:list", "--recursive"))
    artisan("storage:copy", "test.txt", "copy.txt")
    artisan("storage:move", "copy.txt", "child/moved.txt")
    assert artisan("storage:get", "child/moved.txt") == b"disk contents"
    assert artisan("storage:get", "copy.txt") == b""
    artisan("storage:delete", "child/moved.txt")
    artisan("storage:delete", "test.txt")
    assert artisan("storage:get", "test.txt") == b""
    artisan("storage:mkdir", "exports/empty")
    data = bytes(range(256)) * 2048
    artisan("storage:write", "exports/binary.data", data=data)
    assert artisan("storage:get", "exports/binary.data") == data
    assert json.loads(artisan("storage:is-directory", "exports")) is True
    assert json.loads(artisan("storage:list", "exports", "--directories")) == ["exports/empty"]
    assert json.loads(artisan("storage:list", "exports", "--recursive")) == ["exports/binary.data"]
    (Path(directory) / "exports" / "link").symlink_to(Path(directory) / "child", target_is_directory=True)
    artisan("storage:rmdir", "exports")
    assert json.loads(artisan("storage:is-directory", "exports")) is False
    assert (Path(directory) / "child").is_dir()
    fallback = Path(directory) / "public-disk"
    fallback.mkdir()
    (fallback / "migrating").write_bytes(b"legacy")
    env.update(FILESYSTEM_DISK="read-through", FILESYSTEM_PRIMARY="local",
               FILESYSTEM_FALLBACK="public", FILESYSTEM_PUBLIC_ROOT=str(fallback))
    assert artisan("storage:public-url", "migrating").decode().strip().endswith("/storage/migrating")
    assert not (Path(directory) / "migrating").exists()
    assert artisan("storage:get", "migrating") == b"legacy"
    assert (Path(directory) / "migrating").read_bytes() == b"legacy"
    artisan("storage:put", "migrating", "current")
    assert artisan("storage:get", "migrating") == b"current"
    assert (fallback / "migrating").read_bytes() == b"legacy"
    artisan("storage:delete", "migrating")
    assert not (fallback / "migrating").exists()
    assert artisan("storage:get", "migrating") == b""
    del env["FILESYSTEM_DISK"]
    env["FILESYSTEM_ENCRYPT"] = "1"
    key_command = [hhvm, *repo_flags, "artisan.hack"]
    cipher_key = subprocess.check_output(
        [*key_command, "--no-interaction", "key:generate"],
        cwd=root,
        env=dict(env, APP_CIPHER="AES-128-CBC"),
    ).strip()
    assert cipher_key.startswith(b"base64:") and len(base64.b64decode(cipher_key[7:], validate=True)) == 16
    assert artisan("--quiet", "key:generate") == b""
    assert artisan("key:generate", "--help") == b"Usage: key:generate\n"
    env["APP_KEY"] = artisan("key:generate").decode().strip()
    artisan("storage:put", "sealed.bin", "private contents")
    assert b"private contents" not in (Path(directory) / "sealed.bin").read_bytes()
    env["APP_PREVIOUS_KEYS"] = env["APP_KEY"]
    env["APP_KEY"] = artisan("key:generate").decode().strip()
    assert artisan("storage:get", "sealed.bin") == b"private contents"
    artisan("storage:delete", "sealed.bin")
    del env["FILESYSTEM_ENCRYPT"]
    job_id = artisan("announce", "test announcement").decode().strip()
    assert len(job_id) == 48
    artisan("queue:pause", "--all")
    artisan("queue:pause", "--all")
    artisan("queue:work", "--once")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT COUNT(*) FROM lara_jobs").fetchone() == (1,)
    artisan("queue:resume", "--all")
    artisan("queue:work", "--max-jobs=1")
    artisan("queue:work", "--stop-when-empty")
    artisan("queue:restart")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT COUNT(*) FROM lara_jobs").fetchone() == (0,)
        assert db.execute("SELECT value FROM cache").fetchone() == ('s:17:"test announcement";',)
    ids = json.loads(artisan("announce:bulk", "one", "two", "--queue=bulk"))
    assert len(set(ids)) == 2
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert [db.execute("SELECT payload FROM lara_jobs WHERE id=?", (job,)).fetchone()[0] for job in ids] == ["one", "two"]
    artisan("queue:work", "--queue=bulk", "--stop-when-empty")
    batch = artisan("queue:batch", "recover this", "untouched",
                    "--allow-failures", "--queue=batch-retry").decode().strip()
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        failed_item, = [
            job for job, payload in db.execute(
                "SELECT id, payload FROM lara_jobs WHERE queue_name='batch-retry'",
            )
            if base64.b64decode(json.loads(payload)["payload"]) == b"recover this"
        ]
        db.execute("UPDATE lara_jobs SET attempts=3, failed_at=0 WHERE id=?", (failed_item,))
        db.execute("UPDATE job_batches SET failed_jobs=1, failed_job_ids=? WHERE id=?",
                   (json.dumps([failed_item]), batch))
    artisan("queue:work", "--queue=batch-retry", "--stop-when-empty")
    status = json.loads(artisan("queue:batch-status", batch))
    assert status["totalJobs"] == 2 and status["pendingJobs"] == 1 and status["failedJobs"] == 1
    assert status["finishedAt"] is None
    assert b"DONE" in artisan("queue:retry-batch", batch)
    artisan("queue:work", "--queue=batch-retry", "--stop-when-empty")
    recovered = json.loads(artisan("queue:batch-status", batch))
    assert recovered["pendingJobs"] == 0 and recovered["finishedAt"] is not None
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT failed_job_ids FROM job_batches WHERE id=?", (batch,)).fetchone() == ("[]",)
    artisan(
        "queue:chain", "first member", "--queue=group-origin",
        "--members=" + json.dumps([
            {"message": "second member", "queue": "group-remote"},
            {"message": "appended member", "queue": "group-tail"},
        ]),
    )
    assert json.loads(artisan("queue:status", "--queue=group-origin"))["ready"] == 1
    assert json.loads(artisan("queue:status", "--queue=group-remote"))["ready"] == 0
    artisan("queue:work", "--queue=group-origin", "--once")
    assert json.loads(artisan("queue:status", "--queue=group-remote"))["ready"] == 1
    assert json.loads(artisan("queue:status", "--queue=group-tail"))["ready"] == 0
    artisan("queue:work", "--queue=group-remote", "--once")
    assert json.loads(artisan("queue:status", "--queue=group-tail"))["ready"] == 1
    artisan("queue:work", "--queue=group-tail", "--once")
    assert json.loads(artisan("queue:status", "--queue=group-tail"))["ready"] == 0
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT value FROM cache WHERE \"key\" LIKE '%last-announcement'").fetchone() == ('s:15:"appended member";',)
    artisan("announce", "keep default")
    artisan("announce", "clear delayed", "120", "--queue=obsolete")
    artisan("announce", "clear ready", "--queue=obsolete")
    assert b"Cleared 2 jobs from the [obsolete] queue" in artisan("queue:clear", "--queue=obsolete", "--force")
    assert json.loads(artisan("queue:status"))["ready"] == 1
    artisan("queue:work", "--once")
    normal = artisan("announce", "normal lane").decode().strip()
    high = artisan("announce", "urgent lane", "--queue=high", "--connection=database").decode().strip()
    paused_lane = artisan("announce", "private lane", "--queue=reports").decode().strip()
    assert json.loads(artisan("queue:status", "--queue=high")) == {"ready": 1, "delayed": 0, "reserved": 0, "failed": 0}
    artisan("queue:pause", "high")
    artisan("queue:work", "--queue=high,default", "--once")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT id FROM lara_jobs WHERE queue_name='high'").fetchone() == (high,)
        assert db.execute("SELECT id FROM lara_jobs WHERE queue_name='default'").fetchone() is None
    artisan("queue:resume", "database:high")
    normal = artisan("announce", "normal lane").decode().strip()
    artisan("queue:work", "--queue=high,default", "--once")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert sorted(db.execute("SELECT id FROM lara_jobs").fetchall()) == sorted([(normal,), (paused_lane,)])
        assert db.execute("SELECT COUNT(*) FROM cache WHERE value=?", ('s:11:"urgent lane";',)).fetchone() == (1,)
        db.execute("UPDATE lara_jobs SET attempts=3,available=0,failed_at=0 WHERE id=?", (paused_lane,))
    assert json.loads(artisan("queue:failed", "--json")) == []
    assert json.loads(artisan("queue:failed", "--queue=reports", "--json"))[0]["id"] == paused_lane
    assert b"All failed jobs deleted successfully." in artisan("queue:flush")
    assert json.loads(artisan("queue:failed", "--queue=reports", "--json"))[0]["id"] == paused_lane
    assert b"All failed jobs on the [reports] queue have been deleted successfully." in artisan("queue:flush", "--queue=reports")
    assert json.loads(artisan("queue:failed", "--queue=reports", "--json")) == []
    artisan("queue:work", "--queue=high,default", "--once")
    env["SCHEDULE_ANNOUNCEMENT_CRON"] = "* * * * *"
    ready = json.loads(artisan("queue:status"))["ready"]
    # Both runs must claim the same minute.
    while time.time() % 60 > 45:
        time.sleep(1)
    with ThreadPoolExecutor(max_workers=2) as runners:
        ticks = sorted(runners.map(lambda _: artisan("schedule:run").decode(), range(2)),
                       key=lambda tick: "Skipping [" in tick)
    assert "Running [hourly-announcement]" in ticks[0] and "DONE" in ticks[0], ticks
    assert "Skipping [hourly-announcement] because the command already ran on another server." in ticks[1], ticks
    del env["SCHEDULE_ANNOUNCEMENT_CRON"]
    assert json.loads(artisan("queue:status"))["ready"] == ready + 1
    artisan("queue:work", "--once")

    with ThreadPoolExecutor(max_workers=2) as callers:
        run_ids = list(callers.map(lambda _: artisan("workflow:start", "review", "review-42", "--attribute=tenant=lab").decode().strip(), range(2)))
    assert run_ids[0] == run_ids[1]
    run_id = run_ids[0]
    assert json.loads(artisan("workflow:show", run_id))["input"] == "review"
    assert json.loads(artisan("workflow:show", run_id))["state"] == "queued"
    assert artisan("workflow:recover") == b"0\n"
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        db.execute("DELETE FROM lara_jobs WHERE id = ?", (run_id,))
    with ThreadPoolExecutor(max_workers=2) as callers:
        recovered = list(callers.map(lambda _: artisan("workflow:recover"), range(2)))
    assert sorted(recovered) == [b"0\n", b"1\n"]
    named_run = artisan("workflow:start", "isolated", "--queue=high").decode().strip()
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        db.execute("DELETE FROM lara_jobs WHERE id=?", (named_run,))
    assert artisan("workflow:recover") == b"0\n"
    assert artisan("workflow:recover", "--queue=high") == b"1\n"
    artisan("workflow:cancel", named_run)
    artisan("queue:work", "--queue=high", "--once")
    artisan("queue:work", "--once")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT attempts FROM lara_jobs WHERE id = ?", (run_id,)).fetchone() == (0,)
        assert db.execute("SELECT COUNT(*) FROM lara_checkpoints").fetchone() == (2,)
    time.sleep(1)
    artisan("queue:work", "--once")
    assert json.loads(artisan("workflow:show", run_id))["state"] == "waiting"
    artisan("workflow:signal", run_id, "approved")
    artisan("workflow:signal", run_id, "duplicate")
    artisan("queue:work", "--once")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT id FROM lara_workflow_wake_deliveries WHERE run_id=?", (run_id,)).fetchone()[0] != run_id
        assert db.execute("SELECT COUNT(*) FROM lara_jobs").fetchone() == (0,)
        assert db.execute("SELECT COUNT(*) FROM cache WHERE value=?", ('s:8:"approved";',)).fetchone() == (1,)
    shown = json.loads(artisan("workflow:show", run_id))
    assert shown["state"] == "completed" and shown["output"] == "approved"
    cancelled = artisan("workflow:start", "cancel me").decode().strip()
    artisan("workflow:cancel", cancelled)
    artisan("queue:work", "--once")
    assert json.loads(artisan("workflow:show", cancelled))["state"] == "cancelled"
    assert json.loads(artisan("workflow:show", run_id))["attributes"] == {"tenant": "lab"}
    assert [entry["id"] for entry in json.loads(artisan("workflow:list", "--attribute", "tenant=lab"))] == [run_id]
    assert {entry["id"] for entry in json.loads(artisan("workflow:list", "3"))} == {run_id, cancelled, named_run}
    assert [entry["id"] for entry in json.loads(artisan("workflow:list", "--status=completed", "--name=approval"))] == [run_id]
    purged = artisan("workflow:start", "short-lived", "--purge-when-finished").decode().strip()
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT payload FROM lara_jobs WHERE id = ?", (purged,)).fetchone() == ("",)
    artisan("queue:work", "--once")
    artisan("workflow:deliver", purged, "review", "second", "remove me")
    artisan("workflow:cancel", purged, "--reason=withdrawn")
    artisan("queue:work", "--once")
    status = json.loads(artisan("workflow:show", purged))
    assert status["purged"] and status["state"] == "cancelled" and status["last_error"] == "withdrawn"
    assert "input" not in status and "output" not in status
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT COUNT(*) FROM lara_workflow_messages").fetchone() == (0,)
    assert artisan("workflow:prune") == b"0\n"
    assert artisan("workflow:prune", "--hours=0") == b"4\n"
    assert json.loads(artisan("workflow:show", run_id)) is None
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT COUNT(*) FROM lara_checkpoints").fetchone() == (0,)
        assert db.execute("SELECT COUNT(*) FROM lara_workflow_attributes").fetchone() == (0,)
        assert db.execute("SELECT COUNT(*) FROM lara_workflow_inputs").fetchone() == (0,)
    retry_run = artisan("workflow:start", "recover operator retry").decode().strip()
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        db.execute("UPDATE lara_workflow_runs SET state='failed' WHERE id=?", (retry_run,))
        db.execute("UPDATE lara_jobs SET failed_at=0, attempts=3 WHERE id=?", (retry_run,))
    artisan("workflow:retry", retry_run)
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        retry_delivery = db.execute("SELECT id FROM lara_workflow_deliveries WHERE run_id=?", (retry_run,)).fetchone()[0]
        assert retry_delivery != retry_run
        db.execute("DELETE FROM lara_jobs WHERE id=?", (retry_delivery,))
    assert artisan("workflow:recover") == b"1\n"
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        db.execute("INSERT INTO lara_jobs (id,name,payload,available,attempts) VALUES (?,?,?,0,0)", (retry_run, "approval", "stale"))
    artisan("queue:work", "--once")
    queued_retry = json.loads(artisan("workflow:show", retry_run))
    assert queued_retry["state"] == "queued" and int(queued_retry["retry_count"]) == 1
    artisan("queue:work", "--once")
    assert json.loads(artisan("workflow:show", retry_run))["state"] == "waiting"
    artisan("workflow:cancel", retry_run)
    assert artisan("workflow:prune", "--hours=0") == b"1\n"
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT COUNT(*) FROM lara_jobs").fetchone() == (0,)
    failed_id = artisan("announce", "retry me").decode().strip()
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        db.execute("UPDATE lara_jobs SET attempts=3, available=0, failed_at=0 WHERE id=?", (failed_id,))
    assert json.loads(artisan("queue:failed", "--json")) == [{"id": failed_id, "connection": "database", "queue": "default", "class": "announce", "failed_at": "1970-01-01 00:00:00"}]
    artisan("queue:retry", failed_id)
    artisan("queue:work", "--once")
    assert json.loads(artisan("queue:failed", "--json")) == []
    for _ in range(5):
        artisan("announce", "concurrent")
    artisan("queue:work", "--concurrency=4", "--max-jobs=2")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT COUNT(*) FROM lara_jobs").fetchone() == (3,)
        db.execute("UPDATE lara_jobs SET attempts=3, available=0, failed_at=0")
        remaining = [row[0] for row in db.execute("SELECT id FROM lara_jobs")]
        db.execute("UPDATE lara_jobs SET failed_at=? WHERE id=?", (int(time.time()), remaining[0]))
    artisan("queue:forget", remaining[1])
    assert b"failed more than 24 hours ago" in artisan("queue:flush", "--hours=24")
    with sqlite3.connect(env["DB_DATABASE"]) as db:
        assert db.execute("SELECT COUNT(*) FROM lara_jobs WHERE failed_at IS NOT NULL").fetchone() == (1,)
    artisan("queue:retry", "all")
    artisan("queue:work", "--concurrency=2", "--stop-when-empty")
    assert json.loads(artisan("queue:failed", "--json")) == []
    routes = json.loads(artisan("route:list"))
    assert any(route["name"] == "workflow.resume" and route["method"] == "POST" for route in routes)
    assert any(route["path"] == "/up" and route["method"] == "GET" for route in routes)
    assert b"workflow:signal ID DECISION" in artisan("help")
    assert artisan("queue:work", "--help") == artisan("help", "queue:work")
    worker_help = artisan("help", "queue:work")
    assert b"--max-jobs" in worker_help and b"--stop-when-empty-for" in worker_help
    artisan("queue:work", "--max-jobs", "2", "--stop-when-empty")
    idle_started = time.monotonic()
    artisan("queue:work", "--queue=timed-idle-fixture", "--stop-when-empty-for=1", "--sleep=1", timeout=10)
    assert time.monotonic() - idle_started >= 1
    artisan("queue:work", "--once", "--stop-when-empty-for=0", timeout=10)
    for invalid in ("--max-jobs=bad", "--stop-when-empty-for=-1"):
        try:
            artisan("queue:work", invalid, timeout=10)
            raise AssertionError("Invalid option was accepted")
        except subprocess.CalledProcessError as error:
            assert error.returncode == 2
    class BroadcastReceiver(BaseHTTPRequestHandler):
        def do_POST(self):
            raw = self.rfile.read(int(self.headers["Content-Length"]))
            path, query = self.path.split("?", 1)
            params, signature = query.rsplit("&auth_signature=", 1)
            assert path == "/apps/fixture/events"
            assert params.endswith("&body_md5=" + hashlib.md5(raw).hexdigest())
            assert signature == hmac.new(b"test-secret", ("POST\n" + path + "\n" + params).encode(), hashlib.sha256).hexdigest()
            self.server.event = json.loads(raw)
            self.send_response(200)
            self.end_headers()
    with ThreadingHTTPServer(("127.0.0.1", 0), BroadcastReceiver) as receiver:
        reader = Thread(target=receiver.serve_forever)
        reader.start()
        try:
            env.update(REVERB_APP_ID="fixture", REVERB_APP_KEY="key", REVERB_APP_SECRET="test-secret",
                       REVERB_URL=f"http://127.0.0.1:{receiver.server_port}")
            artisan("broadcast:send", "private-announcements", "Ready", '{"status":"ready"}', "123.45")
            assert json.loads(receiver.event["data"]) == {"status": "ready"}
            assert receiver.event["socket_id"] == "123.45" and receiver.event["channels"] == ["private-announcements"]
        finally:
            receiver.shutdown()
            reader.join()
    class Echo(BaseHTTPRequestHandler):
        def deadline_response(self):
            path = self.path.removeprefix("/deadline/")
            count = self.server.deadline_requests.get(path, 0) + 1
            self.server.deadline_requests[path] = count
            if (
                path in ("headers", "credentials")
                or (path == "cumulative" and count == 2)
                or (path == "short-attempt" and count == 1)
            ):
                time.sleep(1.25)
            if path == "cumulative" and count == 1:
                time.sleep(.17)
            if path == "reset":
                time.sleep(.08)
            if path in ("backoff", "cumulative", "retry-after") and count == 1:
                self.send_response(503)
                if path == "retry-after":
                    self.send_header("Retry-After", "2")
                self.end_headers()
                return
            self.send_response(200)
            self.send_header("Content-Length", "4")
            self.end_headers()
            if path == "body":
                time.sleep(1.25)
            elif path == "handoff":
                time.sleep(.4)
            try:
                self.wfile.write(b"done")
            except (BrokenPipeError, ConnectionResetError):
                pass

        def retry_response(self, body=b""):
            path = self.path.removeprefix("/retry/")
            attempts = self.server.retry_attempts.setdefault(path, [])
            attempts.append(time.monotonic())
            first = len(attempts) == 1
            if path == "transport" and first:
                self.connection.close()
                return
            if path in ("keyed", "unkeyed", "default-conflict"):
                status = 409 if first else 200
            elif path == "schedule":
                status = 503 if len(attempts) <= 3 else 200
            elif path in ("date", "seconds", "long", "short-limit"):
                status = (429 if path == "seconds" else 503) if first else 200
            else:
                status = 200
            self.send_response(status)
            if first:
                if path == "seconds":
                    self.send_header("Retry-After", "1")
                elif path == "date":
                    self.send_header("Retry-After", formatdate(time.time() + 2, usegmt=True))
                elif path == "long":
                    self.send_header("Retry-After", "999999999999999999999")
                elif path == "short-limit":
                    self.send_header("Retry-After", "2")
                elif path == "truncated":
                    self.send_header("Content-Length", "100")
            self.end_headers()
            self.wfile.write(body or b"retried")

        def do_GET(self):
            if self.path.startswith("/cookies/"):
                self.send_response(200)
                if self.path == "/cookies/scope/set":
                    self.send_header("Set-Cookie", "scoped=one; HttpOnly")
                    self.send_header("Set-Cookie", "plain=two; Path=/")
                    self.send_header("Set-Cookie", "secure=hidden; Secure; Path=/")
                self.end_headers()
                self.wfile.write(self.headers.get("Cookie", "").encode())
                return
            if self.path == "/await/pending":
                self.server.abandoned_wait.wait(2)
                try:
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b"finished")
                except (BrokenPipeError, ConnectionResetError):
                    pass
                return
            if self.path == "/await/blocked":
                released = self.server.release_await.wait(5)
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"released" if released else b"timed out")
                return
            if self.path == "/await/release":
                self.server.release_await.set()
                self.send_response(204)
                self.end_headers()
                return
            if self.path.startswith("/deadline/"):
                self.deadline_response()
                return
            if self.path.startswith("/retry/"):
                self.retry_response()
                return
            if self.path == "/stream":
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("X-Request-Authorization", self.headers.get("Authorization", ""))
                self.end_headers()
                self.wfile.write(b"data: early\n\n")
                self.wfile.flush()
                if self.server.resume_stream.wait(7):
                    self.wfile.write(b"data: late\n\n")
                return
            if self.path == "/release":
                self.server.resume_stream.set()
                self.send_response(204)
                self.end_headers()
                return
            if self.path == "/missing":
                self.send_response(404)
                self.end_headers()
                self.wfile.write(b"missing")
                return
            if self.path == "/idle":
                self.send_response(200)
                self.end_headers()
                self.server.resume_idle.wait(2)
                return
            self.send_response(200)
            if self.path == "/truncated":
                self.send_header("Content-Length", "100")
            self.end_headers()
            self.wfile.write(b"data: one\r\ndata: two\r\n\r\n")
        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            if self.path.startswith("/retry/"):
                self.retry_response(body)
                return
            if self.path == "/multipart":
                mime_headers = f"Content-Type: {self.headers['Content-Type']}\r\n\r\n"
                message = BytesParser(policy=policy.default).parsebytes(
                    mime_headers.encode("ascii") + body
                )
                parts = [
                    {
                        "name": part.get_param("name", header="Content-Disposition"),
                        "filename": part.get_filename(),
                        "type": part.get_content_type(),
                        "hex": part.get_payload(decode=True).hex(),
                    }
                    for part in message.iter_parts()
                ]
                self.send_response(201)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(parts).encode())
                return
            self.send_response(201)
            self.send_header("X-Request-Trace", self.headers.get("traceparent", ""))
            self.end_headers()
            self.wfile.write(self.headers["X-Test"].encode() + b":" + body)

    with ThreadingHTTPServer(("127.0.0.1", 0), Echo) as echo:
        echo.resume_stream = Event()
        echo.resume_idle = Event()
        echo.abandoned_wait = Event()
        echo.release_await = Event()
        echo.retry_attempts = {}
        echo.deadline_requests = {}
        thread = Thread(target=echo.serve_forever)
        thread.start()
        try:
            subprocess.run([hhvm, *repo_flags, "tests/network_client.hack",
                            f"http://127.0.0.1:{echo.server_port}", "--multipart"],
                           cwd=root, env=env, check=True, timeout=5)
            subprocess.run([hhvm, *repo_flags, "tests/network_client.hack",
                            f"http://127.0.0.1:{echo.server_port}", "--cookies"],
                           cwd=root, env=env, check=True, timeout=5)
            for _ in range(3):
                subprocess.run([hhvm, *repo_flags, "tests/network_client.hack",
                                f"http://127.0.0.1:{echo.server_port}", "--abandon"],
                               cwd=root, env=env, check=True, timeout=5)
            subprocess.run([hhvm, *repo_flags, "tests/network_client.hack",
                            f"http://127.0.0.1:{echo.server_port}"], cwd=root, env=env, check=True, timeout=45)
            timings = echo.retry_attempts
            schedule = timings["schedule"]
            assert len(schedule) == 4
            assert all(y - x >= wait for x, y, wait in zip(schedule, schedule[1:], (.015, .055, .055)))
            assert len(timings["seconds"]) == len(timings["date"]) == 2
            assert len(timings["keyed"]) == len(timings["transport"]) == 2
            for path in ("unkeyed", "default-conflict", "long", "short-limit"):
                assert len(timings[path]) == 2, path
            assert len(timings["truncated"]) == 1
            assert echo.deadline_requests == {
                "body": 2, "headers": 1, "backoff": 1, "cumulative": 2,
                "retry-after": 2, "handoff": 1, "credentials": 1, "reset": 1,
                "short-attempt": 2,
            }, echo.deadline_requests
        finally:
            echo.shutdown()
            thread.join()
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    env["APP_URL"] = f"http://127.0.0.1:{port}"
    env["SLACK_SIGNING_SECRET"] = "fixture-signing-secret"
    env["ENCRYPT_COOKIES"] = "1"
    command = [hhvm, "-m", "server", *repo_flags, "-vServer.Type=proxygen", "-vServer.IP=127.0.0.1",
               f"-vServer.Port={port}", "-vAdminServer.Port=0", "-vServer.ThreadCount=2",
               "-vServer.GlobalDocument=/example/public/index.php"]
    with tempfile.TemporaryFile(mode="w+") as log:
        server = subprocess.Popen(command, cwd=root, env=env, stdout=log, stderr=log)
        def request(path, data=None):
            req = Request(f"http://127.0.0.1:{port}{path}", data=json.dumps(data).encode() if data else None,
                          headers={"Content-Type": "application/json", "Accept": "application/json"})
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
            artisan("down", "15")
            try:
                assert request("/up")[0] == 503
                try:
                    urlopen(f"http://127.0.0.1:{port}/")
                except HTTPError as failure:
                    assert failure.code == 503 and failure.headers["Retry-After"] == "15"
                else:
                    raise AssertionError("Expected maintenance response")
            finally:
                artisan("up")
            assert request("/up")[0] == 200
            with urlopen(Request(f"http://127.0.0.1:{port}/up", method="HEAD")) as head:
                assert head.status == 200 and head.read() == b""
            with urlopen(Request(f"http://127.0.0.1:{port}/up", method="OPTIONS")) as allowed:
                assert {"HEAD", "GET"} <= set(allowed.headers["Allow"].split(","))
            with urlopen(f"http://127.0.0.1:{port}/") as response:
                html = response.read()
                assert b"<title>Hacklar</title>" in html and b"<h1>Hacklar</h1>" in html
                assert b'property="og:title" content="Hacklar"' in html
            with urlopen(f"http://127.0.0.1:{port}/?title=%3Ctest%3E") as response:
                assert b"<h1>&lt;test&gt;</h1>" in response.read()
            assert request("/me")[0] == 401
            assert request("/login", {"password": "wrong"})[0] == 403
            base = f"http://127.0.0.1:{port}"
            class SlackResponses(BaseHTTPRequestHandler):
                def do_POST(self):
                    self.server.replies.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
                    self.send_response(200)
                    self.end_headers()
                    self.wfile.write(b"ok")
            with ThreadingHTTPServer(("127.0.0.1", 0), SlackResponses) as responses:
                responses.replies = []
                responder = Thread(target=responses.serve_forever)
                responder.start()
                try:
                    value = '{"review":"R1"}'
                    digest = 0x811C9DC5
                    for byte in b"button\0" + value.encode():
                        digest = ((digest ^ byte) * 0x01000193) & 0xFFFFFFFF
                    action = {
                        "type": "block_actions",
                        "user": {"id": "U1", "team_id": "T1"},
                        "container": {"channel_id": "C1", "message_ts": "1.2"},
                        "response_url": f"http://127.0.0.1:{responses.server_port}/actions/1",
                        "actions": [{"type": "button", "action_id": f"acknowledge#{digest:08x}", "value": value}],
                    }
                    payload = urlencode({"payload": json.dumps(action)}).encode()
                    stamp = str(int(time.time()))
                    signature = hmac.new(b"fixture-signing-secret", b"v0:" + stamp.encode() + b":" + payload, hashlib.sha256).hexdigest()
                    headers = {"X-Slack-Request-Timestamp": stamp, "X-Slack-Signature": "v0=" + signature,
                               "Content-Type": "application/x-www-form-urlencoded"}
                    with urlopen(Request(base + "/slack/interactions", data=payload, headers=headers)) as reply:
                        assert reply.status == 200 and reply.read() == b""
                    assert responses.replies == [{
                        "response_type": "ephemeral",
                        "replace_original": False,
                        "text": "Review R1 acknowledged by <@U1>",
                    }], responses.replies
                    try:
                        urlopen(Request(base + "/slack/interactions", data=payload + b"&changed=1", headers=headers))
                    except HTTPError as error:
                        assert error.code == 401
                    else:
                        raise AssertionError("Expected invalid Slack signature")
                finally:
                    responses.shutdown()
                    responder.join()
            path = "reports/nested/file.bin"
            upload_url = artisan("storage:url", path, "60", "PUT").decode().strip()
            with urlopen(Request(upload_url, method="PUT", data=b"private file")) as response:
                assert response.status == 204
            artisan("storage:put", "avatars/greeting.txt", "Public sample", "public")
            artisan("storage:put", "avatars/active.html", "<h1>Sample document</h1>", "public")
            assert artisan("storage:public-url", "avatars/greeting.txt", "public") == (base + "/storage/avatars/greeting.txt\n").encode()
            with urlopen(base + "/storage/avatars/greeting.txt") as public:
                assert public.read() == b"Public sample" and public.headers["X-Content-Type-Options"] == "nosniff"
            with urlopen(Request(base + "/storage/avatars/active.html", method="HEAD")) as public:
                assert public.read() == b"" and public.headers["Content-Disposition"] == "attachment"
            (Path(env["FILESYSTEM_PUBLIC_ROOT"]) / "avatars" / "link").symlink_to(directory, target_is_directory=True)
            try:
                urlopen(base + "/storage/avatars/link/app.sqlite")
            except HTTPError as error:
                assert error.code == 404
            else:
                raise AssertionError("Public disk followed a symlink")
            named = artisan("storage:url", "avatars/greeting.txt", "60", "--disk=public").decode().strip()
            with urlopen(named) as public:
                assert public.read() == b"Public sample" and public.headers["Content-Disposition"] == "attachment"
            try:
                urlopen(named.replace("disk=public", "disk=local"))
            except HTTPError as error:
                assert error.code == 403
            else:
                raise AssertionError("Named signed storage URL allowed a different disk")
            binary = bytes(range(256)) * 3000
            with urlopen(Request(upload_url, data=binary, method="PUT")) as accepted:
                assert accepted.status == 204
            try:
                urlopen(Request(upload_url, data=binary * 2, method="PUT"))
            except HTTPError as error:
                assert error.code == 413
            else:
                raise AssertionError("Expected storage upload size rejection")
            download_url = artisan("storage:url", path, "60").decode().strip()
            with urlopen(download_url) as response:
                assert response.read() == binary and response.headers["Content-Disposition"] == "attachment"
            form_browser = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
            jar = {}
            def visit(method, path, fields=None, accept="text/html"):
                headers = {"Accept": accept, "Cookie": "; ".join(f"{k}={v}" for k, v in jar.items())}
                if fields is not None:
                    headers["Content-Type"] = "application/x-www-form-urlencoded"
                form_browser.request(method, path, fields, headers)
                res = form_browser.getresponse()
                for header, value in res.getheaders():
                    if header.lower() == "set-cookie":
                        name, val = value.split(";", 1)[0].split("=", 1)
                        jar[name] = val
                return res.status, res.headers, res.read()
            status, headers, _ = visit("GET", "/me?from=mail")
            assert status == 303 and headers["Location"] == "/login"
            assert visit("GET", "/me", accept="Application/Vnd.Example+JSON, text/html;q=0.5")[0] == 401
            assert visit("GET", "/me", accept="text/*;q=0.9, text/html;q=0, application/json;q=0.5")[0] == 401
            status, _, html = visit("GET", "/login")
            token = re.search(rb'name="_token" value="([A-Za-z0-9]{40})"', html)[1].decode()
            assert visit("POST", "/login", "password=fixture-password&_token=wrong")[0] == 403
            status, headers, _ = visit("POST", "/login", "password=fixture-password&_token=" + token)
            assert status == 303 and headers["Location"] == "/me?from=mail"
            status, headers, document = visit("GET", headers["Location"])
            assert status == 200 and headers["X-CSRF-Token"] and json.loads(document)["user"] == "admin"
            form_browser.close()
            issued = json.loads(artisan("token:issue", "operator", "60"))
            def bearer_status(value):
                req = Request(base + "/api/me", headers={"Authorization": value})
                try:
                    reply = urlopen(req)
                except HTTPError as error:
                    reply = error
                with reply:
                    assert reply.headers.get("Set-Cookie") is None
                    return reply.status, json.load(reply)
            assert bearer_status("Bearer " + issued["token"]) == (200, {"user": "operator"})
            assert bearer_status("Basic " + issued["token"])[0] == 401
            artisan("token:revoke", issued["id"])
            assert bearer_status("Bearer " + issued["token"])[0] == 401
            queued = artisan("notify:queue", "mail", "queue@example.test", "Queued", "Body")
            assert queued.strip() and not list(mailbox.iterdir())
            artisan("queue:work", "--once")
            letter, = mailbox.iterdir()
            sent = json.loads(letter.read_text())
            # A MailMessage renders the default notification template.
            assert sent["to"] == "queue@example.test" and sent["subject"] == "Queued"
            assert "Body" in sent["text"] and "Body" in sent["html"], sent
            letter.unlink()
            webhook_run = artisan("workflow:start", "callback").decode().strip()
            callback = artisan("workflow:resume-url", webhook_run, "decision", "120").decode().strip()
            for value in ("first", "duplicate"):
                with urlopen(Request(callback, data=json.dumps({"value": value}).encode(),
                                     headers={"Content-Type": "application/json", "Accept": "application/json"})) as accepted:
                    assert accepted.status == 204
            try:
                urlopen(Request(callback.replace("/decision?", "/other?"), data=b'{"value":"tampered"}'))
            except HTTPError as error:
                assert error.code == 403
            else:
                raise AssertionError("Expected invalid webhook signature")
            artisan("workflow:cancel", webhook_run)
            artisan("queue:work", "--once")
            named_token = "approval/reference +42"
            assert json.loads(artisan("workflow:resume-token", named_token, "unowned"))["status"] == "not_found"
            token_run = artisan("workflow:start-token", named_token, "Review the signed callback").decode().strip()
            assert json.loads(artisan("workflow:waiting-token", named_token)) is None
            decision = "Approved through the signed callback"
            token_url = artisan("workflow:token-url", named_token, decision, "120").decode().strip()

            def post_token_response(url, value):
                req = Request(url, data=json.dumps({"value": value}).encode(),
                              headers={"Content-Type": "application/json", "Accept": "application/json"})
                try:
                    response = urlopen(req)
                except HTTPError as error:
                    response = error
                with response:
                    return response.status

            assert post_token_response(token_url, "Wrong decision") == 403
            assert post_token_response(token_url, decision) == 204
            assert post_token_response(token_url, decision) == 204
            for _ in range(6):
                artisan("queue:work", "--once")
                token_status = json.loads(artisan("workflow:show", token_run))
                if token_status["state"] == "completed":
                    break
                time.sleep(0.25)
            assert token_status["state"] == "completed" and token_status["output"] == decision
            later_run = artisan("workflow:start-token", named_token, "Reuse the identifier").decode().strip()
            assert later_run != token_run and post_token_response(token_url, decision) == 404
            artisan("workflow:cancel", later_run)
            artisan("queue:work", "--once")
            webhook_token = "receipt/callback +42"
            receipt_run = artisan("workflow:start-token", webhook_token, "Scan receipt").decode().strip()
            receipt_url = artisan("workflow:webhook-url", webhook_token, "120").decode().strip()

            def send_receipt(url, data=None, method="POST"):
                request = Request(url, data=data, method=method,
                                  headers={"Content-Type": "application/json", "Accept": "application/json"})
                try:
                    response = urlopen(request)
                except HTTPError as error:
                    response = error
                with response:
                    return response.status

            receipt = b'{ "total_cents": 1250, "taxed": true }'
            assert send_receipt(receipt_url, method="HEAD") == 404
            assert send_receipt(receipt_url.replace("token=receipt", "token=other"), receipt) == 403
            for invalid in (b"", b"NULL", b"+1", b"1,2", b'{"total_cents":}'):
                assert send_receipt(receipt_url, invalid) == 400
            assert send_receipt(receipt_url, b'"' + b'x' * 1048576 + b'"') == 413
            assert send_receipt(receipt_url, receipt) == 202
            for _ in range(6):
                artisan("queue:work", "--once")
                receipt_status = json.loads(artisan("workflow:show", receipt_run))
                if receipt_status["state"] == "completed":
                    break
                time.sleep(0.25)
            assert receipt_status["state"] == "completed" and receipt_status["output"].encode() == receipt
            next_receipt = artisan("workflow:start-token", webhook_token, "Scan the next receipt").decode().strip()
            assert send_receipt(receipt_url, receipt) == 404
            artisan("workflow:cancel", next_receipt)
            artisan("queue:work", "--once")
            unique_first = artisan("workflow:start", "First review", "--unique=report.42").decode().strip()
            assert artisan("workflow:start", "Other payload", "--unique=report.42").decode().strip() == unique_first
            artisan("workflow:cancel", unique_first)
            unique_next = artisan("workflow:start", "Next review", "--unique=report.42").decode().strip()
            assert unique_next != unique_first
            artisan("workflow:cancel", unique_next)
            artisan("queue:work", "--max-jobs=2", "--stop-when-empty")
            exercise_accounts(base, env["DB_DATABASE"], mailbox, artisan)
            login = Request(base + "/login", data=b'{"password":"fixture-password"}',
                            headers={"Content-Type": "application/json", "Accept": "application/json", "X-Lara-Login": "1"})
            with urlopen(login) as response:
                cookie = response.headers["Set-Cookie"].split(";")[0]
                csrf = json.load(response)["csrf"]
            with urlopen(Request(base + "/me", headers={"Cookie": cookie})) as response:
                assert json.load(response) == {"user": "admin"}
            try:
                urlopen(Request(base + "/account", headers={"Cookie": cookie, "Accept": "application/json"}))
            except HTTPError as error:
                assert error.code == 403
            else:
                raise AssertionError("An unverified principal could see verified account settings")
            for channel in ("private-announcements", "presence-announcements"):
                auth_request = Request(base + "/broadcasting/auth", data=json.dumps({"socket_id": "123.45", "channel_name": channel}).encode(),
                                       headers={"Cookie": cookie, "X-CSRF-Token": csrf, "Content-Type": "application/json"})
                with urlopen(auth_request) as authorized:
                    grant = json.load(authorized)
                signed = "123.45:" + channel
                if channel.startswith("presence-"):
                    assert json.loads(grant["channel_data"])["user_id"] == hashlib.sha256(b"admin").hexdigest()
                    signed += ":" + grant["channel_data"]
                assert grant["auth"] == "key:" + hmac.new(b"test-secret", signed.encode(), hashlib.sha256).hexdigest()
            def upload(content, client_type):
                boundary = "lara-file-test"
                multipart = (f'--{boundary}\r\nContent-Disposition: form-data; name="document"; filename="client.txt"\r\nContent-Type: {client_type}\r\n\r\n'.encode() + content + f'\r\n--{boundary}--\r\n'.encode())
                return urlopen(Request(base + "/uploads", data=multipart, headers={"Cookie": cookie, "X-CSRF-Token": csrf, "Content-Type": f"multipart/form-data; boundary={boundary}"}))
            with upload(b"a text document", "image/jpeg") as response:
                uploaded = json.load(response)
                assert response.status == 201 and uploaded["name"] == "client.txt"
                assert uploaded["key"].endswith(".txt") and uploaded["key"] != uploaded["name"]
                assert artisan("storage:get", uploaded["key"]) == b"a text document"
            png = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jWQAAAABJRU5ErkJggg==")
            with upload(png, "text/plain") as response:
                stored = json.load(response)
                assert stored["dimensions"] == [1, 1] and stored["key"].endswith(".png")
                assert artisan("storage:get", stored["key"]) == png
            for content, expected in ((png[:16] + (5000).to_bytes(4, "big") + png[20:], 422),
                                      (b"x" * (2 * 1024 * 1024 + 1), 413)):
                try:
                    upload(content, "image/png")
                except HTTPError as failure:
                    assert failure.code == expected, (failure.code, expected)
                else:
                    raise AssertionError("Expected upload rejection")
            with urlopen(Request(base + "/profiles/admin", headers={"Cookie": cookie})) as response:
                assert json.load(response) == {"name": "admin", "url": "/profiles/admin"}
            with urlopen(Request(base + "/profile/share", headers={"Cookie": cookie})) as response:
                share_url = response.read().decode()
            with urlopen(share_url) as response:
                assert json.load(response) == {"name": "admin"}
            for changed in [share_url.replace("/admin?", "/someone?"), share_url + "&more=1",
                            share_url + "&expires=9999999999", share_url + "&signature=bad"]:
                try:
                    urlopen(changed)
                except HTTPError as error:
                    assert error.code == 403
                else:
                    raise AssertionError("Modified signed URL accepted")
            with urlopen(Request(base + "/events", headers={"Cookie": cookie})) as response:
                streamed = [json.loads(line[6:]) for line in response.read().decode().splitlines() if line.startswith("data: ")]
                assert streamed[0]["event"] == "Announcement" and streamed[0]["data"]["message"] == "test announcement", streamed
            with urlopen(Request(base + "/broadcast/announcements?after=0", headers={"Cookie": cookie})) as response:
                events = json.load(response)
                stored = json.loads(events[0]["message"])
                assert stored["event"] == "Announcement" and stored["data"]["message"] == "test announcement"
                assert isinstance(events[0]["id"], str)
            try:
                urlopen(Request(base + "/broadcast/user-other", headers={"Cookie": cookie}))
                raise AssertionError("Cross-user subscription allowed")
            except HTTPError as error:
                assert error.code == 403
            logout = Request(base + "/logout", data=b"", headers={"Cookie": cookie})
            try:
                urlopen(logout)
                raise AssertionError("Logout accepted a missing CSRF token")
            except HTTPError as error:
                assert error.code == 403
            logout.add_header("X-CSRF-Token", csrf)
            with urlopen(logout) as response:
                assert response.status == 204
            try:
                urlopen(Request(base + "/me", headers={"Cookie": cookie, "Accept": "application/json"}))
                raise AssertionError("Logged-out session still works")
            except HTTPError as error:
                assert error.code == 401
            invalid_status, invalid = request("/users", {"id": 0, "email": "wrong"})
            assert invalid_status == 422 and set(invalid["errors"]) == {"id", "email", "name"}
            user = {"id": 1, "name": "Ada", "email": "ada@example.org"}
            row = dict(user, score=0, bio=None)
            assert request("/users", user) == (201, row)
            assert request("/users/1") == (200, row)
            assert request("/users?page=1") == (200, [{"id": 1, "name": "Ada"}])
            duplicate_status, duplicate = request("/users", user)
            assert duplicate_status == 422 and set(duplicate["errors"]) == {"id", "email"}
            with urlopen(Request(base + "/users", data=b"id=2&name=Bea&email=bea%40example.org",
                                 headers={"Content-Type": "application/x-www-form-urlencoded"})) as response:
                assert response.status == 201 and json.load(response)["id"] == 2
            browser = http.client.HTTPConnection("127.0.0.1", port)
            browser.request("POST", "/users", "id=3&name=Chris&email=bad&password=private",
                            {"Content-Type": "application/x-www-form-urlencoded", "Accept": "text/html"})
            redirect = browser.getresponse()
            assert redirect.status == 303 and redirect.getheader("Location") == "/app"
            flash = redirect.getheader("Set-Cookie")
            assert "HttpOnly" in flash and "Secure" in flash and "private" not in flash
            redirect.read()
            browser.close()
            flash_visit = {"Cookie": flash.split(";", 1)[0], "X-Inertia": "true"}
            try:
                urlopen(Request(base + "/app", headers={**flash_visit, "X-Inertia-Version": "obsolete"}))
            except HTTPError as error:
                assert error.code == 409
            with urlopen(Request(base + "/app", headers=flash_visit)) as response:
                props = json.load(response)["props"]
                assert props["old"] == {"id": "3", "name": "Chris", "email": "bad"}
                assert set(props["errors"]) == {"email"}
            with urlopen(Request(base + "/app", headers={**flash_visit, "User-Agent": "session-fixture"})) as response:
                assert "old" not in json.load(response)["props"]
            with sqlite3.connect(env["DB_DATABASE"]) as db:
                assert db.execute(
                    "SELECT user_id, ip_address, last_activity > 0 FROM lara_session_data WHERE user_agent = ?",
                    ("session-fixture",),
                ).fetchall() == [(None, "127.0.0.1", 1)]
            with urlopen(base + "/app") as response:
                html = response.read()
                assert b'data-page="app"' in html and b'/build/assets/chunks/app-test.js' in html
                assert b'/build/app-test.css' in html
            with urlopen(base + "/build/assets/chunks/app-test.js") as response:
                assert response.read() == b"export {};" and response.headers["X-Content-Type-Options"] == "nosniff"
            with urlopen(base + "/build/app-test.css") as response:
                assert response.read() == b"body{}" and response.headers.get_content_type() == "text/css"
            for path in ("/build/manifest.json", "/build/assets/private.js", "/build/assets/%2E%2E/app-test.css"):
                assert request(path)[0] == 404
            visit = {"X-Inertia": "true"}
            with urlopen(Request(base + "/app/users/1", headers=visit)) as response:
                page = json.load(response)
                assert page["props"]["name"] == "Ada" and page["component"] == "Profile"
                assert page["props"]["appName"] == "Hacklar"
                assert response.headers["X-Inertia"] == "true" and response.headers["Vary"] == "X-Inertia"
            partial = {**visit, "X-Inertia-Partial-Component": "Profile", "X-Inertia-Partial-Data": "name"}
            with urlopen(Request(base + "/app/users/1", headers=partial)) as response:
                assert set(json.load(response)["props"]) == {"name", "errors"}
            try:
                urlopen(Request(base + "/app", headers={**visit, "X-Inertia-Version": "old"}))
                raise AssertionError("Version change did not reload")
            except HTTPError as error:
                assert error.code == 409 and error.headers["X-Inertia-Location"] == "/app"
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
