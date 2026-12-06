namespace Illuminate\Foundation;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{link, script};
use namespace HH\Lib\{C, Regex, Str, Vec};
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
        if ($this->development)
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
        foreach ($css as $file)
            $tags[] = self::link('stylesheet', $file, $build, $nonce);
        foreach ($modules as $file) {
            if (!C\contains($scripts, $file))
                $tags[] = self::link('modulepreload', $file, $build, $nonce);
        }
        foreach ($scripts as $file) {
            $integrity = $build['integrity'][$file] ?? null;
            $tags[] =
                <script
                    type="module"
                    src={self::publicUrl($file)}
                    integrity={$integrity}
                    crossorigin={$integrity is null ? null : 'anonymous'}
                    nonce={$nonce}
                />;
        }
        return shape('tags' => $tags, 'version' => $build['version']);
    }

    public function url(string $source): string {
        invariant(self::relativePath($source), 'Invalid Vite source path');
        if ($this->development)
            return $this->developmentOrigin.'/'.self::encodePath($source);
        return self::publicUrl(self::entry($this->manifest(), $source)['file']);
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
            $tags[] = Regex\matches(
                $entry,
                re'/\.(css|less|sass|scss|styl|stylus|pcss|postcss|sss)$/iD',
            )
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

    private static function link(
        string $rel,
        string $file,
        \Hacklar\ViteBuild $build,
        ?string $nonce,
    ): link {
        $integrity = $build['integrity'][$file] ?? null;
        return
            <link
                rel={$rel}
                href={self::publicUrl($file)}
                integrity={$integrity}
                crossorigin={$integrity is null ? null : 'anonymous'}
                nonce={$nonce}
            />;
    }

    private static function publicUrl(string $file): string {
        return '/build/'.self::encodePath($file);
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
        $path = $this->insideRoot('manifest.json') ??
            $this->insideRoot('.vite/manifest.json');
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
            $hash = $chunk['integrity'] ?? null;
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
