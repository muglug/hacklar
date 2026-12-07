namespace Illuminate\Http;

use namespace HH\Lib\IO;
use type Illuminate\Contracts\Support\{Arrayable, Jsonable};

// Laravel's Response over Symfony's: the constructor takes the content,
// status and headers, and setContent turns arrays, Arrayable, Jsonable and
// JsonSerializable values into JSON. JsonResponse and RedirectResponse
// extend it, as Laravel's extend Symfony's subclasses.
/* HAKANA_IGNORE[MissingFinalOrAbstract] JsonResponse and RedirectResponse extend it. */
class Response {
    use ResponseTrait;

    private ?(function(): Traversable<string>) $chunks = null;
    private ?IO\CloseableReadHandle $source = null;

    public static function fromHandle(
        IO\CloseableReadHandle $source,
        dict<string, string> $headers,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\Response('', 200, $headers);
        $response->source = $source;
        return $response;
    }

    public static function stream(
        string $type,
        (function(): Traversable<string>) $chunks,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\Response(
            '',
            200,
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
    public int $status;
    public string $body = '';
    public dict<string, string> $headers;

    public function __construct(
        mixed $content = '',
        int $status = 200,
        dict<string, string> $headers = dict[],
    ) {
        $this->headers = $headers;
        $this->status = $status;
        $this->setContent($content);
    }

    // Laravel's response()->json(): a JsonResponse for the data.
    public static function json(mixed $data, int $status = 200): JsonResponse {
        return new JsonResponse($data, $status);
    }

    public function getStatusCode(): int {
        return $this->status;
    }

    // Symfony's setStatusCode; the reason phrase comes from the status.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Symfony. */
    public function setStatusCode(int $code): this {
        if ($code < 100 || $code >= 600) {
            throw new \InvalidArgumentException(
                'The HTTP status code "'.(string)$code.'" is not valid.',
            );
        }
        $this->status = $code;
        return $this;
    }

    public function getContent(): string {
        return $this->body;
    }

    // Arrays, Arrayable, Jsonable and JsonSerializable values become a JSON
    // body with a JSON content type; scalars become text, and a response
    // its content. The value is kept as the original content.
    public function setContent(mixed $content): this {
        $this->original = $content;
        if ($this->shouldBeJson($content)) {
            $this->header('Content-Type', 'application/json');
            $this->body = $this->morphToJson($content);
        } else if ($content is Response) {
            $this->body = $content->getContent();
        } else if ($content is null) {
            $this->body = '';
        } else if ($content is string || $content is num) {
            $this->body = (string)$content;
        } else if ($content is bool) {
            $this->body = $content ? '1' : '';
        } else {
            throw new \UnexpectedValueException(
                'The Response content must be a string or JSON-serializable, '.
                \get_class($content).
                ' given.',
            );
        }
        return $this;
    }

    protected function shouldBeJson(mixed $content): bool {
        return $content is AnyArray<_, _> ||
            $content is Arrayable<_, _> ||
            $content is Jsonable ||
            $content is \JsonSerializable;
    }

    protected function morphToJson(mixed $content): string {
        if ($content is Jsonable) return $content->toJson();
        $value = $content is Arrayable<_, _> ? $content->toArray() : $content;
        $error = null;
        $encoded = \json_encode_with_error($value, inout $error);
        if (!($encoded is string)) {
            throw new \InvalidArgumentException(
                $error is nonnull ? $error[1] : 'Malformed JSON',
            );
        }
        return $encoded;
    }

    // The chunk producer of a streamed response.
    public function getCallback(): ?(function(): Traversable<string>) {
        return $this->chunks;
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
