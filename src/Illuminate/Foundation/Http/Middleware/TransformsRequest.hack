namespace Illuminate\Foundation\Http\Middleware;

use namespace HH\Lib\Str;
use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

type RequestSkipCallback = (function(Request): bool);

// Rewrites every query and body input value through transform(), keyed by
// its dotted path.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's TransformsRequest is concrete and subclassed. */
class TransformsRequest {
    protected int $maxKeyBytes = 20 * 1024 * 1024;
    protected int $keyBytes = 0;

    public function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $this->keyBytes = 0;
        $this->clean($request);
        return $next($request);
    }

    // Each bag is replaced only when a value changed, so unchanged input
    // is not copied.
    protected function clean(Request $request): void {
        $query = $this->cleanParameterBag($request->query);
        if ($query !== $request->query) $request->query = $query;
        if ($request->isJson()) {
            $json = $request->json();
            $cleaned = $this->cleanParameterBag($json);
            if ($cleaned !== $json) $request->replace($cleaned);
        } else {
            $form = $this->cleanParameterBag($request->form);
            if ($form !== $request->form) $request->form = $form;
        }
    }

    protected function cleanParameterBag(
        dict<arraykey, mixed> $bag,
    ): dict<arraykey, mixed> {
        return $this->cleanArray($bag);
    }

    protected function cleanArray(
        dict<arraykey, mixed> $data,
        string $keyPrefix = '',
    ): dict<arraykey, mixed> {
        $prefixLength = Str\length($keyPrefix);
        foreach ($data as $key => $value) {
            $this->keyBytes += $prefixLength + Str\length((string)$key);
            if ($this->keyBytes > $this->maxKeyBytes)
                throw new \Illuminate\Http\Exceptions\PostTooLargeException(
                    'The cumulative size of the input keys is too large.',
                );
            $cleaned = $this->cleanValue($keyPrefix.(string)$key, $value);
            // Avoid copying arrays when none of their values have changed.
            if ($cleaned !== $value) $data[$key] = $cleaned;
        }
        return $data;
    }

    protected function cleanValue(string $key, mixed $value): mixed {
        if ($value is vec<_>) {
            $cleaned = vec($this->cleanArray(dict($value), $key.'.'));
            return $cleaned === $value ? $value : $cleaned;
        }
        if ($value is dict<_, _>)
            return $this->cleanArray(dict<arraykey, mixed>($value), $key.'.');
        return $this->transform($key, $value);
    }

    protected function transform(string $key, mixed $value): mixed {
        return $value;
    }
}
