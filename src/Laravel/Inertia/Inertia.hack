namespace Laravel\Inertia;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\Core\frag;
use type Facebook\XHP\HTML\{body, div, head, html, meta, script};
use namespace HH\Lib\{C, Str};
type InertiaRoot = shape(
    'head' => ?\Laravel\Inertia\InertiaSsrMarkup,
    'assets' => vec<Core\node>,
    'body' => \XHPChild,
);
type InertiaOptions = shape(
    ?'share' => (function(
        \Illuminate\Http\Request,
    ): Awaitable<dict<string, mixed>>),
    ?'version' => (function(\Illuminate\Http\Request): string),
    ?'root' => (function(\Laravel\Inertia\InertiaRoot): html),
    ?'asset_entries' => vec<string>,
    ?'asset_origin' => string,
    ?'asset_nonce' => (function(\Illuminate\Http\Request): ?string),
    ?'encrypt_history' => bool,
    ?'preserve_big_integers' => bool,
);
type InertiaPageOptions = shape(
    ?'encrypt_history' => bool,
    ?'preserve_big_integers' => bool,
    ?'ssr' => bool,
);

final class Inertia {
    const string FLASH = 'inertia.flash';
    const string CLEAR_HISTORY = 'inertia.clear_history';
    const string FRAGMENT = 'inertia.preserve_fragment';

    private \Illuminate\Foundation\Vite $vite;

    public function __construct(
        string $assetRoot,
        bool $development,
        private ?\Hacklar\HttpClient $renderer,
        private string $renderUrl,
        private dict<string, mixed> $shared,
        private \Laravel\Inertia\InertiaOptions $options = shape(),
    ) {
        $this->vite = new \Illuminate\Foundation\Vite(
            $assetRoot,
            $development,
            $options['asset_origin'] ?? '',
        );
    }

    private static function object(string $json): dict<arraykey, mixed> {
        $data = \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
        invariant($data is dict<_, _>, 'Expected a JSON object');
        return $data;
    }

    private static function preserveBigIntegers(mixed $value): mixed {
        if (
            $value is int &&
            ($value > 9007199254740991 || $value < -9007199254740991)
        )
            return dict['$bigint' => (string)$value];
        if ($value is dict<_, _>)
            return \HH\Lib\Dict\map($value, self::preserveBigIntegers<>);
        if ($value is vec<_>)
            return \HH\Lib\Vec\map($value, self::preserveBigIntegers<>);
        return $value;
    }

    public function asset(string $name): \Illuminate\Http\Response {
        return $this->vite->serve($name);
    }

    public static function location(
        \Illuminate\Http\Request $request,
        string $url,
    ): \Illuminate\Http\Response {
        if (self::visit($request))
            return new \Illuminate\Http\Response(409, '', dict[
                'X-Inertia-Location' => $url,
                'Vary' => 'X-Inertia',
                'Cache-Control' => 'private, no-store',
            ]);
        return new \Illuminate\Http\Response(302, '', dict[
            'Location' => $url,
            'Vary' => 'X-Inertia',
            'Cache-Control' => 'private, no-store',
        ]);
    }

    public static async function redirects(
        \Illuminate\Http\Request $request,
        \Hacklar\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $response = await $next($request);
        if (!self::visit($request)) return $response;
        if (
            $response->status === 302 &&
            C\contains(
                keyset['PUT', 'PATCH', 'DELETE', 'QUERY'],
                $request->method,
            )
        )
            $response->status = 303;
        $url = $response->headers['Location'] ?? null;
        if (
            $url is nonnull &&
            Str\contains($url, '#') &&
            C\contains(keyset[301, 302, 303, 307, 308], $response->status) &&
            !Str\contains($request->headers['purpose'] ?? '', 'prefetch')
        ) {
            $response->status = 409;
            $response->withoutBody();
            unset($response->headers['Location']);
            $response->headers['X-Inertia-Redirect'] = $url;
            $response->headers['Cache-Control'] = 'private, no-store';
        }
        return $response;
    }

    public static function flash(
        \Illuminate\Http\Request $request,
        string $key,
        mixed $value,
    ): void {
        $session = $request->session;
        invariant($session is nonnull, 'Flashing data requires a session');
        $values = $session->get(self::FLASH) as ?dict<_, _> ?? dict[];
        $values[$key] = $value;
        // Keep the message through redirects and non-page requests.
        $session->put(self::FLASH, $values);
    }

    public static function clearHistory(
        \Illuminate\Http\Request $request,
    ): void {
        $session = $request->session;
        invariant($session is nonnull, 'Clearing history requires a session');
        $session->put(self::CLEAR_HISTORY, true);
    }

    public static function preserveFragment(
        \Illuminate\Http\Request $request,
    ): void {
        $session = $request->session;
        invariant(
            $session is nonnull,
            'Preserving the fragment requires a session',
        );
        $session->put(self::FRAGMENT, true);
    }

    private static function visit(\Illuminate\Http\Request $request): bool {
        return ($request->headers['x-inertia'] ?? '') === 'true';
    }

    public async function page(
        \Illuminate\Http\Request $request,
        string $component,
        dict<string, mixed> $props,
        int $status = 200,
        ?\Hacklar\BrowserForm $form = null,
        \Laravel\Inertia\InertiaPageOptions $options = shape(),
    ): Awaitable<\Illuminate\Http\Response> {
        $nonce = $this->options['asset_nonce'] ?? null;
        $assets = $this->vite->render(
            $this->options['asset_entries'] ?? vec['resources/js/app.tsx'],
            $nonce is null ? null : $nonce($request),
        );
        $tags = $assets['tags'];
        $version = $assets['version'];
        $override = $this->options['version'] ?? null;
        if ($override is nonnull) $version = $override($request);
        $url = $request->path;
        if ($request->rawQuery !== '')
            $url .= '?'.$request->rawQuery;
        else if (!C\is_empty($request->query))
            $url .= '?'.\http_build_query($request->query);
        $visit = self::visit($request);
        $headers =
            dict['Vary' => 'X-Inertia', 'Cache-Control' => 'private, no-store'];
        $clientVersion = $request->headers['x-inertia-version'] ?? null;
        if (
            $visit &&
            $request->method === 'GET' &&
            $clientVersion is nonnull &&
            $clientVersion !== $version
        ) {
            return self::location($request, $url);
        }
        $data = $this->shared;
        $share = $this->options['share'] ?? null;
        if ($share is nonnull)
            $data = \HH\Lib\Dict\merge($data, await $share($request));
        $shared = keyset[];
        foreach ($data as $key => $_)
            $shared[] = Str\split($key, '.', 2)[0];
        foreach ($props as $key => $value)
            $data[$key] = $value;
        list($data, $metadata) = await \Laravel\Inertia\InertiaProps::resolve(
            $request,
            $component,
            $data,
        );
        if ($form is nonnull) {
            $feedback = await $form->pull($request);
            if ($feedback is nonnull) {
                $bag = $request->headers['x-inertia-error-bag'] ?? '';
                $data['errors'] = $bag === ''
                    ? $feedback['errors']
                    : dict[$bag => $feedback['errors']];
                $data['old'] = $feedback['old'];
            }
        }
        $data['errors'] ??= dict[];
        $session = $request->session;
        $flash = $session?->get(self::FLASH) ?? dict[];
        $clear = $session?->get(self::CLEAR_HISTORY) === true;
        $fragment = $session?->get(self::FRAGMENT) === true;
        if (
            $request->method !== 'HEAD' &&
            ($request->headers['purpose'] ?? '') !== 'prefetch'
        ) {
            if ($flash !== dict[]) $session?->forget(self::FLASH);
            if ($clear) $session?->forget(self::CLEAR_HISTORY);
            if ($fragment) $session?->forget(self::FRAGMENT);
        } else {
            $flash = dict[];
            $clear = false;
            $fragment = false;
        }
        $page = dict[
            'component' => $component,
            'props' => $data,
            'url' => $url,
            'version' => $version,
            'flash' => $flash,
            'sharedProps' => vec($shared),
            'clearHistory' => $clear,
            'preserveFragment' => $fragment,
            'encryptHistory' => $options['encrypt_history'] ??
                $this->options['encrypt_history'] ??
                false,
        ];
        foreach ($metadata as $key => $value)
            $page[$key] = $value;
        $preserve = $options['preserve_big_integers'] ??
            $this->options['preserve_big_integers'] ??
            false;
        if ($preserve) $page['preserveBigIntegers'] = true;
        $flags = \JSON_HEX_TAG | \JSON_HEX_AMP;
        $json = \json_encode($page, $flags) as string;
        if ($preserve)
            $json = \json_encode(
                self::preserveBigIntegers(self::object($json)),
                $flags,
            ) as string;
        if ($visit) {
            $headers['X-Inertia'] = 'true';
            $headers['Content-Type'] = 'application/json';
            return new \Illuminate\Http\Response($status, $json, $headers);
        }
        $body =
            <frag>
                <script data-page="app" type="application/json">{$json}</script>
                <div id="app" />
            </frag>;
        $head = null;
        $renderer = $this->renderer;
        if ($renderer is nonnull && ($options['ssr'] ?? true)) {
            try {
                $span = $request->span;
                if ($span is nonnull)
                    $renderer =
                        new \Laravel\Tracing\TracedHttpClient($renderer, $span);
                $render = await $renderer->request(
                    'POST',
                    $this->renderUrl,
                    dict['Content-Type' => 'application/json'],
                    $json,
                );
                list($head, $body) =
                    \Laravel\Inertia\InertiaSsrMarkup::fromResponse($render);
            } catch (\Exception $failure) {
                $request->logger?->log(
                    \Hacklar\LogLevel::WARNING,
                    'Inertia rendering failed',
                    dict['exception' => \get_class($failure)],
                );
            }
        }
        $root = $this->options['root'] ?? null;
        $node = $root is nonnull
            ? $root(shape('head' => $head, 'assets' => $tags, 'body' => $body))
            : <html lang="en">
                <head>
                    <meta charset="utf-8" />
                    <meta
                        name="viewport"
                        content="width=device-width, initial-scale=1"
                    />
                    {$head}
                    {$tags}
                </head>
                <body>{$body}</body>
            </html>;
        $headers['Content-Type'] = 'text/html; charset=utf-8';
        return new \Illuminate\Http\Response(
            $status,
            await \Hacklar\View::document($node),
            $headers,
        );
    }
}

// Only the configured SSR service produces these trusted HTML fragments.
// Client page data takes the JSON-encoded script path instead.
final class InertiaSsrMarkup
    implements \Facebook\XHP\AlwaysValidChild, \Facebook\XHP\UnsafeRenderable {
    private function __construct(private string $markup) {}

    public static function fromResponse(
        \Hacklar\ClientResponse $reply,
    ): (\Laravel\Inertia\InertiaSsrMarkup, \Laravel\Inertia\InertiaSsrMarkup) {
        invariant($reply['status'] === 200, 'Inertia rendering failed');
        $result = self::decode($reply['body']);
        $body = ($result['body'] ?? null) as string;
        $parts = ($result['head'] ?? null) as vec<_>;
        $head = '';
        foreach ($parts as $part)
            $head .= $part as string;
        return tuple(new self($head), new self($body));
    }

    private static function decode(string $body): dict<arraykey, mixed> {
        return \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }

    public async function toHTMLStringAsync(): Awaitable<string> {
        return $this->markup;
    }
}
