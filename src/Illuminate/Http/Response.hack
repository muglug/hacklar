namespace Illuminate\Http;

use namespace HH\Lib\IO;
final class Response {
    use ResponseTrait;

    private ?(function(): Traversable<string>) $chunks = null;
    private ?IO\CloseableReadHandle $source = null;

    public static function fromHandle(
        IO\CloseableReadHandle $source,
        dict<string, string> $headers,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\Response(200, '', $headers);
        $response->source = $source;
        return $response;
    }

    public static function stream(
        string $type,
        (function(): Traversable<string>) $chunks,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\Response(
            200,
            '',
            dict['Content-Type' => $type],
        );
        $response->chunks = $chunks;
        return $response;
    }

    public static function file(
        string $path,
        string $type,
        ?string $downloadName = null,
    ): \Illuminate\Http\Response {
        $handle = \fopen($path, 'rb');
        if (!($handle is resource))
            throw new \Hacklar\HttpError(404, 'File not found');
        $response = self::stream($type, () ==> self::readChunks($handle));
        if ($downloadName is nonnull) {
            invariant(
                $downloadName !== '' &&
                    !\HH\Lib\Regex\matches(
                        $downloadName,
                        re'/[\x00-\x1f\x7f\/\\\\]/',
                    ),
                'Invalid download name',
            );
            $response->headers['Content-Disposition'] =
                "attachment; filename*=UTF-8''".\rawurlencode($downloadName);
        }
        return $response;
    }

    private static function readChunks(
        resource $handle,
    ): \Generator<int, string, void> {
        try {
            while (!\feof($handle)) {
                $chunk = \fread($handle, 65536);
                invariant($chunk is string, 'Failed to read file');
                if ($chunk !== '') yield $chunk;
            }
        } finally {
            \fclose($handle);
        }
    }

    public vec<string> $additionalCookies = vec[];
    public function __construct(
        public int $status,
        public string $body,
        public dict<string, string> $headers = dict[],
    ) {
        $this->original = $body;
    }

    public static function json(
        mixed $data,
        int $status = 200,
    ): \Illuminate\Http\Response {
        $encoded = \json_encode($data);
        invariant($encoded is string, 'Cannot encode response as JSON');
        $response = new \Illuminate\Http\Response(
            $status,
            $encoded,
            dict['Content-Type' => 'application/json'],
        );
        $response->original = $data;
        return $response;
    }

    public function withoutBody(): void {
        $this->body = '';
        $this->chunks = null;
        $this->source?->close();
        $this->source = null;
    }
    private function sendHeaders(): void {
        \http_response_code($this->status);
        foreach ($this->headers as $key => $value) {
            \header($key.': '.$value);
            foreach ($this->additionalHeaders[$key] ?? vec[] as $additional)
                \header($key.': '.$additional, false);
        }
        foreach ($this->additionalCookies as $cookie)
            \header('Set-Cookie: '.$cookie, false);
    }
    public async function sendAsync(): Awaitable<void> {
        $source = $this->source;
        if ($source is null) {
            $this->send();
            return;
        }
        $this->source = null;
        using $source->closeWhenDisposed();
        $this->sendHeaders();
        $output = IO\request_output();
        while (true) {
            $chunk = await $source->readAllowPartialSuccessAsync(65536);
            if ($chunk === '') return;
            await $output->writeAllAsync($chunk);
            \flush();
        }
    }
    public function send(): void {
        invariant($this->source is null, 'Call sendAsync for handle responses');
        $this->sendHeaders();
        $chunks = $this->chunks;
        if ($chunks is null) echo $this->body;
        else
            foreach ($chunks() as $chunk) {
                echo $chunk;
                \flush();
            }
    }
}
