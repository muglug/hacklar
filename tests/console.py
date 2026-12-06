"""Exercise request-local HSL descriptors with OS pipes and pseudo-terminals."""
import errno
import fcntl
import os
from pathlib import Path
import pty
import select
import signal
import subprocess
import termios
import time

root = Path(__file__).resolve().parents[1]
command = [os.environ.get("HHVM_BIN", "hhvm"), "-vRepo.Authoritative=true",
           f"-vRepo.Path={root / 'build/hhvm.hhbc'}", f"-vServer.SourceRoot={root}",
           str(root / "tests/console.hack")]


def run(*args, data=b""):
    return subprocess.run([*command, *args], input=data, capture_output=True,
                          check=True, timeout=15)


payload = b"large record" * 20000 + b"\r\n\nlast record"
filtered = run("filter", data=payload)
assert filtered.stdout == payload.replace(b"\r\n", b"\n") + b"\n"
assert filtered.stderr == b"end\n"
assert run("prompt", data=b"ignored\n").stdout == b"Hello guest\n"
assert run("prompt", "-n", "-q").stdout == b""
assert run("secret", data=b"piped-not-a-secret\n").stdout == b"Accepted\n"
assert run("secret", "-n", "-q").stdout == b""
missing = subprocess.run([*command, "secret-required"], input=b"piped-not-a-secret\n",
                         capture_output=True, timeout=15)
assert missing.returncode == 2 and not missing.stdout
assert b"Passphrase? An answer is required" in missing.stderr and b"piped-not-a-secret" not in missing.stderr


def terminal_output(master, marker):
    output = b""
    end = time.monotonic() + 10
    while marker not in output:
        readable, _, _ = select.select([master], [], [], max(0, end - time.monotonic()))
        assert readable, output
        output += os.read(master, 4096)
    return output


def restore_checked(slave, original):
    end = time.monotonic() + 5
    while termios.tcgetattr(slave) != original and time.monotonic() < end:
        time.sleep(.02)
    assert termios.tcgetattr(slave) == original, "secret prompt changed terminal settings"


def controlling_terminal():
    os.setsid()
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)


def secret_prompt(arguments, send):
    master, slave = pty.openpty()
    try:
        mode = termios.tcgetattr(slave)
        mode[3] |= termios.ECHO | termios.ECHONL
        mode[3] &= ~termios.ECHOE
        termios.tcsetattr(slave, termios.TCSANOW, mode)
        original = termios.tcgetattr(slave)
        with subprocess.Popen(
            [*command, *arguments], stdin=slave, stdout=slave, stderr=slave,
            preexec_fn=controlling_terminal,
        ) as child:
            try:
                prompt = terminal_output(master, b"Passphrase? ")
                assert b"private fallback" not in prompt
                assert not termios.tcgetattr(slave)[3] & (termios.ECHO | termios.ECHONL)
                send(master, child)
                restore_checked(slave, original)
            finally:
                if child.poll() is None:
                    child.kill()
    finally:
        os.close(master)
        os.close(slave)


def enter_secret(master, child):
    os.write(master, b"short\n")
    retry = terminal_output(master, b"Passphrase? ")
    assert b"Too short" in retry and b"short" not in retry.splitlines()
    os.write(master, b"rocket-salmon\n")
    success = terminal_output(master, b"Accepted")
    assert b"rocket-salmon" not in success and child.wait(timeout=10) == 0


def enter_eof(master, child):
    os.write(master, b"\x04")
    assert b"Input ended" in terminal_output(master, b"Input ended")
    assert child.wait(timeout=10) == 2


def interrupt_prompt(master, child):
    os.write(master, b"\x03")
    assert child.wait(timeout=10) in (-signal.SIGINT, 130)


def interrupt_worker(_, child):
    child.send_signal(signal.SIGINT)
    assert child.wait(timeout=10) == 130


def kill_prompt(_, child):
    child.kill()
    assert child.wait(timeout=10) == -signal.SIGKILL


secret_prompt(["secret"], enter_secret)
secret_prompt(["secret-required"], enter_eof)
secret_prompt(["secret"], interrupt_prompt)
secret_prompt(["secret-worker"], interrupt_worker)
secret_prompt(["secret"], kill_prompt)


master, slave = pty.openpty()
try:
    with subprocess.Popen([*command, "prompt"], stdin=slave, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE) as child:
        os.write(master, b"Ada\n")
        stdout, stderr = child.communicate(timeout=15)
        assert child.returncode == 0 and stdout == b"Name? [guest] Hello Ada\n", (stdout, stderr)
finally:
    os.close(master)
    os.close(slave)
progress = run("progress")
assert progress.stdout == b"Import complete\nRefresh complete\nready\n"
assert progress.stderr == b"result logged\n"
assert run("progress", "-q").stdout == b""
assert run("progress-recover").stdout == b"Refresh failed\nRecovered\n"
master, slave = pty.openpty()
try:
    with subprocess.Popen([*command, "progress"], stdin=subprocess.DEVNULL, stdout=slave,
                          stderr=slave, env={**os.environ, "TERM": "xterm"}) as child:
        os.close(slave)
        slave = None
        assert child.wait(timeout=15) == 0
        display = b""
        while True:
            try:
                chunk = os.read(master, 8192)
            except OSError as failure:
                if failure.errno != errno.EIO:
                    raise
                break
            if not chunk:
                break
            display += chunk
        assert b"\x1b[K[                ] 0/2 Import" in display
        assert b"\x1b[K[========        ] 1/2 two" in display
        assert b"result logged\r\n" in display
        assert b"| Refresh" in display and b"/ Refresh" in display
        assert display.endswith(b"Refresh complete\r\nready\r\n")
finally:
    os.close(master)
    if slave is not None:
        os.close(slave)
print("CLI pipes, EOF, stderr, defaults, secret terminal prompts and progress passed")
