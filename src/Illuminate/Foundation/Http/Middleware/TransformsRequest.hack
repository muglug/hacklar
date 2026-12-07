namespace Illuminate\Foundation\Http\Middleware;

use namespace HH\Lib\Str;
use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

type RequestSkipCallback = (function(Request): bool);

// Rewrites every query and body input value through transform(), keyed by
// its dotted path.
abstract class TransformsRequest {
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

    protected function clean(Request $request): void {
        $request->query = $this->cleanParameterBag($request->query);
        if ($request->isJson()) {
            $request->replace($this->cleanParameterBag($request->json()));
        } else {
            $request->form = $this->cleanParameterBag($request->form);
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
                throw new \Hacklar\HttpError(
                    413,
                    'The cumulative size of the input keys is too large.',
                );
            $data[$key] = $this->cleanValue($keyPrefix.(string)$key, $value);
        }
        return $data;
    }

    protected function cleanValue(string $key, mixed $value): mixed {
        if ($value is vec<_>)
            return vec($this->cleanArray(dict($value), $key.'.'));
        if ($value is dict<_, _>)
            return $this->cleanArray(dict<arraykey, mixed>($value), $key.'.');
        return $this->transform($key, $value);
    }

    protected function transform(string $key, mixed $value): mixed {
        return $value;
    }
}
