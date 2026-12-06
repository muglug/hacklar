"""Test metadata origin, proxy bypass, role credentials, and AWS signing over HTTP."""
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import subprocess
from threading import Thread
from tempfile import TemporaryDirectory
import sys
from urllib.parse import parse_qs, urlsplit

root = Path(__file__).resolve().parents[1]
command = [os.environ.get("HHVM_BIN", "hhvm"), "-vRepo.Authoritative=true",
           f"-vRepo.Path={root / 'build/hhvm.hhbc'}", f"-vServer.SourceRoot={root}",
           str(root / "tests/aws_credentials.hack")]


class Receiver(BaseHTTPRequestHandler):
    def respond(self, body):
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_PUT(self):
        if self.path != "/latest/api/token" or self.headers.get("X-Aws-Ec2-Metadata-Token-Ttl-Seconds") != "21600":
            self.send_error(400)
            return
        self.server.imds.append(self.path)
        self.respond(b"fixture-imds-token")

    def do_GET(self):
        if self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/trap")
            self.end_headers()
            return
        metadata = "/latest/meta-data/iam/security-credentials/"
        if self.path.startswith(metadata):
            assert self.headers.get("X-Aws-Ec2-Metadata-Token") == "fixture-imds-token"
            self.server.imds.append(self.path)
            if self.path == metadata:
                self.respond(b"fixture-role")
                return
            assert self.path == metadata + "fixture-role"
            self.respond(self.lease())
            return
        if self.path == "/container" and self.headers.get("Authorization") == "fixture-authorization":
            self.server.metadata += 1
            body = self.lease()
        elif self.path == "/signed" and "Credential=REALFIXTURE/" in self.headers.get("Authorization", "") and self.headers.get("X-Amz-Security-Token") == "fixture-session":
            body = b"ok"
        elif self.path.startswith("/fixture-bucket/test.txt?"):
            values = parse_qs(urlsplit(self.path).query)
            assert 0 < int(values["X-Amz-Expires"][0]) <= 120
            assert values["X-Amz-Security-Token"] == ["fixture-session"]
            assert values["X-Amz-Credential"][0].startswith("REALFIXTURE/")
            body = b"ok"
        else:
            if self.path == "/trap":
                self.server.redirected = True
            self.send_error(400)
            return
        self.respond(body)

    @staticmethod
    def lease():
        return json.dumps(dict(AccessKeyId="REALFIXTURE", SecretAccessKey="fixture-secret",
                               Token="fixture-session",
                               Expiration=(datetime.now(timezone.utc) + timedelta(seconds=120)).isoformat())).encode()

    def log_message(self, *_):
        pass


env = {k: v for k, v in os.environ.items()
       if not k.startswith(("AWS_", "TEST_AWS_"))}
env.update(AWS_CONFIG_FILE="/nonexistent", AWS_SHARED_CREDENTIALS_FILE="/nonexistent",
           AWS_EC2_METADATA_DISABLED="true")
subprocess.run(command, check=True, timeout=20, env=env)
with TemporaryDirectory() as temp:
    script = Path(temp) / "credential process.py"
    script.write_text(
        'import json, sys\n'
        'assert sys.argv[1:] == ["arg with spaces", "$literal"]\n'
        'print(json.dumps(dict(Version=1, AccessKeyId="PROCKEY", SecretAccessKey="local-secret")))\n'
    )
    aws_config = Path(temp) / "config"
    aws_config.write_text(f'[default]\ncredential_process = "{sys.executable}" "{script}" "arg with spaces" $literal\n')
    subprocess.run(command, check=True, timeout=20,
                   env=dict(env, TEST_AWS_FIXTURE="process", AWS_CONFIG_FILE=str(aws_config)))
with TemporaryDirectory() as temp, ThreadingHTTPServer(("127.0.0.1", 0), Receiver) as server:
    server.metadata, server.redirected, server.imds = 0, False, []
    worker = Thread(target=server.serve_forever, daemon=True)
    worker.start()
    try:
        origin = f"http://127.0.0.1:{server.server_port}"
        token = Path(temp) / "token"
        token.write_text("fixture-authorization\n")
        base = dict(env, TEST_AWS_ORIGIN=origin, AWS_CONTAINER_AUTHORIZATION_TOKEN="ignored",
                    AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE=str(token))
        subprocess.run(command, check=True, timeout=20,
                       env=dict(base, TEST_AWS_FIXTURE="proxy", AWS_CONTAINER_CREDENTIALS_FULL_URI=origin + "/container",
                                http_proxy="http://127.0.0.1:1", no_proxy="", NO_PROXY=""))
        subprocess.run(command, check=True, timeout=20,
                       env=dict(base, TEST_AWS_FIXTURE="sign", AWS_CONTAINER_CREDENTIALS_FULL_URI=origin + "/container",
                                no_proxy="127.0.0.1", NO_PROXY="127.0.0.1"))
        subprocess.run(command, check=True, timeout=20,
                       env=dict(base, TEST_AWS_FIXTURE="redirect", AWS_CONTAINER_CREDENTIALS_FULL_URI=origin + "/redirect"))
        subprocess.run(command, check=True, timeout=20,
                       env=dict(env, TEST_AWS_FIXTURE="proxy", AWS_EC2_METADATA_DISABLED="false",
                                AWS_EC2_METADATA_SERVICE_ENDPOINT=origin, http_proxy="http://127.0.0.1:1",
                                no_proxy="", NO_PROXY=""))
        assert server.metadata == 2 and not server.redirected
        assert server.imds == ["/latest/api/token", "/latest/meta-data/iam/security-credentials/",
                               "/latest/meta-data/iam/security-credentials/fixture-role"]
    finally:
        server.shutdown()
        worker.join()
print("AWS metadata process credentials, IMDSv2, proxy bypass, redirect rejection and credential signing passed")
