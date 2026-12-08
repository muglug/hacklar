namespace Illuminate\Foundation;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{link, script};
use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
final class Vite {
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
    private dict<string, dict<string, string>> $preloadedAssets = dict[];
    private ?ViteFonts $fonts = null;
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
            $file = self::entry($build, $entry)['file'];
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

    public function url(string $source): string {
        invariant(self::relativePath($source), 'Invalid Vite source path');
        if ($this->isRunningHot())
            return $this->developmentOrigin.'/'.self::encodePath($source);
        return
            $this->publicUrl(self::entry($this->manifest(), $source)['file']);
    }

    public function serve(string $path): \Illuminate\Http\Response {
        if (!self::assetPath($path))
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
        $entry = self::entry($build, $key);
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
        $nonce ??= \Illuminate\Support\Str::uuid();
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

    // The tags for the configured entry points as HTML.
    public async function toHtml(): Awaitable<string> {
        $html = '';
        foreach ($this->render($this->entryPoints)['tags'] as $tag)
            $html .= await $tag->toStringAsync();
        return $html;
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
    public function asset(string $asset): string {
        return $this->url($asset);
    }

    // The built file's contents.
    public function content(string $asset): string {
        $file = self::entry($this->manifest(), $asset)['file'];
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

    private static function assetPath(string $path): bool {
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
            !self::assetPath(Str\slice($file, Str\length($prefix)))
        )
            return null;
        return $file;
    }

    private static function entry(
        \Hacklar\ViteBuild $build,
        string $source,
    ): \Hacklar\ViteChunk {
        $chunk = $build['entries'][$source] ?? null;
        invariant($chunk is nonnull, 'Vite manifest is missing %s', $source);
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
                            ? self::assetPath($path)
                            : self::relativePath($path)
                    ),
                'Invalid Vite manifest path',
            );
            $result[] = $path;
        }
        return $result;
    }

    private function manifest(): \Hacklar\ViteBuild {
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
                $file is string && self::assetPath($file),
                'Invalid Vite asset',
            );
            $css = self::paths($chunk['css'] ?? vec[], true);
            $imports = self::paths($chunk['imports'] ?? vec[], false);
            $entries[$source] =
                shape('file' => $file, 'css' => $css, 'imports' => $imports);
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
