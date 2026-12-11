"""Exercise managed SQS dispatch and the Cloud runtime agent and event protocols."""
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import socketserver
import subprocess
import tempfile
from threading import Thread

def exercise():
    messages, events, results = [], [], []

    class Protocol(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def respond(self, code, value=None):
            self.send_response(code)
            self.end_headers()
            if value is not None:
                self.wfile.write(json.dumps(value).encode())

        def do_POST(self):
            data = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
            if self.path == '/result':
                results.append(data)
            else:
                if self.headers['X-Amz-Target'] == 'AmazonSQS.GetQueueUrl':
                    assert data['QueueName'] == 'events-blue.fifo'
                    self.respond(200, dict(QueueUrl='https://sqs.example/account/events-blue.fifo'))
                    return
                assert self.headers['X-Amz-Target'] == 'AmazonSQS.SendMessage'
                assert 'Credential=cloud-test/' in self.headers['Authorization']
                assert data['QueueUrl'] == 'https://sqs.example/account/events-blue.fifo'
                messages.append(dict(messageId='provider-id', receiptHandle='receipt', body=data['MessageBody'], attributes={'ApproximateReceiveCount': '1'}))
            self.respond(200, {})

        def do_GET(self):
            assert self.path == '/next'
            if messages:
                self.respond(200, messages.pop(0))
            else:
                self.respond(204)

    class Sink(socketserver.StreamRequestHandler):
        def handle(self):
            events.append(json.loads(self.rfile.readline()))

    with tempfile.TemporaryDirectory() as tmp, HTTPServer(('127.0.0.1', 0), Protocol) as sqs, socketserver.UnixStreamServer(tmp+'/agent', Protocol) as agent, socketserver.UnixStreamServer(tmp+'/events', Sink) as sink:
        for server in (sqs, agent, sink):
            Thread(target=server.serve_forever, daemon=True).start()
        try:
            root = Path(__file__).resolve().parents[1]
            env = dict(os.environ, DB_CONNECTION='sqlite', DB_DATABASE=tmp+'/db', QUEUE_CONNECTION='cloud', AWS_ENDPOINT_URL_SQS='http://127.0.0.1:'+str(sqs.server_port), LARAVEL_CLOUD_LOG_SOCKET='unix://'+tmp+'/events', LARAVEL_CLOUD_MANAGED_QUEUES_CONFIG=json.dumps(dict(connection=dict(queue='events.fifo', suffix='-blue', key='cloud-test', secret='test'),agent=dict(enabled=True,socket=tmp+'/agent'))))
            def artisan(*args, check=True):
                return subprocess.run([env.get('HHVM_BIN', 'hhvm'), '-vRepo.Authoritative=true',f'-vRepo.Path={root}/build/hhvm.hhbc',f'-vServer.SourceRoot={root}', 'artisan.hack',*args],env=env,cwd=root,check=check,stderr=None if check else subprocess.PIPE)
            artisan('migrate', '--force')
            artisan('announce','hello')
            artisan('queue:work','--once')
            assert [e['type'] for e in events] == ['queued','started','processed'], events
            assert results == [dict(messageId='provider-id', receiptHandle='receipt',status='processed')]
            artisan('queue:work','--once')
            messages.append(dict(messageId='invalid-job',receiptHandle='receipt2',attributes={'ApproximateReceiveCount':'3'},body=json.dumps(dict(id='f'*48,name='unregistered',payload=''))))
            assert artisan('queue:work','--once',check=False).returncode != 0
            assert events[-2]['_cloud_event'] == 'failed_job' and events[-2]['job_name'] == 'unregistered'
            assert events[-1]['type'] == 'failed' and results[-1]['messageId'] == 'invalid-job'
        finally:
            for server in (sqs, agent, sink):
                server.shutdown()

if __name__ == '__main__':
    exercise()
