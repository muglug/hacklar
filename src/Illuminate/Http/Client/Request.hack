namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};

case type RequestHeaderValue = string | vec<string>;
case type RequestData = dict<arraykey, mixed> | vec<mixed>;

final class Request {
    private dict<string, vec<string>> $headerValues = dict[];
    private ?RequestData $decoded = null;
    private dict<arraykey, mixed> $attributes = dict[];

    public function __construct(
        private string $method,
        private string $url,
        private dict<string, string> $wireHeaders,
        private ?string $body,
    ) {
        foreach ($wireHeaders as $name => $value) {
            $key = Str\lowercase($name);
            $this->headerValues[$key] =
                Vec\concat($this->headerValues[$key] ?? vec[], vec[$value]);
        }
    }

    public function method(): string {
        return $this->method;
    }

    // The URL as a Uri.
    public function uri(): \Illuminate\Support\Uri {
        return \Illuminate\Support\Uri::of($this->url);
    }

    public function url(): string {
        return $this->url;
    }

    public function hasHeader(
        string $key,
        ?RequestHeaderValue $value = null,
    ): bool {
        $values = $this->header($key);
        if (C\is_empty($values)) return false;
        if ($value is null) return true;
        $expected = $value is string ? vec[$value] : $value;
        return C\every($expected, $item ==> C\contains($values, $item));
    }

    public function hasHeaders(
        dict<string, ?RequestHeaderValue> $headers,
    ): bool {
        foreach ($headers as $name => $value)
            if (!$this->hasHeader($name, $value)) return false;
        return true;
    }

    public function header(string $key): vec<string> {
        return $this->headerValues[Str\lowercase($key)] ?? vec[];
    }

    public function headers(): dict<string, vec<string>> {
        return $this->headerValues;
    }

    public function body(): string {
        return $this->body ?? '';
    }

    public function withHeader(string $name, string $value): this {
        $headers = $this->headersWithout($name);
        $headers[Str\lowercase($name)] = $value;
        return new self($this->method, $this->url, $headers, $this->body);
    }

    public function withoutHeader(string $name): this {
        return new self(
            $this->method,
            $this->url,
            $this->headersWithout($name),
            $this->body,
        );
    }

    public function withBody(?string $body): this {
        return new self(
            $this->method,
            $this->url,
            $this->headersWithout('content-length'),
            $body,
        );
    }

    public function transfer(): (dict<string, string>, ?string) {
        return tuple($this->wireHeaders, $this->body);
    }

    private function headersWithout(string $name): dict<string, string> {
        $lower = Str\lowercase($name);
        return Dict\filter_keys(
            $this->wireHeaders,
            $key ==> Str\lowercase($key) !== $lower,
        );
    }

    private function mediaType(): string {
        return Str\lowercase(Str\trim(
            Str\split($this->header('Content-Type')[0] ?? '', ';', 2)[0],
        ));
    }

    public function isJson(): bool {
        $mime = $this->mediaType();
        return $mime === 'application/json' || Str\ends_with($mime, '+json');
    }

    public function isForm(): bool {
        return $this->mediaType() === 'application/x-www-form-urlencoded';
    }

    public function isMultipart(): bool {
        return Str\starts_with($this->mediaType(), 'multipart/');
    }

    public function data(): RequestData {
        if ($this->decoded is nonnull) return $this->decoded;
        $parsed = $this->parseData();
        $this->decoded = $parsed;
        return $parsed;
    }

    // Replaces the decoded data, as Laravel's fake does for multipart parts.
    public function withData(RequestData $data): this {
        $this->decoded = $data;
        return $this;
    }

    public function attributes(): dict<arraykey, mixed> {
        return $this->attributes;
    }

    public function setRequestAttributes(
        dict<arraykey, mixed> $attributes,
    ): this {
        $this->attributes = $attributes;
        return $this;
    }

    // Whether a multipart part has this name, and optionally these contents
    // and file name.
    public function hasFile(
        string $name,
        ?string $value = null,
        ?string $filename = null,
    ): bool {
        if (!$this->isMultipart()) return false;
        $data = $this->data();
        if (!($data is vec<_>)) return false;
        foreach ($data as $file) {
            if (!($file is dict<_, _>)) continue;
            $fields = dict<arraykey, mixed>($file);
            if (
                \HH\idx($fields, 'name') === $name &&
                ($value is null || \HH\idx($fields, 'contents') === $value) &&
                (
                    $filename is null ||
                    \HH\idx($fields, 'filename') === $filename
                )
            ) return true;
        }
        return false;
    }

    protected function parameters(): dict<arraykey, mixed> {
        return self::parseFields($this->body());
    }

    protected function json(): RequestData {
        $parsed = \json_decode($this->body(), true, 512, \JSON_FB_HACK_ARRAYS);
        if ($parsed is dict<_, _>) return $parsed;
        if ($parsed is vec<_>) return $parsed;
        return dict[];
    }

    public function offsetExists(arraykey $offset): bool {
        $data = $this->data();
        return $data is vec<_>
            ? $offset is int && ($data[$offset] ?? null) is nonnull
            : ($data[$offset] ?? null) is nonnull;
    }

    public function offsetGet(arraykey $offset): mixed {
        $data = $this->data();
        if ($data is vec<_>)
            return $offset is int ? $data[$offset] ?? null : null;
        return $data[$offset] ?? null;
    }

    public function offsetSet(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ arraykey $offset, /* HAKANA_IGNORE[UnusedParameter] Laravel API. */ mixed $value): noreturn {
        throw new \LogicException(
            'Request data may not be mutated using array access.',
        );
    }

    public function offsetUnset(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ arraykey $offset): noreturn {
        throw new \LogicException(
            'Request data may not be mutated using array access.',
        );
    }

    private function parseData(): RequestData {
        if ($this->isForm() && $this->body() !== '')
            return $this->parameters();
        if ($this->isJson()) return $this->json();
        if ($this->isMultipart()) return $this->multipartParts();
        $query = Str\split($this->url, '?', 2)[1] ?? null;
        if ($this->method === 'GET' && $query is nonnull)
            return self::parseFields($query);
        return dict[];
    }

    // Decodes the parts PendingRequest encoded, as name, contents and
    // filename entries like Laravel's multipart option.
    private function multipartParts(): vec<mixed> {
        $type = $this->header('Content-Type')[0] ?? '';
        $match = Regex\first_match($type, re'/;\s*boundary="?([^";]+)"?/i');
        if ($match is null) return vec[];
        $parts = vec[];
        $sections = Str\split($this->body(), '--'.$match[1]);
        foreach (Vec\slice($sections, 1) as $section) {
            if (Str\starts_with($section, '--')) break;
            $section =
                Str\strip_suffix(Str\strip_prefix($section, "\r\n"), "\r\n");
            $split = Str\split($section, "\r\n\r\n", 2);
            if (C\count($split) < 2) continue;
            $disposition = '';
            foreach (Str\split($split[0], "\r\n") as $line) {
                $header = Str\split($line, ':', 2);
                if (
                    Str\lowercase(Str\trim($header[0])) ===
                        'content-disposition'
                )
                    $disposition = Str\trim($header[1] ?? '');
            }
            $name = Regex\first_match($disposition, re'/;\s*name="([^"]*)"/');
            if ($name is null) continue;
            $part = dict['name' => $name[1], 'contents' => $split[1]];
            $filename =
                Regex\first_match($disposition, re'/;\s*filename="([^"]*)"/');
            if ($filename is nonnull) $part['filename'] = $filename[1];
            $parts[] = $part;
        }
        return $parts;
    }

    private static function parseFields(
        string $encoded,
    ): dict<arraykey, mixed> {
        $fields = dict[];
        \parse_str($encoded, inout $fields);
        return $fields as dict<_, _>;
    }
}
