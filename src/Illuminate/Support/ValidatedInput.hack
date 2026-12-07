namespace Illuminate\Support;

use namespace HH\Lib\Vec;
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Http\UploadedFile;
use type Illuminate\Support\Traits\DataKeys;
use type Hacklar\DataPath;

final class ValidatedInput implements Arrayable<arraykey, mixed> {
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

    public function file(
        arraykey $key,
        ?UploadedFile $default = null,
    ): ?UploadedFile {
        $value = $this->input($key);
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
}
