namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Str, Vec};

/**
 * Laravel's font manifest reader for the Vite fonts plugin. Laravel's
 * public_path() is the constructor's public path. Manifests are decoded
 * into Hack dicts and cached per path for the process, as Laravel's
 * static cache is. This port's Vite renders XHP tags and has no fonts()
 * helper yet, so callers render the resolved CSS themselves.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class ViteFonts {
    // The cached font manifests.
    private static dict<string, dict<string, mixed>> $manifests = dict[];

    public function __construct(private string $publicPath) {}

    // Read the font manifest for the given configuration.
    public function manifest(
        bool $isHot,
        string $buildDirectory,
        string $manifestFilename,
        string $hotFile,
    ): ?dict<string, mixed> {
        $path = $isHot
            ? \dirname($hotFile).'/fonts-manifest.dev.json'
            : $this->publicPath($buildDirectory.'/'.$manifestFilename);

        return $this->readManifest($path);
    }

    // Read and decode a manifest file.
    protected function readManifest(string $path): ?dict<string, mixed> {
        $cached = self::$manifests[$path] ?? null;
        if ($cached is nonnull) return $cached;

        if (!\is_file($path)) return null;

        $contents = (string)\file_get_contents($path);
        $manifest = \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS);

        if (!($manifest is dict<_, _>))
            throw new ViteException(
                'The font manifest at ['.$path.'] is not valid JSON.',
            );

        $decoded = self::stringKeys($manifest);
        self::$manifests[$path] = $decoded;
        return $decoded;
    }

    // Resolve the CSS content from the manifest.
    public function resolveStyleContent(
        dict<string, mixed> $manifest,
        ?vec<string> $aliases,
        string $buildDirectory,
    ): string {
        $style = $manifest['style'] ?? null;
        if (!($style is KeyedContainer<_, _>)) return '';
        $style = self::stringKeys($style);

        if ($aliases is nonnull)
            return $this->resolveFilteredStyleContent($style, $aliases);
        $inline = $style['inline'] ?? null;
        if ($inline is string) return $inline;
        $file = $style['file'] ?? null;
        if ($file is string)
            return $this->readStyleFile($buildDirectory, $file);
        return '';
    }

    // Resolve CSS content filtered to specific font aliases.
    protected function resolveFilteredStyleContent(
        dict<string, mixed> $style,
        vec<string> $aliases,
    ): string {
        $familyStyles = $style['familyStyles'] ?? dict[];
        $variables = $style['variables'] ?? dict[];

        if (!($familyStyles is KeyedContainer<_, _>))
            throw new ViteException(
                'The font manifest [style.familyStyles] must be an object keyed by alias; the manifest was likely produced by an incompatible plugin version.',
            );

        if (!($variables is KeyedContainer<_, _>))
            throw new ViteException(
                'The font manifest [style.variables] must be an object keyed by alias; the manifest was likely produced by an incompatible plugin version.',
            );

        $familyStyles = self::stringKeys($familyStyles);
        $variables = self::stringKeys($variables);
        $parts = vec[];

        foreach ($aliases as $alias) {
            $part = $familyStyles[$alias] ?? null;
            if ($part is nonnull) $parts[] = (string)$part;
        }

        if ($variables !== dict[])
            $parts[] = $this->filterVariables($variables, $aliases);

        return Str\join($parts, "\n\n");
    }

    // Filter CSS variable declarations to only include the given aliases.
    protected function filterVariables(
        dict<string, mixed> $variables,
        vec<string> $aliases,
    ): string {
        $declarations = vec[];

        foreach ($aliases as $alias) {
            $variable = $variables[$alias] ?? null;
            if ($variable is nonnull) $declarations[] = '  '.(string)$variable;
        }

        if ($declarations === vec[]) return '';

        return ":root {\n".Str\join($declarations, "\n")."\n}";
    }

    // Read a CSS file from the build directory.
    protected function readStyleFile(
        string $buildDirectory,
        string $file,
    ): string {
        $path = $this->publicPath($buildDirectory.'/'.$file);

        if (!\is_file($path))
            throw new ViteException(
                'Unable to locate font CSS file from manifest: '.$path.'.',
            );

        return (string)\file_get_contents($path);
    }

    // Validate the manifest structure.
    public function ensureValidManifest(dict<string, mixed> $manifest): void {
        $version = $manifest['version'] ?? null;
        if ($version is null)
            throw new ViteException(
                'The font manifest is missing the [version] key.',
            );

        if ($version !== 1)
            throw new ViteException(
                'Unsupported font manifest version ['.
                \HackCompat\View\string_value($version).
                ']. Supported versions: 1.',
            );

        if (!(($manifest['families'] ?? null) is KeyedContainer<_, _>))
            throw new ViteException(
                'The font manifest is missing the [families] key.',
            );
    }

    // Validate that all requested aliases exist in the manifest.
    public function ensureValidFamilies(
        vec<string> $aliases,
        dict<string, mixed> $manifest,
    ): void {
        $families = $manifest['families'] ?? dict[];
        $available = $families is KeyedContainer<_, _>
            ? Vec\map(Vec\keys($families), $key ==> (string)$key)
            : vec[];

        foreach ($aliases as $alias) {
            if (!C\contains($available, $alias))
                throw new ViteException(
                    'Font alias ['.
                    $alias.
                    '] is not defined in the font manifest. Available aliases: '.
                    Str\join($available, ', ').
                    '.',
                );
        }
    }

    // Validate the structure of preload entries.
    public function ensureValidPreloads(
        vec<dict<string, mixed>> $preloads,
        bool $isHot,
    ): void {
        $urlKey = $isHot ? 'url' : 'file';

        foreach ($preloads as $index => $preload) {
            $alias = $preload['alias'] ?? null;
            if ($alias is null)
                throw new ViteException(
                    'Font manifest preload entry ['.
                    $index.
                    '] is missing the [alias] key.',
                );

            if (($preload[$urlKey] ?? null) is null)
                throw new ViteException(
                    'Font manifest preload entry ['.
                    $index.
                    '] for alias ['.
                    \HackCompat\View\string_value($alias).
                    '] is missing the ['.
                    $urlKey.
                    '] key.',
                );
        }
    }

    // Flush the cached manifests.
    public function flush(): void {
        self::$manifests = dict[];
    }

    private function publicPath(string $path): string {
        return Str\trim_right($this->publicPath, '/').
            '/'.
            Str\trim_left($path, '/');
    }

    private static function stringKeys(
        KeyedContainer<arraykey, mixed> $values,
    ): dict<string, mixed> {
        $result = dict[];
        foreach ($values as $key => $value)
            $result[(string)$key] = $value;
        return $result;
    }
}
