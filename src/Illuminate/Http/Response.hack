namespace Illuminate\Http;

use namespace HH\Lib\{C, Dict, IO, Str, Vec};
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

    // Whether the body is streamed from chunks or a handle, as Symfony's
    // StreamedResponse and BinaryFileResponse are, rather than held.
    public function isStreamed(): bool {
        return $this->chunks is nonnull || $this->source is nonnull;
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

    // Symfony Response's HTTP cache API, which Laravel's Response inherits:
    // the Cache-Control directives, ETag and Last-Modified validators and
    // the conditional-request check. Cache-Control is written with its
    // directives sorted, as Symfony's header bag renders it.

    // Whether the response is successful (2xx).
    public function isSuccessful(): bool {
        return $this->status >= 200 && $this->status < 300;
    }

    private function headerValue(string $name): ?string {
        $wanted = Str\lowercase($name);
        foreach ($this->headers as $key => $value)
            if (Str\lowercase($key) === $wanted) return $value;
        return null;
    }

    // The Cache-Control directives, as name => value (true when bare).
    public function getCacheControlDirectives(): dict<string, arraykey> {
        $header = $this->headerValue('Cache-Control');
        if ($header is null) return dict[];
        $directives = dict[];
        foreach (Str\split($header, ',') as $part) {
            $part = Str\trim($part);
            if ($part === '') continue;
            $pair = Str\split($part, '=', 2);
            $directives[Str\lowercase(Str\trim($pair[0]))] =
                C\count($pair) === 2 ? Str\trim($pair[1], ' "') : 1;
        }
        return $directives;
    }

    private function writeCacheControl(
        dict<string, arraykey> $directives,
    ): void {
        if (C\is_empty($directives)) {
            $this->withoutHeader('Cache-Control');
            return;
        }
        $parts = vec[];
        foreach (Dict\sort_by_key($directives) as $name => $value)
            $parts[] = $value === 1 &&
                !C\contains_key(
                    keyset[
                        'max-age',
                        's-maxage',
                        'stale-if-error',
                        'stale-while-revalidate',
                    ],
                    $name,
                )
                ? $name
                : $name.'='.(string)$value;
        $this->header('Cache-Control', Str\join($parts, ', '));
    }

    public function addCacheControlDirective(
        string $key,
        arraykey $value = 1,
    ): this {
        $directives = $this->getCacheControlDirectives();
        $directives[$key] = $value;
        $this->writeCacheControl($directives);
        return $this;
    }

    public function removeCacheControlDirective(string $key): this {
        $directives = $this->getCacheControlDirectives();
        unset($directives[$key]);
        $this->writeCacheControl($directives);
        return $this;
    }

    // Marks the response as cacheable by shared caches.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setPublic(): this {
        $this->addCacheControlDirective('public');
        return $this->removeCacheControlDirective('private');
    }

    // Marks the response as cacheable by private caches only.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setPrivate(): this {
        $this->removeCacheControlDirective('public');
        return $this->addCacheControlDirective('private');
    }

    // The number of seconds the response stays fresh.
    public function getMaxAge(): ?int {
        $directives = $this->getCacheControlDirectives();
        $age = $directives['s-maxage'] ?? $directives['max-age'] ?? null;
        return $age is null ? null : (int)$age;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setMaxAge(int $value): this {
        return $this->addCacheControlDirective('max-age', $value);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setSharedMaxAge(int $value): this {
        $this->setPublic();
        return $this->addCacheControlDirective('s-maxage', $value);
    }

    public function getEtag(): ?string {
        return $this->headerValue('ETag');
    }

    // Sets the ETag, quoting it when needed; null removes it.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function setEtag(?string $etag = null, bool $weak = false): this {
        if ($etag is null) {
            $this->withoutHeader('ETag');
            return $this;
        }
        if (!Str\starts_with($etag, '"')) $etag = '"'.$etag.'"';
        $this->header('ETag', ($weak ? 'W/' : '').$etag);
        return $this;
    }

    public function getLastModified(): ?\DateTimeImmutable {
        $value = $this->headerValue('Last-Modified');
        if ($value is null) return null;
        $timestamp = \strtotime($value);
        return $timestamp is int
            ? new \DateTimeImmutable('@'.(string)$timestamp)
            : null;
    }

    // Sets Last-Modified as an HTTP date; null removes it.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setLastModified(?\DateTimeInterface $date = null): this {
        if ($date is null) {
            $this->withoutHeader('Last-Modified');
            return $this;
        }
        $this->header(
            'Last-Modified',
            (string)\gmdate('D, d M Y H:i:s', (int)$date->getTimestamp()).
            ' GMT',
        );
        return $this;
    }

    // Symfony's setCache(): etag, last_modified, max_age, s_maxage,
    // stale_if_error, stale_while_revalidate and the boolean directives.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setCache(dict<string, mixed> $options): this {
        $known = keyset[
            'must_revalidate',
            'no_cache',
            'no_store',
            'no_transform',
            'public',
            'private',
            'proxy_revalidate',
            'max_age',
            's_maxage',
            'stale_if_error',
            'stale_while_revalidate',
            'immutable',
            'last_modified',
            'etag',
        ];
        $unknown = Vec\filter(
            Vec\keys($options),
            $key ==> !C\contains_key($known, $key),
        );
        if (!C\is_empty($unknown))
            throw new \InvalidArgumentException(
                'Response does not support the following options: "'.
                Str\join($unknown, '", "').
                '".',
            );
        $etag = $options['etag'] ?? null;
        if ($etag is string) $this->setEtag($etag);
        $modified = $options['last_modified'] ?? null;
        if ($modified is \DateTimeInterface) $this->setLastModified($modified);
        $maxAge = $options['max_age'] ?? null;
        if ($maxAge is nonnull) $this->setMaxAge((int)($maxAge as arraykey));
        $sharedMaxAge = $options['s_maxage'] ?? null;
        if ($sharedMaxAge is nonnull)
            $this->setSharedMaxAge((int)($sharedMaxAge as arraykey));
        foreach (
            dict[
                'stale_if_error' => 'stale-if-error',
                'stale_while_revalidate' => 'stale-while-revalidate',
            ] as $option => $directive
        ) {
            $value = $options[$option] ?? null;
            if ($value is nonnull)
                $this->addCacheControlDirective(
                    $directive,
                    (int)($value as arraykey),
                );
        }
        foreach (
            vec[
                'must_revalidate',
                'no_cache',
                'no_store',
                'no_transform',
                'proxy_revalidate',
                'immutable',
            ] as $option
        ) {
            if (!C\contains_key($options, $option)) continue;
            $directive = Str\replace($option, '_', '-');
            if ($options[$option] === false)
                $this->removeCacheControlDirective($directive);
            else
                $this->addCacheControlDirective($directive);
        }
        if (C\contains_key($options, 'public')) {
            if ($options['public'] === false) $this->setPrivate();
            else $this->setPublic();
        }
        if (C\contains_key($options, 'private')) {
            if ($options['private'] === false) $this->setPublic();
            else $this->setPrivate();
        }
        return $this;
    }

    // Makes the response a 304 Not Modified without a body.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setNotModified(): this {
        $this->setStatusCode(304);
        $this->withoutBody();
        $this->withoutHeader(vec[
            'Allow',
            'Content-Encoding',
            'Content-Language',
            'Content-Length',
            'Content-MD5',
            'Content-Type',
            'Last-Modified',
        ]);
        return $this;
    }

    // Whether the request's validators match this response; if they do,
    // the response becomes a 304.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function isNotModified(\Illuminate\Http\Request $request): bool {
        if ($request->method !== 'GET' && $request->method !== 'HEAD')
            return false;
        $notModified = false;
        $lastModified = $this->headerValue('Last-Modified');
        $modifiedSince = $request->header('If-Modified-Since');
        $ifNoneMatch = $request->header('If-None-Match');
        $etag = $this->getEtag();
        if (
            $ifNoneMatch is nonnull && $ifNoneMatch !== '' && $etag is nonnull
        ) {
            if (Str\starts_with($etag, 'W/')) $etag = Str\slice($etag, 2);
            foreach (Str\split($ifNoneMatch, ',') as $candidate) {
                $candidate = Str\trim($candidate);
                if (Str\starts_with($candidate, 'W/'))
                    $candidate = Str\slice($candidate, 2);
                if ($candidate === $etag || $candidate === '*') {
                    $notModified = true;
                    break;
                }
            }
        } else if ($modifiedSince is nonnull && $lastModified is nonnull) {
            $since = \strtotime($modifiedSince);
            $modified = \strtotime($lastModified);
            $notModified =
                $since is int && $modified is int && $since >= $modified;
        }
        if ($notModified) $this->setNotModified();
        return $notModified;
    }
}
