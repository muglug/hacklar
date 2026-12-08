namespace Illuminate\Http\Concerns;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Http\{UploadedFile, UploadedFileTree};
use type Illuminate\Support\Traits\DataKeys;
use type Hacklar\DataPath;

type RequestInputKeys = DataKeys;

trait InteractsWithInput {
    require class \Illuminate\Http\Request;
    use \Illuminate\Support\Traits\InteractsWithData;

    public dict<string, string> $headers = dict[];
    public dict<string, string> $cookies = dict[];
    private dict<arraykey, mixed> $uploads = dict[];
    private dict<arraykey, ?UploadedFileTree> $convertedFiles = dict[];
    // Server parameters given to Request::create(); server() derives the
    // rest from the request.
    private dict<string, mixed> $serverParameters = dict[];

    abstract protected function mergedInput(): dict<arraykey, mixed>;

    // Laravel's server(): one parameter, or all of them for a null key. The
    // values are derived from the request, over any create() was given.
    public function server(?string $key = null, mixed $default = null): mixed {
        $server = dict[
            'REQUEST_METHOD' => $this->method(),
            'REQUEST_URI' =>
                $this->path.($this->rawQuery === '' ? '' : '?'.$this->rawQuery),
            'QUERY_STRING' => $this->rawQuery,
            'REMOTE_ADDR' => $this->remoteAddress,
            'SERVER_NAME' => $this->host(),
        ];
        if ($this->secure()) $server['HTTPS'] = 'on';
        foreach ($this->headers as $name => $value) {
            $server['HTTP_'.Str\uppercase(Str\replace($name, '-', '_'))] =
                $value;
        }
        $server = Dict\merge($this->serverParameters, $server);
        return $key is null ? $server : idx($server, $key, $default);
    }

    // A top-level body parameter, or all of them for a null key. A JSON
    // request's body parameters are its decoded body.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Form consumers may supply a fallback. */
    public function post(?arraykey $key = null, mixed $default = null): mixed {
        return $this->retrieveItem('request', $key, $default);
    }

    // Laravel's retrieveItem(): one top-level value from a parameter bag
    // (query, request, cookies, headers or server), or the whole bag for a
    // null key.
    protected function retrieveItem(
        string $source,
        ?arraykey $key,
        mixed $default,
    ): mixed {
        switch ($source) {
            case 'query':
                $bag = $this->query;
                break;
            case 'request':
                $bag = $this->requestBag();
                break;
            case 'cookies':
                $bag = dict<arraykey, mixed>($this->cookies);
                break;
            case 'headers':
                $bag = dict<arraykey, mixed>($this->headers);
                break;
            case 'server':
                $bag = dict<arraykey, mixed>(
                    $this->server() as KeyedContainer<_, _>,
                );
                break;
            default:
                throw new \InvalidArgumentException(
                    'Unknown request parameter bag ['.$source.'].',
                );
        }
        if ($key is null) return $bag;
        // Symfony's input bags read a null value as missing.
        if ($source === 'query' || $source === 'request')
            return $bag[$key] ?? $default;
        if ($source === 'headers' && $key is string)
            $key = Str\lowercase($key);
        return idx($bag, $key, $default);
    }

    // A top-level query parameter, or all of them for a null key.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Query consumers may supply a fallback. */
    public function query(?arraykey $key = null, mixed $default = null): mixed {
        return $this->retrieveItem('query', $key, $default);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Callers may scope the input to keys. */
    public function fluent(?DataKeys $key = null): \Illuminate\Support\Fluent {
        return new \Illuminate\Support\Fluent($this->array($key));
    }

    public function input(?arraykey $key = null, mixed $default = null): mixed {
        return $this->data($key, $default);
    }

    public function hasHeader(string $key): bool {
        return $this->header($key) is nonnull;
    }

    public function header(string $key, ?string $default = null): ?string {
        $name = Str\lowercase($key);
        $value = $this->headers[$name] ?? null;
        if ($value is nonnull) return $value;
        foreach ($this->headers as $stored => $value) {
            if (Str\lowercase($stored) === $name) return $value;
        }
        return $default;
    }

    public function bearerToken(): ?string {
        $header = $this->header('Authorization') ?? '';
        $position = Str\search_last(Str\lowercase($header), 'bearer ');
        if ($position is null) return null;

        $token = Str\slice($header, $position + 7);
        return Str\split($token, ',', 2)[0];
    }

    public function hasCookie(string $key): bool {
        return $this->cookie($key) is nonnull;
    }

    public function cookie(string $key, ?string $default = null): ?string {
        return $this->cookies[$key] ?? $default;
    }

    public function keys(): vec<arraykey> {
        return Vec\concat(
            Vec\keys($this->mergedInput()),
            Vec\keys($this->uploads),
        );
    }

    public function all(
        ?RequestInputKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        $input =
            $this->mergeFilesWithInput($this->mergedInput(), $this->allFiles());
        if (
            $keys is null ||
            $keys === vec[] ||
            $keys === '' ||
            $keys === '0' ||
            $keys === 0
        ) return $input;

        return self::selectInputPaths($input, $keys, $more);
    }

    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $key is null
            ? $this->mergedInput()
            : DataPath::get($this->mergedInput(), $key, $default);
    }

    public function allFiles(): dict<arraykey, UploadedFileTree> {
        $files = dict[];
        foreach ($this->uploads as $key => $_upload) {
            $file = $this->convertedFile($key);
            if ($file is nonnull) $files[$key] = $file;
        }
        return $files;
    }

    public function files(string $field): dict<string, UploadedFile> {
        return UploadedFile::flatten($field, $this->convertedFile($field));
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel's fallback for a missing upload. */
    public function file<T super ?UploadedFile>(
        string $key,
        T $default = null,
    ): T {
        $base = Str\split($key, '.', 2)[0];
        return $this->files($base)[$key] ?? $default;
    }

    public function hasFile(string $path): bool {
        $base = Str\split($path, '.', 2)[0];
        $value = self::readInputPath(
            dict[$base => $this->convertedFile($base)],
            $path,
            null,
        );
        return $this->isValidFile($value) ||
            (
                ($value is dict<_, _> || $value is vec<_>) &&
                C\any($value, $file ==> $this->isValidFile($file))
            );
    }

    // Laravel's isValidFile(): an uploaded file with a path.
    protected function isValidFile(mixed $file): bool {
        return $file is UploadedFile && $file->path() !== '';
    }

    // The uploaded file at the key as an image, or null when there is none.
    public function image(string $key): ?\Illuminate\Image\Image {
        $file = $this->file($key);
        if (!($file is UploadedFile)) return null;
        return new \Illuminate\Image\Image(() ==> $file->get(), $file);
    }

    // Laravel's convertUploadedFiles(): Symfony uploads become Laravel's.
    // Uploads here are PHP's $_FILES arrays or UploadedFile values; each
    // becomes an UploadedFile tree, or null when no file was sent.
    protected function convertUploadedFiles(
        dict<arraykey, mixed> $files,
    ): dict<arraykey, ?UploadedFileTree> {
        $converted = dict[];
        foreach ($files as $key => $file) {
            $converted[$key] =
                $file is UploadedFile ? $file : UploadedFile::convert($file);
        }
        return $converted;
    }

    // Laravel's dump(): var_dump the input, or only the given keys.
    public function dump(RequestInputKeys $keys = vec[]): this {
        \var_dump($keys !== vec[] ? $this->only($keys) : $this->all());
        return $this;
    }

    // Laravel's Dumpable dd(): dump and end the script.
    public function dd(RequestInputKeys $keys = vec[]): noreturn {
        $this->dump($keys);
        exit(1);
    }

    private function convertedFile(arraykey $field): ?UploadedFileTree {
        if (!C\contains_key($this->convertedFiles, $field)) {
            $this->convertedFiles[$field] = $this->convertUploadedFiles(
                dict[$field => $this->uploads[$field] ?? null],
            )[$field];
        }
        return $this->convertedFiles[$field];
    }

    protected function mergeFilesWithInput(
        dict<arraykey, mixed> $input,
        dict<arraykey, UploadedFileTree> $files,
    ): dict<arraykey, mixed> {
        foreach ($files as $key => $file) {
            $value = $input[$key] ?? null;
            if (
                $value is null ||
                ($value is string && Str\trim($value) === '') ||
                (
                    ($value is dict<_, _> || $value is vec<_>) &&
                    C\is_empty($value)
                )
            ) {
                $input[$key] = $file;
            } else if (
                ($value is dict<_, _> || $value is vec<_>) &&
                ($file is dict<_, _> || $file is vec<_>)
            ) {
                $merged = $this->mergeFilesWithInput(dict($value), dict($file));
                $input[$key] = $value is vec<_> && \HH\is_list_like($merged)
                    ? vec($merged)
                    : $merged;
            }
        }
        return $input;
    }

}
