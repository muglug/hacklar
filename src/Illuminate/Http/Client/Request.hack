namespace Illuminate\Http\Client;

use namespace HH\Lib\{C, Dict, Str, Vec};

case type RequestHeaderValue = string | vec<string>;
case type RequestData = dict<arraykey, mixed> | vec<mixed>;

final class Request {
    private dict<string, vec<string>> $headerValues = dict[];
    private ?RequestData $decoded = null;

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

    public function header(string $name): vec<string> {
        return $this->headerValues[Str\lowercase($name)] ?? vec[];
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

    private function parseData(): RequestData {
        if ($this->isForm() && $this->body() !== '')
            return self::parseFields($this->body());
        if ($this->isJson()) {
            $parsed =
                \json_decode($this->body(), true, 512, \JSON_FB_HACK_ARRAYS);
            if ($parsed is dict<_, _>) return $parsed;
            if ($parsed is vec<_>) return $parsed;
        }
        $query = Str\split($this->url, '?', 2)[1] ?? null;
        if ($this->method === 'GET' && $query is nonnull)
            return self::parseFields($query);
        return dict[];
    }

    private static function parseFields(
        string $encoded,
    ): dict<arraykey, mixed> {
        $fields = dict[];
        \parse_str($encoded, inout $fields);
        return $fields as dict<_, _>;
    }
}
