"""Exercise the email owner, password, and session lifecycle over HTTP."""
from concurrent.futures import ThreadPoolExecutor
import json
from urllib.parse import urlencode, urlsplit
import re
import sqlite3
from urllib.error import HTTPError
from urllib.request import Request, urlopen


def exercise_accounts(base, database, mailbox, artisan):
    email = "owner@example.org"
    original = "a unique original password"
    replacement = "another unique password"

    def post(path, fields, headers=None):
        req = Request(base + path, data=json.dumps(fields).encode(),
                      headers={"Content-Type": "application/json", "Accept": "application/json", "X-Lara-Login": "1", **(headers or {})})
        try:
            response = urlopen(req, timeout=10)
        except HTTPError as error:
            response = error
        with response:
            return response.status, response.headers, json.load(response)

    def snapshot():
        return set(mailbox.glob("*.json"))

    def delivery(before):
        [sent] = snapshot() - before
        assert sent.stat().st_mode & 0o077 == 0
        message = json.loads(sent.read_text())
        assert message["to"] == email
        return message

    def link_in(message):
        return urlsplit(re.search(r"https?://\S+", message["text"]).group(0))

    def cookie_named(headers, name):
        return next(value.split(";")[0] for value in headers.get_all("Set-Cookie")
                    if value.startswith(name + "="))

    def reset_token():
        before = snapshot()
        assert post("/forgot-password", {"email": email})[0] == 202
        message = delivery(before)
        assert message["subject"] == "Reset your password"
        assert "/reset-password/" in message["html"] and "/reset-password/" in message["text"]
        parsed = link_in(message)
        with urlopen(base + parsed.path + "?" + parsed.query) as reply:
            assert reply.headers["Referrer-Policy"] == "no-referrer"
            assert b'type="hidden" name="token"' in reply.read()
        try:
            urlopen(base + parsed.path + "0?" + parsed.query)
        except HTTPError as error:
            assert error.code == 422
        else:
            raise AssertionError("Modified reset link rendered a password form")
        return parsed.path.rsplit("/", 1)[1]

    with urlopen(base + "/forgot-password") as page:
        cookie = page.headers["Set-Cookie"].split(";")[0]
        token = re.search(rb'name="_token" value="([^"]+)"', page.read()).group(1).decode()
    def request_reset(form_token):
        fields = urlencode({"email": "unknown@example.org", "_token": form_token}).encode()
        return urlopen(Request(base + "/forgot-password", data=fields, headers={"Cookie": cookie}))
    try:
        request_reset("incorrect")
        raise AssertionError("Expected a form-token error")
    except HTTPError as error:
        assert error.code == 403
    before = snapshot()
    with request_reset(token) as page:
        assert page.geturl() == base + "/forgot-password" and b"emailed a password reset link" in page.read()
    assert snapshot() == before

    # Register with a password, then verify the address from the emailed link.
    registration = {"email": email, "password": original, "password_confirmation": original}
    assert post("/register", dict(registration, password_confirmation="a different password"))[0] == 422
    before = snapshot()
    status, headers, registered = post("/register", registration)
    assert status == 201
    assert post("/register", registration)[0] == 422
    verification = delivery(before)
    assert verification["subject"] == "Verify your email address"
    session = cookie_named(headers, "__Host-lara")
    auth = {"Cookie": session, "X-CSRF-Token": registered["csrf"]}
    with urlopen(Request(base + "/me", headers={"Cookie": session})) as response:
        assert json.load(response)["user"] == email
    try:
        urlopen(Request(base + "/account", headers={"Cookie": session, "Accept": "application/json"}))
    except HTTPError as error:
        assert error.code == 403
    else:
        raise AssertionError("An unverified account could see account settings")
    before = snapshot()
    assert post("/email/verification-notification", {}, auth)[0] == 202
    parsed = link_in(delivery(before))
    assert parsed.path.startswith("/verify-email/") and "signature=" in parsed.query
    verify = base + parsed.path + "?" + parsed.query
    for changed, headers in ((verify + "0", {"Cookie": session, "Accept": "application/json"}), (verify, {"Accept": "application/json"})):
        try:
            urlopen(Request(changed, headers=headers))
        except HTTPError as error:
            assert error.code in (401, 403)
        else:
            raise AssertionError("Verification link accepted without a valid signature and session")
    with urlopen(Request(verify, headers={"Cookie": session})) as reply:
        assert reply.geturl() == base + "/account?verified=1"
        assert json.load(reply) == {"email": email, "verified": True}
    status, headers, _ = post("/login", {"email": email, "password": original, "remember": True})
    assert status == 200
    cookie = headers["Set-Cookie"].split(";")[0]
    with urlopen(Request(base + "/me", headers={"Cookie": cookie})) as response:
        assert json.load(response)["user"] == email
    remember = next(value.split(";")[0] for value in headers.get_all("Set-Cookie")
                    if value.startswith("__Host-lara-remember="))
    with sqlite3.connect(database) as db:
        db.execute("UPDATE lara_sessions SET expires=0 WHERE principal=?", (email,))
    artisan("auth:prune")
    def restore():
        with urlopen(Request(base + "/me", headers={"Cookie": remember})) as response:
            assert json.load(response)["user"] == email
            return response.headers["Set-Cookie"].split(";")[0], response.headers["X-CSRF-Token"]
    with ThreadPoolExecutor(max_workers=2) as pool:
        restored = list(pool.map(lambda _: restore(), range(2)))
    for access, csrf in restored:
        with urlopen(Request(base + "/me", headers={"Cookie": access})) as response:
            assert json.load(response)["user"] == email
    assert restored[0][1] == restored[1][1]
    cookie = restored[0][0]
    expired = reset_token()
    with sqlite3.connect(database) as db:
        db.execute("UPDATE password_reset_tokens SET created_at='2000-01-01 00:00:00'")
    form = {"email": email, "password": replacement, "password_confirmation": replacement}
    assert post("/reset-password", dict(form, token=expired))[0] == 422
    reset = dict(form, token=reset_token())
    assert post("/reset-password", dict(reset, password_confirmation=original))[0] == 422
    with ThreadPoolExecutor(max_workers=2) as pool:
        statuses = list(pool.map(lambda _: post("/reset-password", reset)[0], range(2)))
    assert sorted(statuses) == [200, 422]
    try:
        urlopen(Request(base + "/me", headers={"Cookie": cookie, "Accept": "application/json"}))
        raise AssertionError("Old session survived password reset")
    except HTTPError as error:
        assert error.code == 401
    assert post("/login", {"email": email, "password": original})[0] == 401
    assert post("/login", {"email": email, "password": replacement})[0] == 200
    def assert_revoked(recalled):
        try:
            urlopen(Request(base + "/me", headers={"Cookie": recalled, "Accept": "application/json"}))
            raise AssertionError("Revoked remember credential was accepted")
        except HTTPError as error:
            assert error.code == 401
    assert_revoked(remember)
    _, remembered, credentials = post("/login", {"email": email, "password": replacement, "remember": True})
    pair = [value.split(";")[0] for value in remembered.get_all("Set-Cookie")]
    with urlopen(Request(base + "/logout", data=b"", headers={"Cookie": "; ".join(pair), "X-CSRF-Token": credentials["csrf"]})) as response:
        assert response.status == 204
    assert_revoked("; ".join(pair))
    _, active_headers, active = post("/login", {"email": email, "password": replacement})
    auth = {"Cookie": active_headers["Set-Cookie"].split(";")[0], "X-CSRF-Token": active["csrf"]}
    _, other_headers, _ = post("/login", {"email": email, "password": replacement, "remember": True})
    other = "; ".join(value.split(";")[0] for value in other_headers.get_all("Set-Cookie"))
    with urlopen(Request(base + "/csrf-cookie", headers={"Cookie": auth["Cookie"]})) as response:
        assert response.status == 204 and response.headers["Cache-Control"] == "private, no-store"
        xsrf = next(value.split("=", 1)[1].split(";", 1)[0] for value in response.headers.get_all("Set-Cookie")
                    if value.startswith("XSRF-TOKEN="))
        assert xsrf
    with urlopen(Request(base + "/account", headers={"Cookie": auth["Cookie"], "Accept": "text/html"})) as response:
        settings = response.read().decode()
        assert email in settings and "Sign out other devices" in settings and f'value="{active["csrf"]}"' in settings
    assert post("/account/sessions/logout-others", {"current_password": replacement}, {"Cookie": auth["Cookie"]})[0] == 403
    assert post("/account/sessions/logout-others", {"current_password": "incorrect"}, auth)[0] == 401
    with urlopen(Request(base + "/me", headers={"Cookie": other})) as response:
        assert json.load(response)["user"] == email
    assert post("/account/sessions/logout-others", {"current_password": replacement},
                {"Cookie": auth["Cookie"], "X-XSRF-TOKEN": xsrf})[0] == 200
    assert_revoked(other)
    with urlopen(Request(base + "/me", headers={"Cookie": auth["Cookie"]})) as response:
        assert json.load(response)["user"] == email
    change = {"password": original, "password_confirmation": original}
    assert post("/account/password", dict(change, current_password="incorrect"), auth)[0] == 401
    assert post("/account/password", dict(change, current_password=replacement), auth)[0] == 200
    assert_revoked(auth["Cookie"])
    assert post("/login", {"email": email, "password": original})[0] == 200
    before = snapshot()
    assert post("/forgot-password", {"email": "absent@example.org"})[0] == 202
    assert snapshot() == before

    _, active_headers, active = post("/login", {"email": email, "password": original, "remember": True})
    current_cookie = "; ".join(value.split(";")[0] for value in active_headers.get_all("Set-Cookie"))
    auth = {"Cookie": current_cookie, "X-CSRF-Token": active["csrf"]}
    new_email = "new-owner@example.org"
    assert post("/account/email", {"email": new_email, "current_password": "incorrect"}, auth)[0] == 401
    old_api = json.loads(artisan("token:issue", email, "120"))["token"]
    before = set(mailbox.glob("*.json"))
    assert post("/account/email", {"email": new_email, "current_password": original}, auth)[0] == 202
    with sqlite3.connect(database) as db:
        [queued] = db.execute("SELECT payload FROM lara_jobs WHERE name = 'mail.send'")
        assert queued[0].startswith("lara-queue:v1:") and new_email not in queued[0]
    artisan("queue:work", "--once")
    [notice] = set(mailbox.glob("*.json")) - before
    message = json.loads(notice.read_text())
    assert message["to"] == new_email
    parsed = urlsplit(re.search(r"https?://[^ ]+", message["text"]).group(0))
    confirmation = base + parsed.path + "?" + parsed.query
    with urlopen(Request(confirmation, headers={"Cookie": current_cookie})) as response:
        assert response.headers["Referrer-Policy"] == "no-referrer" and b"Confirm email change" in response.read()
    assert post("/login", {"email": new_email, "password": original})[0] == 401
    assert post("/login", {"email": email, "password": original})[0] == 200
    code = re.search(r"[0-9a-f]{64}$", message["text"]).group(0)
    assert post("/account/email/confirm", {"email": "another-address@example.org", "token": code}, auth)[0] == 422
    status, changed_headers, changed = post("/account/email/confirm", {"email": new_email, "token": code}, auth)
    assert status == 200 and changed["csrf"] != active["csrf"]
    assert_revoked(current_cookie)
    try:
        urlopen(Request(base + "/api/me", headers={"Authorization": f"Bearer {old_api}", "Accept": "application/json"}))
    except HTTPError as error:
        assert error.code == 401
    else:
        raise AssertionError("Old API token survived email change")
    updated_cookie = changed_headers["Set-Cookie"].split(";")[0]
    with urlopen(Request(base + "/account", headers={"Cookie": updated_cookie})) as response:
        assert json.load(response) == {"email": new_email, "verified": True}
    assert post("/login", {"email": email, "password": original})[0] == 401
    assert post("/login", {"email": new_email, "password": original})[0] == 200
    assert post("/account/email/confirm", {"email": new_email, "token": code},
                {"Cookie": updated_cookie, "X-CSRF-Token": changed["csrf"]})[0] == 422
    with sqlite3.connect(database) as db:
        db.execute("DELETE FROM lara_accounts WHERE email=?", (new_email,))
        assert db.execute("SELECT 1 FROM lara_sessions WHERE principal=?", (new_email,)).fetchone()
    assert_revoked(updated_cookie)
    for path in ("/profile/share", "/broadcast/announcements"):
        try:
            urlopen(Request(base + path, headers={"Cookie": updated_cookie, "Accept": "application/json"})).close()
        except HTTPError as error:
            assert error.code == 401
        else:
            raise AssertionError(f"Deleted account retained access to {path}")
    status, _, _ = post("/broadcasting/auth", {"socket_id": "123.456", "channel_name": "private-announcements"},
                       {"Cookie": updated_cookie, "X-CSRF-Token": changed["csrf"]})
    assert status == 401
    with urlopen(Request(base + "/login", headers={"Cookie": updated_cookie, "Accept": "text/html"})) as page:
        assert page.geturl() == base + "/login" and b"Sign in" in page.read()
