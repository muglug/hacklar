"""Exercise CLI tick timers and native SIGTERM shutdown."""
import os
from pathlib import Path
import select
import subprocess

root = Path(__file__).resolve().parents[1]
command = [
    os.environ.get("HHVM_BIN", "hhvm"),
    "-vRepo.Authoritative=true",
    f"-vRepo.Path={root / 'build/hhvm.hhbc'}",
    f"-vServer.SourceRoot={root}",
    str(root / "tests/ticks.hack"),
]
subprocess.run(command, check=True, timeout=15)
with subprocess.Popen(
    [*command, "signal"], stdout=subprocess.PIPE, stderr=subprocess.PIPE
) as child:
    try:
        readable, _, _ = select.select([child.stdout], [], [], 10)
        assert readable and child.stdout.readline() == b"ready\n"
        child.terminate()
        output, errors = child.communicate(timeout=10)
        assert child.returncode == 0 and output == b"flushed\n", (output, errors)
    finally:
        if child.poll() is None:
            child.kill()
print("Process tick SIGTERM passed")
