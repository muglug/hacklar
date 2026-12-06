namespace Illuminate\Http\Concerns;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Http\{UploadedFile, UploadedFileTree};
use type Illuminate\Support\Traits\DataKeys;
use type Lara\DataPath;

type RequestInputKeys = DataKeys;

trait InteractsWithInput {
    use \Illuminate\Support\Traits\InteractsWithData;

    public dict<string, string> $headers = dict[];
    public dict<string, string> $cookies = dict[];
    private dict<arraykey, mixed> $uploads = dict[];
    private dict<arraykey, ?UploadedFileTree> $convertedFiles = dict[];

    abstract public function input(): dict<arraykey, mixed>;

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
        return Vec\concat(Vec\keys($this->input()), Vec\keys($this->uploads));
    }

    public function all(
        ?RequestInputKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        $input = self::mergeFilesWithInput($this->input(), $this->allFiles());
        if (
            $keys is null ||
            $keys === vec[] ||
            $keys === '' ||
            $keys === '0' ||
            $keys === 0
        ) return $input;

        $selected = dict[];
        $paths = $keys is vec<_> ? $keys : Vec\concat(vec[$keys], $more);
        foreach ($paths as $path) {
            $value = self::readInputPath($input, $path, null);
            if ($path is int) {
                $selected[$path] = $value;
            } else {
                self::writeInputPath(inout $selected, $path, $value);
            }
        }
        return $selected;
    }

    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $key is null
            ? $this->input()
            : DataPath::get($this->input(), $key, $default);
    }

    public function inputValue(arraykey $key, mixed $default = null): mixed {
        return $this->data($key, $default);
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

    public function file(string $path): ?UploadedFile {
        $base = Str\split($path, '.', 2)[0];
        return $this->files($base)[$path] ?? null;
    }

    public function hasFile(string $path): bool {
        $base = Str\split($path, '.', 2)[0];
        $value = self::readInputPath(
            dict[$base => $this->convertedFile($base)],
            $path,
            null,
        );
        return $value is UploadedFile ||
            (
                ($value is dict<_, _> || $value is vec<_>) &&
                C\any($value, $file ==> $file is UploadedFile)
            );
    }

    private function convertedFile(arraykey $field): ?UploadedFileTree {
        if (!C\contains_key($this->convertedFiles, $field)) {
            $this->convertedFiles[$field] =
                UploadedFile::convert($this->uploads[$field] ?? null);
        }
        return $this->convertedFiles[$field];
    }

    private static function mergeFilesWithInput(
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
                $merged = self::mergeFilesWithInput(dict($value), dict($file));
                $input[$key] = $value is vec<_> && \HH\is_list_like($merged)
                    ? vec($merged)
                    : $merged;
            }
        }
        return $input;
    }

}
