namespace Illuminate\Foundation;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{link, script};
use namespace HH\Lib\{C, Dict, Regex, Str, Vec};

// Laravel's tag attribute resolvers: given the chunk's source, its URL,
// the chunk and the manifest, the attributes to add. A false or null
// value drops the attribute and true writes it bare.
type ViteTagAttributesResolver = (function(
    ?string,
    string,
    ?\Hacklar\ViteChunk,
    ?\Hacklar\ViteBuild,
): dict<string, mixed>);
// A preload resolver returns null to skip the preload tag, as Laravel's
// false does.
type VitePreloadAttributesResolver = (function(
    ?string,
    string,
    ?\Hacklar\ViteChunk,
    ?\Hacklar\ViteBuild,
): ?dict<string, mixed>);
type ViteAssetPathResolver = (function(string, ?bool): string);

/**
 * Laravel's Illuminate\Foundation\Vite. render() returns XHP tags for the
 * typed head; invoke() (Laravel's __invoke, which Hack cannot call through
 * the object) returns Laravel's HTML string, built from string
 * tags whose attributes come from the tag attribute resolvers. The
 * resolvers are closures (Laravel also takes an attribute array). The
 * development server is the configured origin, read when no hot file holds
 * one. Built assets are root-relative URLs unless createAssetPathsUsing()
 * names a resolver. The class and its preloaded assets are open to
 * subclasses, as in Laravel.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's Vite is open to subclasses. */
class Vite {
    const dict<string, string> CONTENT_TYPES = dict[
        'avif' => 'image/avif',
        'css' => 'text/css',
        'gif' => 'image/gif',
        'ico' => 'image/x-icon',
        'jpeg' => 'image/jpeg',
        'jpg' => 'image/jpeg',
        'js' => 'text/javascript',
        'json' => 'application/json',
        'mjs' => 'text/javascript',
        'mp3' => 'audio/mpeg',
        'mp4' => 'video/mp4',
        'ogg' => 'audio/ogg',
        'otf' => 'font/otf',
        'png' => 'image/png',
        'svg' => 'image/svg+xml',
        'ttf' => 'font/ttf',
        'wasm' => 'application/wasm',
        'webm' => 'video/webm',
        'webp' => 'image/webp',
        'woff' => 'font/woff',
        'woff2' => 'font/woff2',
    ];

    private string $developmentOrigin;
    private string $buildDirectory = 'build';
    private ?string $manifestFilename = null;
    private ?string $hotFile = null;
    private ?string $nonce = null;
    private ?string $integrityKey = 'integrity';
    private vec<string> $entryPoints = vec[];
    protected dict<string, dict<string, string>> $preloadedAssets = dict[];
    private ?ViteFonts $fonts = null;
    private vec<ViteTagAttributesResolver> $scriptTagAttributesResolvers =
        vec[];
    private vec<ViteTagAttributesResolver> $styleTagAttributesResolvers = vec[];
    private vec<VitePreloadAttributesResolver> $preloadTagAttributesResolvers =
        vec[];
    private ?ViteAssetPathResolver $assetPathResolver = null;
    // The prefetching strategy: null, 'waterfall' or 'aggressive'.
    private ?string $prefetchStrategy = null;
    private int $prefetchConcurrently = 3;
    private string $prefetchEvent = 'load';
    private string $fontsManifestFilename = 'fonts-manifest.json';

    public function __construct(
        private string $assetRoot,
        private bool $development = false,
        string $developmentOrigin = '',
    ) {
        $origin = Str\trim_right($developmentOrigin, '/');
        if ($developmentOrigin !== '') {
            invariant(
                Regex\matches(
                    $origin,
                    re'~^https?://(?:[A-Za-z0-9][A-Za-z0-9.-]*|\[[A-Fa-f0-9:.]+\])(?::[0-9]{1,5})?$~iD',
                ) &&
                    \parse_url($origin) !== false,
                'Expected an HTTP(S) Vite development origin',
            );
        }
        $this->developmentOrigin = $origin;
    }

    public function render(
        vec<string> $entries,
        ?string $nonce = null,
    ): \Hacklar\VitePageAssets {
        $nonce ??= $this->nonce;
        if ($this->isRunningHot())
            return shape(
                'tags' => $this->developmentTags($entries, $nonce),
                'version' => 'development',
            );
        $build = $this->manifest();
        $seen = keyset[];
        $css = keyset[];
        $modules = keyset[];
        $scripts = keyset[];
        foreach ($entries as $entry) {
            $file = self::chunk($build, $entry)['file'];
            $type = self::contentType($file);
            invariant(
                $type === 'text/javascript' || $type === 'text/css',
                'Vite entry must be a module or stylesheet',
            );
            self::collect(
                $build,
                $entry,
                inout $seen,
                inout $css,
                inout $modules,
            );
            if ($type === 'text/javascript') $scripts[] = $file;
        }
        $tags = vec[];
        foreach ($css as $file) {
            $tags[] = $this->link('stylesheet', $file, $build, $nonce);
            $this->preload('preload', $file, 'style');
        }
        foreach ($modules as $file) {
            if (!C\contains($scripts, $file)) {
                $tags[] = $this->link('modulepreload', $file, $build, $nonce);
                $this->preload('modulepreload', $file, null);
            }
        }
        foreach ($scripts as $file) {
            $integrity = $build['integrity'][$file] ?? null;
            $tags[] =
                <script
                    type="module"
                    src={$this->publicUrl($file)}
                    integrity={$integrity}
                    crossorigin={$integrity is null ? null : 'anonymous'}
                    nonce={$nonce}
                />;
        }
        return shape('tags' => $tags, 'version' => $build['version']);
    }

    // Laravel's __invoke. Hack does not type a call through an object, so
    // invoke() carries the implementation, as invokable controllers do.
    public function __invoke(
        vec<string> $entrypoints,
        ?string $buildDirectory = null,
    ): \Illuminate\Support\HtmlString {
        return $this->invoke($entrypoints, $buildDirectory);
    }

    // Generate Vite tags for an entrypoint.
    public function invoke(
        vec<string> $entrypoints,
        ?string $buildDirectory = null,
    ): \Illuminate\Support\HtmlString {
        $buildDirectory ??= $this->buildDirectory;
        if ($this->isRunningHot()) {
            return new \Illuminate\Support\HtmlString(Str\join(
                Vec\map(
                    Vec\concat(vec['@vite/client'], $entrypoints),
                    $entrypoint ==> $this->makeTagForChunk(
                        $entrypoint,
                        $this->hotAsset($entrypoint),
                        null,
                        null,
                    ),
                ),
                '',
            ));
        }

        $manifest = $this->manifest();
        $tags = vec[];
        $preloads = vec[];
        $url = (string $file) ==> $this->assetPath($buildDirectory.'/'.$file);
        $cssChunk = (string $css): (?string, ?\Hacklar\ViteChunk) ==> {
            foreach ($manifest['entries'] as $src => $chunk) {
                if ($chunk['file'] === $css) return tuple($src, $chunk);
            }
            return tuple(null, null);
        };
        foreach ($entrypoints as $entrypoint) {
            $chunk = self::chunk($manifest, $entrypoint);
            $preloads[] =
                tuple($entrypoint, $url($chunk['file']), $chunk, $manifest);
            foreach ($this->resolveImports($manifest, $chunk) as $import) {
                $imported = self::chunk($manifest, $import);
                $preloads[] = tuple(
                    $import,
                    $url($imported['file']),
                    $imported,
                    $manifest,
                );
                foreach ($imported['css'] as $css) {
                    list($src, $partial) = $cssChunk($css);
                    $preloads[] = tuple($src, $url($css), $partial, $manifest);
                    $tags[] = $this->makeTagForChunk(
                        $src,
                        $url($css),
                        $partial,
                        $manifest,
                    );
                }
            }
            $tags[] = $this->makeTagForChunk(
                $entrypoint,
                $url($chunk['file']),
                $chunk,
                $manifest,
            );
            foreach ($chunk['css'] as $css) {
                list($src, $partial) = $cssChunk($css);
                $preloads[] = tuple($src, $url($css), $partial, $manifest);
                $tags[] = $this->makeTagForChunk(
                    $src,
                    $url($css),
                    $partial,
                    $manifest,
                );
            }
        }

        $tags = vec(keyset($tags));
        $stylesheets =
            Vec\filter($tags, $tag ==> Str\starts_with($tag, '<link'));
        $scripts = Vec\filter($tags, $tag ==> !Str\starts_with($tag, '<link'));
        $uniquePreloads = vec[];
        $seen = keyset[];
        foreach ($preloads as $preload) {
            if (C\contains($seen, $preload[1])) continue;
            $seen[] = $preload[1];
            $uniquePreloads[] = $preload;
        }
        $uniquePreloads = Vec\concat(
            Vec\filter($uniquePreloads, $p ==> $this->isCssPath($p[1])),
            Vec\filter($uniquePreloads, $p ==> !$this->isCssPath($p[1])),
        );
        $base = Str\join(
            Vec\map(
                $uniquePreloads,
                $p ==>
                    $this->makePreloadTagForChunk($p[0], $p[1], $p[2], $p[3]),
            ),
            '',
        ).
            Str\join($stylesheets, '').
            Str\join($scripts, '');

        if ($this->prefetchStrategy is null)
            return new \Illuminate\Support\HtmlString($base);
        return new \Illuminate\Support\HtmlString(
            $base.
            $this->prefetchScript($entrypoints, $manifest, $buildDirectory),
        );
    }

    // The prefetch script for the entry points' dynamic imports.
    private function prefetchScript(
        vec<string> $entrypoints,
        \Hacklar\ViteBuild $manifest,
        string $buildDirectory,
    ): string {
        $discovered = keyset[];
        $chunks = vec[];
        foreach ($entrypoints as $entrypoint) {
            foreach (
                self::chunk($manifest, $entrypoint)['dynamicImports'] ??
                vec[] as $import
            ) {
                $chunk = self::chunk($manifest, $import);
                if (
                    Str\ends_with($chunk['file'], '.js') ||
                    Str\ends_with($chunk['file'], '.css')
                )
                    $chunks = Vec\concat(
                        $chunks,
                        self::prefetchChunks(
                            $manifest,
                            $chunk,
                            inout $discovered,
                        ),
                    );
            }
        }
        $assets = dict[];
        foreach ($chunks as $chunk) {
            $url = $this->assetPath($buildDirectory.'/'.$chunk['file']);
            if (
                C\contains_key($this->preloadedAssets, $url) ||
                C\contains_key($assets, $url)
            ) continue;
            $attributes = Dict\merge(
                $this->resolvePreloadTagAttributes(
                    null,
                    $url,
                    $chunk,
                    $manifest,
                ) ??
                    dict[],
                dict[
                    'rel' => 'prefetch',
                    'fetchpriority' => 'low',
                    'href' => $url,
                ],
            );
            $assets[$url] = self::attributeValues($attributes);
        }
        $json = \json_encode(vec($assets), \JSON_UNESCAPED_SLASHES);
        $makeLink = "const makeLink = (asset) => {\n".
            "    const link = document.createElement('link')\n".
            "    Object.keys(asset).forEach((attribute) => {\n".
            "        link.setAttribute(attribute, asset[attribute])\n".
            "    })\n".
            "    return link\n".
            "}\n";
        $body = $this->prefetchStrategy === 'waterfall'
            ? $makeLink.
            "const loadNext = (assets, count) => window.setTimeout(() => {\n".
            "    if (count > assets.length) {\n".
            "        count = assets.length\n".
            "        if (count === 0) {\n".
            "            return\n".
            "        }\n".
            "    }\n".
            "    const fragment = new DocumentFragment\n".
            "    while (count > 0) {\n".
            "        const link = makeLink(assets.shift())\n".
            "        fragment.append(link)\n".
            "        count--\n".
            "        if (assets.length) {\n".
            "            link.onload = () => loadNext(assets, 1)\n".
            "            link.onerror = () => loadNext(assets, 1)\n".
            "        }\n".
            "    }\n".
            "    document.head.append(fragment)\n".
            "})\n".
            'loadNext('.
            $json.
            ', '.
            (string)$this->prefetchConcurrently.
            ")\n"
            : $makeLink.
            "const fragment = new DocumentFragment;\n".
            $json.
            ".forEach((asset) => fragment.append(makeLink(asset)))\n".
            "document.head.append(fragment)\n";
        return "\n<script".
            $this->nonceAttribute()->toHtml().
            ">\nwindow.addEventListener('".
            $this->prefetchEvent.
            "', () => window.setTimeout(() => {\n".
            $body.
            "}))\n</script>";
    }

    // The chunk, its imports and dynamic imports not yet discovered, and
    // their stylesheets.
    private static function prefetchChunks(
        \Hacklar\ViteBuild $manifest,
        \Hacklar\ViteChunk $chunk,
        inout keyset<string> $discovered,
    ): vec<\Hacklar\ViteChunk> {
        $found = vec[$chunk];
        foreach (
            Vec\concat($chunk['imports'], $chunk['dynamicImports'] ?? vec[]) as
                $import
        ) {
            if (C\contains($discovered, $import)) continue;
            $discovered[] = $import;
            $found = Vec\concat(
                $found,
                self::prefetchChunks(
                    $manifest,
                    self::chunk($manifest, $import),
                    inout $discovered,
                ),
            );
        }
        foreach ($chunk['css'] as $css)
            $found[] =
                shape('file' => $css, 'css' => vec[], 'imports' => vec[]);
        return $found;
    }

    // Merge additional Vite entry points with the current set.
    public function mergeEntryPoints(vec<string> $entryPoints): this {
        return $this->withEntryPoints(
            vec(keyset(Vec\concat($this->entryPoints, $entryPoints))),
        );
    }

    // Use the given callback to resolve attributes for script tags.
    public function useScriptTagAttributes(
        ViteTagAttributesResolver $attributes,
    ): this {
        $this->scriptTagAttributesResolvers[] = $attributes;
        return $this;
    }

    // Use the given callback to resolve attributes for style tags.
    public function useStyleTagAttributes(
        ViteTagAttributesResolver $attributes,
    ): this {
        $this->styleTagAttributesResolvers[] = $attributes;
        return $this;
    }

    // Use the given callback to resolve attributes for preload tags; a
    // resolver returning null skips the preload tags.
    public function usePreloadTagAttributes(
        VitePreloadAttributesResolver $attributes,
    ): this {
        $this->preloadTagAttributesResolvers[] = $attributes;
        return $this;
    }

    // Eagerly prefetch assets: aggressively without a concurrency, as a
    // waterfall with one.
    public function prefetch(
        ?int $concurrency = null,
        string $event = 'load',
    ): this {
        $this->prefetchEvent = $event;
        return $concurrency is null
            ? $this->usePrefetchStrategy('aggressive')
            : $this->usePrefetchStrategy(
                'waterfall',
                dict['concurrency' => $concurrency],
            );
    }

    // Use the "waterfall" prefetching strategy.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function useWaterfallPrefetching(?int $concurrency = null): this {
        return $this->usePrefetchStrategy(
            'waterfall',
            dict['concurrency' => $concurrency ?? $this->prefetchConcurrently],
        );
    }

    // Use the "aggressive" prefetching strategy.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function useAggressivePrefetching(): this {
        return $this->usePrefetchStrategy('aggressive');
    }

    // Set the prefetching strategy: null, 'waterfall' or 'aggressive'.
    public function usePrefetchStrategy(
        ?string $strategy,
        dict<string, arraykey> $config = dict[],
    ): this {
        invariant(
            $strategy is null ||
                $strategy === 'waterfall' ||
                $strategy === 'aggressive',
            'Unknown Vite prefetch strategy %s',
            (string)$strategy,
        );
        $this->prefetchStrategy = $strategy;
        if ($strategy === 'waterfall') {
            $concurrency = $config['concurrency'] ?? null;
            if ($concurrency is nonnull)
                $this->prefetchConcurrently = (int)$concurrency;
        }
        $event = $config['event'] ?? null;
        if ($event is string) $this->prefetchEvent = $event;
        return $this;
    }

    // Use the given callback to resolve asset paths.
    public function createAssetPathsUsing(
        ?ViteAssetPathResolver $resolver,
    ): this {
        $this->assetPathResolver = $resolver;
        return $this;
    }

    // Generate an asset path for the application.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    protected function assetPath(string $path, ?bool $secure = null): string {
        $resolver = $this->assetPathResolver;
        return $resolver is nonnull
            ? $resolver($path, $secure)
            : '/'.self::encodePath(Str\trim_left($path, '/'));
    }

    // Get the path to a given file in the public directory: the asset
    // root's parent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function publicPath(string $path): string {
        return \dirname($this->assetRoot).'/'.Str\trim_left($path, '/');
    }

    // Get the Vite development server URL: the hot file's contents, or
    // the configured origin.
    public function devServerUrl(): ?string {
        if (!$this->isRunningHot()) return null;
        $hot = $this->hotFile;
        if ($hot is nonnull && \is_file($hot)) {
            $contents = \file_get_contents($hot);
            if ($contents is string && Str\trim($contents) !== '')
                return Str\trim_right($contents);
        }
        return $this->developmentOrigin;
    }

    // Get the path to a given asset when running in HMR mode.
    protected function hotAsset(string $asset): string {
        return ($this->devServerUrl() ?? '').'/'.$asset;
    }

    // Generate React refresh runtime script.
    public function reactRefresh(): ?\Illuminate\Support\HtmlString {
        if (!$this->isRunningHot()) return null;
        $attributes =
            $this->parseAttributes(dict['nonce' => $this->cspNonce()]);
        return new \Illuminate\Support\HtmlString(Str\format(
            "<script type=\"module\" %s>\n".
            "    import RefreshRuntime from '%s'\n".
            "    RefreshRuntime.injectIntoGlobalHook(window)\n".
            "    window.\$RefreshReg\$ = () => {}\n".
            "    window.\$RefreshSig\$ = () => (type) => type\n".
            "    window.__vite_plugin_react_preamble_installed__ = true\n".
            "</script>",
            Str\join($attributes, ' '),
            $this->hotAsset('@react-refresh'),
        ));
    }

    // Get the imports for the given chunk.
    protected function resolveImports(
        \Hacklar\ViteBuild $manifest,
        \Hacklar\ViteChunk $chunk,
        keyset<string> $seen = keyset[],
    ): vec<string> {
        /* HAKANA_IGNORE[UnusedInoutAssignment] Laravel passes the seen set by value. */
        $imports = $this->collectImports($manifest, $chunk, inout $seen);
        return $imports;
    }

    // Collect the chunk's imports, depth first, once each.
    protected function collectImports(
        \Hacklar\ViteBuild $manifest,
        \Hacklar\ViteChunk $chunk,
        inout keyset<string> $seen,
    ): vec<string> {
        $imports = vec[];
        foreach ($chunk['imports'] as $import) {
            if (C\contains($seen, $import)) continue;
            $seen[] = $import;
            $imports[] = $import;
            $imported = $manifest['entries'][$import] ?? null;
            if ($imported is nonnull)
                $imports = Vec\concat(
                    $imports,
                    $this->collectImports($manifest, $imported, inout $seen),
                );
        }
        return $imports;
    }

    // Make tag for the given chunk.
    protected function makeTagForChunk(
        ?string $src,
        string $url,
        ?\Hacklar\ViteChunk $chunk,
        ?\Hacklar\ViteBuild $manifest,
    ): string {
        if (
            $this->nonce is null &&
            (
                $this->integrityKey is null ||
                self::integrityFor($chunk, $manifest) is null
            ) &&
            C\is_empty($this->scriptTagAttributesResolvers) &&
            C\is_empty($this->styleTagAttributesResolvers)
        ) return $this->makeTag($url);
        if ($this->isCssPath($url))
            return $this->makeStylesheetTagWithAttributes(
                $url,
                $this->resolveStylesheetTagAttributes(
                    $src,
                    $url,
                    $chunk,
                    $manifest,
                ),
            );
        return $this->makeScriptTagWithAttributes(
            $url,
            $this->resolveScriptTagAttributes($src, $url, $chunk, $manifest),
        );
    }

    // Make a preload tag for the given chunk.
    protected function makePreloadTagForChunk(
        ?string $src,
        string $url,
        ?\Hacklar\ViteChunk $chunk,
        ?\Hacklar\ViteBuild $manifest,
    ): string {
        $attributes =
            $this->resolvePreloadTagAttributes($src, $url, $chunk, $manifest);
        if ($attributes is null) return '';
        $this->preloadedAssets[$url] = self::attributeValues(
            Dict\filter_keys($attributes, $key ==> $key !== 'href'),
        );
        return
            '<link '.Str\join($this->parseAttributes($attributes), ' ').' />';
    }

    // The integrity hash of a chunk's file.
    private static function integrityFor(
        ?\Hacklar\ViteChunk $chunk,
        ?\Hacklar\ViteBuild $manifest,
    ): ?string {
        if ($chunk is null || $manifest is null) return null;
        return $manifest['integrity'][$chunk['file']] ?? null;
    }

    // Resolve the attributes for the chunks generated script tag.
    protected function resolveScriptTagAttributes(
        ?string $src,
        string $url,
        ?\Hacklar\ViteChunk $chunk,
        ?\Hacklar\ViteBuild $manifest,
    ): dict<string, mixed> {
        $attributes = $this->integrityKey is null
            ? dict[]
            : dict[
                'integrity' => self::integrityFor($chunk, $manifest) ?? false,
            ];
        foreach ($this->scriptTagAttributesResolvers as $resolver)
            $attributes = Dict\merge(
                $attributes,
                $resolver($src, $url, $chunk, $manifest),
            );
        return $attributes;
    }

    // Resolve the attributes for the chunks generated stylesheet tag.
    protected function resolveStylesheetTagAttributes(
        ?string $src,
        string $url,
        ?\Hacklar\ViteChunk $chunk,
        ?\Hacklar\ViteBuild $manifest,
    ): dict<string, mixed> {
        $attributes = $this->integrityKey is null
            ? dict[]
            : dict[
                'integrity' => self::integrityFor($chunk, $manifest) ?? false,
            ];
        foreach ($this->styleTagAttributesResolvers as $resolver)
            $attributes = Dict\merge(
                $attributes,
                $resolver($src, $url, $chunk, $manifest),
            );
        return $attributes;
    }

    // Resolve the attributes for the chunks generated preload tag; null
    // skips it.
    protected function resolvePreloadTagAttributes(
        ?string $src,
        string $url,
        ?\Hacklar\ViteChunk $chunk,
        ?\Hacklar\ViteBuild $manifest,
    ): ?dict<string, mixed> {
        $integrity = self::integrityFor($chunk, $manifest);
        $attributes = $this->isCssPath($url)
            ? dict[
                'rel' => 'preload',
                'as' => 'style',
                'href' => $url,
                'nonce' => $this->nonce ?? false,
                'crossorigin' => $this->resolveStylesheetTagAttributes(
                    $src,
                    $url,
                    $chunk,
                    $manifest,
                )['crossorigin'] ??
                    false,
            ]
            : dict[
                'rel' => 'modulepreload',
                'as' => 'script',
                'href' => $url,
                'nonce' => $this->nonce ?? false,
                'crossorigin' => $this->resolveScriptTagAttributes(
                    $src,
                    $url,
                    $chunk,
                    $manifest,
                )['crossorigin'] ??
                    false,
            ];
        if ($this->integrityKey is nonnull)
            $attributes['integrity'] = $integrity ?? false;
        foreach ($this->preloadTagAttributesResolvers as $resolver) {
            $resolved = $resolver($src, $url, $chunk, $manifest);
            if ($resolved is null) return null;
            $attributes = Dict\merge($attributes, $resolved);
        }
        return $attributes;
    }

    // Generate an appropriate tag for the given URL in HMR mode.
    protected function makeTag(string $url): string {
        return $this->isCssPath($url)
            ? $this->makeStylesheetTag($url)
            : $this->makeScriptTag($url);
    }

    // Generate a script tag for the given URL.
    protected function makeScriptTag(string $url): string {
        return $this->makeScriptTagWithAttributes($url, dict[]);
    }

    // Generate a stylesheet tag for the given URL in HMR mode.
    protected function makeStylesheetTag(string $url): string {
        return $this->makeStylesheetTagWithAttributes($url, dict[]);
    }

    // Generate a script tag with attributes for the given URL.
    protected function makeScriptTagWithAttributes(
        string $url,
        dict<string, mixed> $attributes,
    ): string {
        return '<script '.
            Str\join(
                $this->parseAttributes(Dict\merge(
                    dict[
                        'type' => 'module',
                        'src' => $url,
                        'nonce' => $this->nonce ?? false,
                    ],
                    $attributes,
                )),
                ' ',
            ).
            '></script>';
    }

    // Generate a link tag with attributes for the given URL.
    protected function makeStylesheetTagWithAttributes(
        string $url,
        dict<string, mixed> $attributes,
    ): string {
        return '<link '.
            Str\join(
                $this->parseAttributes(Dict\merge(
                    dict[
                        'rel' => 'stylesheet',
                        'href' => $url,
                        'nonce' => $this->nonce ?? false,
                    ],
                    $attributes,
                )),
                ' ',
            ).
            ' />';
    }

    // Get the nonce attribute for the prefetch script tags.
    protected function nonceAttribute(): \Illuminate\Support\HtmlString {
        $nonce = $this->cspNonce();
        return new \Illuminate\Support\HtmlString(
            $nonce is null
                ? ''
                : ' nonce="'.\htmlspecialchars($nonce, \ENT_QUOTES).'"',
        );
    }

    // Parse the attributes into key="value" strings: false and null are
    // dropped, true is written bare. Values are HTML-escaped.
    protected function parseAttributes(
        dict<string, mixed> $attributes,
    ): vec<string> {
        $parsed = vec[];
        foreach ($attributes as $key => $value) {
            if ($value is null || $value === false) continue;
            $parsed[] = $value === true
                ? $key
                : $key.'="'.\htmlspecialchars((string)$value, \ENT_QUOTES).'"';
        }
        return $parsed;
    }

    // The attributes as strings, as preloadedAssets() keeps them.
    private static function attributeValues(
        dict<string, mixed> $attributes,
    ): dict<string, string> {
        $values = dict[];
        foreach ($attributes as $key => $value) {
            if ($value is null || $value === false) continue;
            $values[$key] = $value === true ? $key : (string)$value;
        }
        return $values;
    }

    public function url(string $source): string {
        invariant(self::relativePath($source), 'Invalid Vite source path');
        if ($this->isRunningHot())
            return $this->developmentOrigin.'/'.self::encodePath($source);
        return
            $this->publicUrl(self::chunk($this->manifest(), $source)['file']);
    }

    public function serve(string $path): \Illuminate\Http\Response {
        if (!self::isAssetPath($path))
            throw new \Hacklar\HttpError(404, 'Asset not found');
        try {
            $build = $this->manifest();
        } catch (\Hacklar\HttpError $error) {
            if ($error->status !== 503) throw $error;
            throw new \Hacklar\HttpError(404, 'Asset not found');
        }
        if (!C\contains($build['files'], $path))
            throw new \Hacklar\HttpError(404, 'Asset not found');
        $file = $this->insideRoot($path, true);
        if ($file is null) throw new \Hacklar\HttpError(404, 'Asset not found');
        $response = \Illuminate\Http\Response::file(
            $file,
            self::contentType($path) ?? 'application/octet-stream',
        );
        $response->headers['Cache-Control'] =
            'public, max-age=31536000, immutable';
        $response->headers['X-Content-Type-Options'] = 'nosniff';
        return $response;
    }

    private function developmentTags(
        vec<string> $entries,
        ?string $nonce,
    ): vec<Core\node> {
        $tags = vec[
            <script
                type="module"
                src={$this->developmentOrigin.'/@vite/client'}
                nonce={$nonce}
            />,
        ];
        foreach (keyset($entries) as $entry) {
            $url = $this->url($entry);
            $tags[] = $this->isCssPath($entry)
                ? <link rel="stylesheet" href={$url} nonce={$nonce} />
                : <script type="module" src={$url} nonce={$nonce} />;
        }
        return $tags;
    }

    private static function collect(
        \Hacklar\ViteBuild $build,
        string $key,
        inout keyset<string> $seen,
        inout keyset<string> $css,
        inout keyset<string> $modules,
    ): void {
        if (C\contains($seen, $key)) return;
        $seen[] = $key;
        $entry = self::chunk($build, $key);
        foreach ($entry['imports'] as $dependency)
            self::collect(
                $build,
                $dependency,
                inout $seen,
                inout $css,
                inout $modules,
            );
        foreach ($entry['css'] as $file)
            $css[] = $file;
        $file = $entry['file'];
        $type = self::contentType($file);
        if ($type === 'text/css') $css[] = $file;
        if ($type === 'text/javascript') $modules[] = $file;
    }

    private function link(
        string $rel,
        string $file,
        \Hacklar\ViteBuild $build,
        ?string $nonce,
    ): link {
        $integrity = $build['integrity'][$file] ?? null;
        return
            <link
                rel={$rel}
                href={$this->publicUrl($file)}
                integrity={$integrity}
                crossorigin={$integrity is null ? null : 'anonymous'}
                nonce={$nonce}
            />;
    }

    private function publicUrl(string $file): string {
        return '/'.$this->buildDirectory.'/'.self::encodePath($file);
    }

    private function preload(string $rel, string $file, ?string $as): void {
        $attributes = dict['rel' => $rel];
        if ($as is nonnull) $attributes['as'] = $as;
        $this->preloadedAssets[$this->publicUrl($file)] = $attributes;
    }

    // The URL prefix of built assets, 'build' by default.
    public function useBuildDirectory(string $path): this {
        $this->buildDirectory = Str\trim($path, '/');
        return $this;
    }

    // Looks for this manifest file name in the asset root first.
    public function useManifestFilename(string $filename): this {
        $this->manifestFilename = $filename;
        return $this;
    }

    // A file whose presence switches to the development server. Unlike
    // Laravel there is no default, as the asset root's parent is not always
    // the public directory.
    public function useHotFile(string $path): this {
        $this->hotFile = $path;
        return $this;
    }

    public function hotFile(): ?string {
        return $this->hotFile;
    }

    public function isRunningHot(): bool {
        $hot = $this->hotFile;
        return $this->development || ($hot is nonnull && \is_file($hot));
    }

    // Sets the nonce added to every tag, generating one when none is given.
    public function useCspNonce(?string $nonce = null): string {
        $nonce ??= \Illuminate\Support\Str::random(40);
        $this->nonce = $nonce;
        return $nonce;
    }

    public function cspNonce(): ?string {
        return $this->nonce;
    }

    // The manifest key holding subresource integrity hashes; null ignores
    // them.
    public function useIntegrityKey(?string $key): this {
        $this->integrityKey = $key;
        return $this;
    }

    public function withEntryPoints(vec<string> $entryPoints): this {
        $this->entryPoints = $entryPoints;
        return $this;
    }

    // Get the Vite tag content as a string of HTML.
    public function toHtml(): string {
        return $this->invoke($this->entryPoints)->toHtml();
    }

    // The preload hints of the rendered tags, keyed by URL.
    public function preloadedAssets(): dict<string, dict<string, string>> {
        return $this->preloadedAssets;
    }

    public function flush(): void {
        $this->preloadedAssets = dict[];
        $this->fonts?->flush();
        $this->fonts = null;
    }

    /**
     * Laravel's fonts(): the preload links and inline style of the Vite
     * fonts plugin's manifest, as HTML. Hack differences: the aliases are a
     * vec (Laravel also takes one alias as a string); the public path the
     * manifests and the CSS file are read from is the asset root's parent,
     * under the build directory, and preload URLs are the root-relative
     * public URLs the other tags use (Laravel prefixes the asset URL); the
     * hot manifest sits beside the hot file, or in that public path when no
     * hot file is set. Laravel's preload tag attribute resolvers are not
     * ported, so the attributes are the manifest's and the nonce. Attribute
     * values are HTML-escaped.
     */
    public function fonts(
        ?vec<string> $aliases = null,
    ): \Illuminate\Support\HtmlString {
        $isHot = $this->isRunningHot();

        $fonts = $this->viteFonts();

        $manifest = $fonts->manifest(
            $isHot,
            $this->buildDirectory,
            $this->fontsManifestFilename,
            $this->hotFile ?? \dirname($this->assetRoot).'/hot',
        );

        if ($manifest is null) return new \Illuminate\Support\HtmlString('');

        $fonts->ensureValidManifest($manifest);

        $preloads = dict[];
        $entries = $manifest['preloads'] ?? vec[];
        if ($entries is KeyedContainer<_, _>) {
            $index = 0;
            foreach ($entries as $entry) {
                $preload = dict[];
                if ($entry is KeyedContainer<_, _>)
                    foreach ($entry as $key => $value)
                        $preload[(string)$key] = $value;
                $preloads[$index] = $preload;
                $index++;
            }
        }

        if ($aliases is nonnull) {
            $fonts->ensureValidFamilies($aliases, $manifest);

            $preloads = Dict\filter(
                $preloads,
                $preload ==> {
                    $alias = $preload['alias'] ?? null;
                    return $alias is string && C\contains($aliases, $alias);
                },
            );
        }

        $fonts->ensureValidPreloads($preloads, $isHot);

        $preloadsHtml = $this->renderFontPreloads($preloads);
        $styleHtml = $this->renderFontStyle($manifest, $aliases);

        return new \Illuminate\Support\HtmlString(
            $preloadsHtml !== '' && $styleHtml !== ''
                ? $preloadsHtml."\n".$styleHtml
                : $preloadsHtml.$styleHtml,
        );
    }

    // Render preload link tags for font entries.
    protected function renderFontPreloads(
        dict<int, dict<string, mixed>> $preloads,
    ): string {
        $tags = vec[];

        foreach ($preloads as $preload) {
            $url = $preload['url'] ?? null;
            $url = $url is string
                ? $url
                : $this->publicUrl((string)($preload['file'] ?? ''));

            if (C\contains_key($this->preloadedAssets, $url)) continue;

            $attributes = $this->resolveFontPreloadAttributes($url, $preload);

            $this->preloadedAssets[$url] =
                Dict\filter_keys($attributes, $key ==> $key !== 'href');

            $tags[] = '<link '.self::attributeString($attributes).' />';
        }

        return Str\join($tags, "\n");
    }

    // Resolve the attributes for a font preload tag.
    protected function resolveFontPreloadAttributes(
        string $url,
        dict<string, mixed> $preload,
    ): dict<string, string> {
        $attributes = dict[
            'rel' => 'preload',
            'as' => (string)($preload['as'] ?? 'font'),
            'href' => $url,
        ];
        $type = $preload['type'] ?? null;
        if ($type is string) $attributes['type'] = $type;
        $crossorigin = $preload['crossorigin'] ?? null;
        if ($crossorigin is string) $attributes['crossorigin'] = $crossorigin;
        $nonce = $this->nonce;
        if ($nonce is nonnull) $attributes['nonce'] = $nonce;
        return $attributes;
    }

    // Render the inline style block for the font manifest.
    protected function renderFontStyle(
        dict<string, mixed> $manifest,
        ?vec<string> $aliases,
    ): string {
        $css = $this->viteFonts()
            ->resolveStyleContent($manifest, $aliases, $this->buildDirectory);

        if ($css === '') return '';

        $nonce = $this->nonce;
        $attributes = $nonce is null
            ? ''
            : ' '.self::attributeString(dict['nonce' => $nonce]);

        return '<style'.$attributes.">\n".Str\trim($css, "\n")."\n</style>";
    }

    // Get the ViteFonts instance.
    protected function viteFonts(): ViteFonts {
        $fonts = $this->fonts;
        if ($fonts is null) {
            $fonts = new ViteFonts(\dirname($this->assetRoot));
            $this->fonts = $fonts;
        }
        return $fonts;
    }

    // Set the font manifest filename.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function useFontsManifestFilename(string $filename): this {
        $this->fontsManifestFilename = $filename;
        return $this;
    }

    private static function attributeString(
        dict<string, string> $attributes,
    ): string {
        return Str\join(
            Vec\map_with_key(
                $attributes,
                ($key, $value) ==>
                    $key.'="'.\htmlspecialchars($value, \ENT_QUOTES).'"',
            ),
            ' ',
        );
    }

    // The manifest's content hash, or null before a build.
    public function manifestHash(): ?string {
        return $this->isRunningHot() || $this->manifestPath() is null
            ? null
            : $this->manifest()['version'];
    }

    // The public URL of a built entry or asset.
    // Laravel's asset(): the dev server URL when running hot, otherwise the
    // built file through the asset path resolver.
    public function asset(string $asset): string {
        invariant(self::relativePath($asset), 'Invalid Vite source path');
        if ($this->isRunningHot())
            return $this->hotAsset(self::encodePath($asset));
        return $this->assetPath(
            $this->buildDirectory.
            '/'.
            self::chunk($this->manifest(), $asset)['file'],
        );
    }

    // The built file's contents.
    public function content(string $asset): string {
        $file = self::chunk($this->manifest(), $asset)['file'];
        $path = $this->insideRoot($file, true);
        invariant($path is nonnull, 'Unable to locate file from Vite manifest');
        $contents = \file_get_contents($path);
        invariant($contents is string, 'Cannot read %s', $file);
        return $contents;
    }

    protected function isCssPath(string $path): bool {
        return Regex\matches(
            $path,
            re'/\.(css|less|sass|scss|styl|stylus|pcss|postcss|sss)$/iD',
        );
    }

    protected function manifestPath(): ?string {
        $named = $this->manifestFilename;
        return ($named is null ? null : $this->insideRoot($named)) ??
            $this->insideRoot('manifest.json') ??
            $this->insideRoot('.vite/manifest.json');
    }

    private static function encodePath(string $path): string {
        return Str\join(Vec\map(Str\split($path, '/'), \rawurlencode<>), '/');
    }

    private static function relativePath(string $path): bool {
        return !Regex\matches($path, re'/[\x00-\x1f\x7f\\\\]/') &&
            C\every(
                Str\split($path, '/'),
                $segment ==> !C\contains(keyset['', '.', '..'], $segment),
            );
    }

    private static function isAssetPath(string $path): bool {
        return self::relativePath($path) &&
            C\every(
                Str\split($path, '/'),
                $segment ==> !Str\starts_with($segment, '.'),
            ) &&
            Str\lowercase(\basename($path)) !== 'manifest.json';
    }

    private static function contentType(string $file): ?string {
        $parts = Str\split($file, '.');
        if (C\count($parts) < 2) return null;
        $extension = Str\lowercase(C\lastx($parts));
        return self::CONTENT_TYPES[$extension] ?? null;
    }

    private function insideRoot(
        string $path,
        bool $publicAsset = false,
    ): ?string {
        $root = \realpath($this->assetRoot);
        if (!($root is string)) return null;
        $prefix = Str\trim_right($root, '/').'/';
        $file = \realpath($prefix.$path);
        if (
            !($file is string) ||
            !Str\starts_with($file, $prefix) ||
            !\is_file($file)
        )
            return null;
        if (
            $publicAsset &&
            !self::isAssetPath(Str\slice($file, Str\length($prefix)))
        )
            return null;
        return $file;
    }

    // Get the chunk for the given entry point / asset.
    protected static function chunk(
        \Hacklar\ViteBuild $build,
        string $file,
    ): \Hacklar\ViteChunk {
        $chunk = $build['entries'][$file] ?? null;
        invariant($chunk is nonnull, 'Vite manifest is missing %s', $file);
        return $chunk;
    }

    private static function paths(mixed $paths, bool $assets): vec<string> {
        invariant($paths is vec<_>, 'Invalid Vite manifest path list');
        $result = vec[];
        foreach ($paths as $path) {
            invariant(
                $path is string &&
                    (
                        $assets
                            ? self::isAssetPath($path)
                            : self::relativePath($path)
                    ),
                'Invalid Vite manifest path',
            );
            $result[] = $path;
        }
        return $result;
    }

    // Get the manifest file for the build directory.
    protected function manifest(): \Hacklar\ViteBuild {
        $path = $this->manifestPath();
        if ($path is null)
            throw new \Hacklar\HttpError(
                503,
                'Build the browser app with npm run build',
            );
        $json = \file_get_contents($path);
        invariant($json is string, 'Cannot read Vite manifest');
        $data = \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
        invariant($data is dict<_, _>, 'Invalid Vite manifest');
        $entries = dict[];
        $files = keyset[];
        $integrity = dict[];
        foreach ($data as $source => $chunk) {
            invariant(
                $source is string &&
                    self::relativePath($source) &&
                    $chunk is dict<_, _>,
                'Invalid Vite manifest entry',
            );
            $file = $chunk['file'] ?? null;
            invariant(
                $file is string && self::isAssetPath($file),
                'Invalid Vite asset',
            );
            $css = self::paths($chunk['css'] ?? vec[], true);
            $imports = self::paths($chunk['imports'] ?? vec[], false);
            $entries[$source] =
                shape('file' => $file, 'css' => $css, 'imports' => $imports);
            $dynamic = $chunk['dynamicImports'] ?? null;
            if ($dynamic is nonnull)
                $entries[$source]['dynamicImports'] =
                    self::paths($dynamic, false);
            $files[] = $file;
            foreach ($css as $style) {
                invariant(
                    self::contentType($style) === 'text/css',
                    'Invalid Vite stylesheet',
                );
                $files[] = $style;
            }
            foreach (self::paths($chunk['assets'] ?? vec[], true) as $asset)
                $files[] = $asset;
            $key = $this->integrityKey;
            $hash = $key is null ? null : ($chunk[$key] ?? null);
            if ($hash is nonnull) {
                invariant(
                    $hash is string &&
                        Regex\matches(
                            $hash,
                            re'~^sha(?:256|384|512)-[A-Za-z0-9+/]+={0,2}(?: +sha(?:256|384|512)-[A-Za-z0-9+/]+={0,2})*$~D',
                        ),
                    'Invalid Vite integrity hash',
                );
                $integrity[$file] = $hash;
            }
        }
        return shape(
            'entries' => $entries,
            'files' => $files,
            'integrity' => $integrity,
            'version' => \hash('sha256', $json) as string,
        );
    }
}
