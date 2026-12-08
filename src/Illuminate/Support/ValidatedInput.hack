namespace Illuminate\Support;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Http\UploadedFile;
use type Illuminate\Support\Traits\DataKeys;
use type Hacklar\DataPath;

final class ValidatedInput
    implements
        Arrayable<arraykey, mixed>,
        \Illuminate\Contracts\Support\ValidatedData,
        \HackCompat\Support\InteractsWithData {
    use \Illuminate\Support\Traits\Dumpable;
    use \Illuminate\Support\Traits\InteractsWithData;

    public function __construct(private dict<arraykey, mixed> $input) {}

    <<__Override>>
    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        return $keys is null || $keys === vec[]
            ? $this->input
            : self::selectInputPaths($this->input, $keys, $more);
    }

    // Writes the input, or the given keys of it, with var_dump (Laravel's
    // VarDumper).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function dump(mixed ...$keys): this {
        $paths = Vec\map($keys, $key ==> $key as arraykey);
        \var_dump(C\is_empty($paths) ? $this->all() : $this->only($paths));
        return $this;
    }

    public function input(?arraykey $key = null, mixed $default = null): mixed {
        return $key is null
            ? $this->input
            : DataPath::get($this->input, $key, $default);
    }

    <<__Override>>
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $this->input($key, $default);
    }

    public function keys(): vec<arraykey> {
        return Vec\keys($this->input);
    }

    // The uploaded file at the key, otherwise the default, which need not
    // be a file.
    public function file<T super ?UploadedFile>(
        arraykey $key,
        T $default = null,
    ): T {
        $value = $this->input($key, $default);
        return $value is UploadedFile ? $value : $default;
    }

    public function merge(dict<arraykey, mixed> $items): ValidatedInput {
        $merged = dict[];
        $index = 0;
        foreach (vec[$this->input, $items] as $input) {
            foreach ($input as $key => $value) {
                if ($key is int) {
                    $key = $index;
                    $index++;
                }
                $merged[$key] = $value;
            }
        }
        return new ValidatedInput($merged);
    }

    public function toArray(): dict<arraykey, mixed> {
        return $this->input;
    }

    public function getIterator(): \HH\KeyedIterator<arraykey, mixed> {
        foreach ($this->input as $key => $value)
            yield $key => $value;
    }

    public function offsetExists(arraykey $key): bool {
        return ($this->input[$key] ?? null) is nonnull;
    }

    public function offsetGet(arraykey $key): mixed {
        return $this->input[$key] ?? null;
    }

    // A null key appends at the next integer index, as PHP's $input[] does.
    public function offsetSet(?arraykey $key, mixed $value): void {
        if ($key is null) {
            $next = 0;
            foreach (Vec\keys($this->input) as $existing) {
                if ($existing is int && $existing >= $next)
                    $next = $existing + 1;
            }
            $key = $next;
        }
        $this->input[$key] = $value;
    }

    public function offsetUnset(arraykey $key): void {
        if (C\contains_key($this->input, $key)) unset($this->input[$key]);
    }

    // InteractsWithData's isBackedEnum, declared here rather than on the
    // trait, as a method added to that trait sends Hakana into a stack
    // overflow. Every Hack enum has a base type, so any enum's name
    // qualifies.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function isBackedEnum(mixed $enumClass): bool {
        return $enumClass is string && \enum_exists($enumClass);
    }
}
