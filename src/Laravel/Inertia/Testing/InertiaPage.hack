namespace Laravel\Inertia\Testing;

use namespace HH\Lib\{C, Str, Vec};
use namespace Hacklar;
/**
 * An Inertia page from a test response. Reloads and deferred loads are
 * sent through the test case that sent the first request, with the same
 * headers.
 */
final class InertiaPage {
    private int $status;
    private string $component;
    private string $url;
    private string $version;
    private dict<arraykey, mixed> $props;
    private dict<arraykey, mixed> $flash;
    private dict<string, vec<string>> $deferred = dict[];
    private dict<string, string> $headers = dict[];

    public function __construct(
        private \Illuminate\Foundation\Testing\TestCase $test,
        private string $path,
        \Illuminate\Testing\TestResponse $testResponse,
        dict<string, string> $headers,
    ) {
        $response = $testResponse->baseResponse;
        foreach ($headers as $name => $value)
            $this->headers[Str\lowercase($name)] = $value;
        $this->status = $response->status;
        $data = self::pageData($response);
        $this->component = ($data['component'] ?? null) as string;
        $this->url = ($data['url'] ?? null) as string;
        $this->version = ($data['version'] ?? null) as string;
        $this->props = ($data['props'] ?? null) as dict<_, _>;
        $this->flash = ($data['flash'] ?? dict[]) as dict<_, _>;
        $deferred = ($data['deferredProps'] ?? dict[]) as dict<_, _>;
        foreach ($deferred as $group => $values) {
            invariant(
                $group is string && $values is vec<_>,
                'Invalid Inertia deferred group',
            );
            $names = vec[];
            foreach ($values as $name)
                $names[] = $name as string;
            $this->deferred[$group] = $names;
        }
    }

    private static function pageData(
        \Illuminate\Http\Response $response,
    ): dict<arraykey, mixed> {
        $json = null;
        foreach ($response->headers as $name => $value) {
            if (Str\lowercase($name) === 'x-inertia' && $value === 'true') {
                $json = $response->body;
                break;
            }
        }
        if ($json is null) {
            // The native XHP shell and Inertia's SSR renderer use the same data script.
            $parts = Str\split(
                $response->body,
                '<script data-page="app" type="application/json">',
                2,
            );
            $script = $parts[1] ?? '';
            $end = Str\search($script, '</script>');
            invariant(
                $end is nonnull,
                'Expected an Inertia page, got HTTP %d',
                $response->status,
            );
            $json = Str\slice($script, 0, $end);
        }
        $data = \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
        invariant($data is dict<_, _>, 'Invalid Inertia page data');
        return $data;
    }

    public function assertStatus(int $status): this {
        invariant(
            $this->status === $status,
            'Expected HTTP %d, got %d',
            $status,
            $this->status,
        );
        return $this;
    }

    public function assertComponent(string $component): this {
        invariant(
            $this->component === $component,
            'Expected Inertia component %s, got %s',
            $component,
            $this->component,
        );
        return $this;
    }

    public function assertUrl(string $url): this {
        invariant(
            $this->url === $url,
            'Expected Inertia URL %s, got %s',
            $url,
            $this->url,
        );
        return $this;
    }

    public function prop<<<__Enforceable>> reify T>(string $path): T {
        list($found, $value) = self::lookup($this->props, $path);
        invariant($found, 'Missing Inertia prop %s', $path);
        invariant($value is T, 'Unexpected type for Inertia prop %s', $path);
        return $value;
    }

    public function assertProp(string $path, mixed $expected): this {
        list($found, $value) = self::lookup($this->props, $path);
        invariant(
            $found && self::equal($value, $expected),
            'Unexpected Inertia prop %s',
            $path,
        );
        return $this;
    }

    public function assertPropMissing(string $path): this {
        list($found, $_) = self::lookup($this->props, $path);
        invariant(!$found, 'Unexpected Inertia prop %s', $path);
        return $this;
    }

    public function assertFlash(string $path, mixed $expected): this {
        list($found, $value) = self::lookup($this->flash, $path);
        invariant(
            $found && self::equal($value, $expected),
            'Unexpected Inertia flash value %s',
            $path,
        );
        return $this;
    }

    public function assertDeferred(string $group, vec<string> $expected): this {
        $values = $this->deferred[$group] ?? null;
        invariant(
            $values is nonnull && Vec\sort($values) === Vec\sort($expected),
            'Unexpected Inertia deferred group %s',
            $group,
        );
        return $this;
    }

    public function reload(): Awaitable<\Laravel\Inertia\Testing\InertiaPage> {
        return $this->visit(dict[]);
    }

    public function reloadOnly(
        string ...$props
    ): Awaitable<\Laravel\Inertia\Testing\InertiaPage> {
        return $this->visit(
            dict['x-inertia-partial-data' => Str\join($props, ',')],
        );
    }

    public function reloadExcept(
        string ...$props
    ): Awaitable<\Laravel\Inertia\Testing\InertiaPage> {
        return $this->visit(
            dict['x-inertia-partial-except' => Str\join($props, ',')],
        );
    }

    public function loadDeferred(
        string ...$groups
    ): Awaitable<\Laravel\Inertia\Testing\InertiaPage> {
        $props = vec[];
        foreach (
            $groups === vec[] ? Vec\keys($this->deferred) : $groups as $group
        ) {
            $values = $this->deferred[$group] ?? null;
            invariant(
                $values is nonnull,
                'Unknown Inertia deferred group %s',
                $group,
            );
            foreach ($values as $prop)
                $props[] = $prop;
        }
        return $this->reloadOnly(...$props);
    }

    private async function visit(
        dict<string, string> $partial,
    ): Awaitable<\Laravel\Inertia\Testing\InertiaPage> {
        $headers = $this->headers;
        unset($headers['x-inertia-partial-component']);
        unset($headers['x-inertia-partial-data']);
        unset($headers['x-inertia-partial-except']);
        $headers['x-inertia'] = 'true';
        $headers['x-inertia-version'] = $this->version;
        foreach ($partial as $key => $value) {
            if ($value === '') continue;
            $headers['x-inertia-partial-component'] = $this->component;
            $headers[$key] = $value;
        }
        $response = await $this->test
            ->json('GET', $this->path, dict[], $headers);
        return new self($this->test, $this->path, $response, $this->headers);
    }

    private static function lookup(mixed $value, string $path): (bool, mixed) {
        foreach (Str\split($path, '.') as $segment) {
            if ($value is dict<_, _> && C\contains_key($value, $segment)) {
                $value = $value[$segment] ?? null;
                continue;
            }
            if ($value is vec<_>) {
                $index = (int)$segment;
                if (
                    $index >= 0 &&
                    $segment === (string)$index &&
                    $index < C\count($value)
                ) {
                    $value = $value[$index] ?? null;
                    continue;
                }
            }
            return tuple(false, null);
        }
        return tuple(true, $value);
    }

    private static function equal(mixed $actual, mixed $expected): bool {
        if ($actual is dict<_, _> && $expected is dict<_, _>) {
            if (C\count($actual) !== C\count($expected)) return false;
            foreach ($expected as $key => $value) {
                if (
                    !C\contains_key($actual, $key) ||
                    !self::equal($actual[$key] ?? null, $value)
                ) return false;
            }
            return true;
        }
        if ($actual is vec<_> && $expected is vec<_>) {
            if (C\count($actual) !== C\count($expected)) return false;
            foreach ($expected as $index => $value) {
                if (!self::equal($actual[$index] ?? null, $value)) return false;
            }
            return true;
        }
        return $actual === $expected;
    }
}
