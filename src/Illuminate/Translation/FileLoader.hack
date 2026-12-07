namespace Illuminate\Translation;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Contracts\Translation\Loader;

// Laravel's array|string $path.
case type FileLoaderPaths = string | vec<string>;

// Reads a file's contents, or returns null when the file does not exist.
type TranslationFileReader = (function(string): ?string);

/**
 * Laravel's Illuminate\Translation\FileLoader. Laravel's group files are
 * PHP files that return arrays, which Hack cannot load (and a Hack file
 * that returns a dict cannot be required under RepoAuthoritative mode), so
 * group files are JSON: lang/en/validation.json instead of
 * lang/en/validation.php, and vendor overrides are
 * lang/vendor/{namespace}/{locale}/{group}.json. JSON translation files
 * (lang/en.json) load as upstream.
 *
 * There is no Illuminate\Filesystem\Filesystem port, so in its place the
 * loader takes a reader that returns a file's contents, or null when the
 * file does not exist (Filesystem's exists and get in one call). Null
 * reads the local disk.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's loaders may be extended. */
class FileLoader implements Loader {
    // The filesystem reader.
    protected TranslationFileReader $files;

    // The default paths for the loader.
    protected vec<string> $paths;

    // All of the registered paths to JSON translation files.
    protected vec<string> $jsonPaths = vec[];

    // All of the namespace hints.
    protected dict<string, string> $hints = dict[];

    // Create a new file loader instance.
    public function __construct(
        ?TranslationFileReader $files,
        FileLoaderPaths $path,
    ) {
        $this->files = $files ?? FileLoader::readLocalFile<>;

        $this->paths = $path is string ? vec[$path] : $path;
    }

    // Load the messages for the given locale.
    public function load(
        string $locale,
        string $group,
        ?string $namespace = null,
    ): dict<arraykey, mixed> {
        if (
            $this->isUnsafePathSegment($locale) ||
            ($group !== '*' && $this->isUnsafePathSegment($group, true))
        ) {
            return dict[];
        }

        if ($group === '*' && $namespace === '*') {
            return $this->loadJsonPaths($locale);
        }

        if ($namespace is null || $namespace === '*') {
            return $this->loadPaths($this->paths, $locale, $group);
        }

        return $this->loadNamespaced($locale, $group, $namespace);
    }

    // Load a namespaced translation group.
    protected function loadNamespaced(
        string $locale,
        string $group,
        string $namespace,
    ): dict<arraykey, mixed> {
        $hint = $this->hints[$namespace] ?? null;
        if ($hint is nonnull) {
            $lines = $this->loadPaths(vec[$hint], $locale, $group);

            return $this->loadNamespaceOverrides(
                $lines,
                $locale,
                $group,
                $namespace,
            );
        }

        return dict[];
    }

    // Load a local namespaced translation group for overrides.
    protected function loadNamespaceOverrides(
        dict<arraykey, mixed> $lines,
        string $locale,
        string $group,
        string $namespace,
    ): dict<arraykey, mixed> {
        $output = $lines;
        foreach ($this->paths as $path) {
            $file = $path.'/vendor/'.$namespace.'/'.$locale.'/'.$group.'.json';
            $decoded = $this->readJson($file);
            if ($decoded is nonnull) {
                $output = self::replaceRecursive($output, $decoded);
            }
        }

        return $output;
    }

    // Load a locale from a given path.
    protected function loadPaths(
        vec<string> $paths,
        string $locale,
        string $group,
    ): dict<arraykey, mixed> {
        $output = dict[];
        foreach ($paths as $path) {
            $decoded = $this->readJson($path.'/'.$locale.'/'.$group.'.json');
            if ($decoded is nonnull) {
                $output = self::replaceRecursive($output, $decoded);
            }
        }

        return $output;
    }

    // Load a locale from the given JSON file path.
    protected function loadJsonPaths(string $locale): dict<arraykey, mixed> {
        $output = dict[];
        foreach (Vec\concat($this->jsonPaths, $this->paths) as $path) {
            $decoded = $this->readJson($path.'/'.$locale.'.json');
            if ($decoded is nonnull) {
                // PHP's array_replace: later files win, keys keep their order.
                foreach ($decoded as $key => $value) {
                    $output[$key] = $value;
                }
            }
        }

        return $output;
    }

    // Decode a JSON translation file, or null when it does not exist.
    private function readJson(string $full): ?dict<arraykey, mixed> {
        $contents = ($this->files)($full);
        if ($contents is null) {
            return null;
        }

        $decoded = \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS);

        if (!($decoded is KeyedContainer<_, _>)) {
            throw new \RuntimeException(
                'Translation file ['.
                $full.
                '] contains an invalid JSON structure.',
            );
        }

        return self::toDict($decoded);
    }

    // PHP's array_replace_recursive.
    private static function replaceRecursive(
        dict<arraykey, mixed> $base,
        dict<arraykey, mixed> $replacements,
    ): dict<arraykey, mixed> {
        foreach ($replacements as $key => $value) {
            $current = $base[$key] ?? null;
            if (
                $value is KeyedContainer<_, _> &&
                $current is KeyedContainer<_, _>
            ) {
                $merged = self::replaceRecursive(
                    self::toDict($current),
                    self::toDict($value),
                );
                $base[$key] = ($value is vec<_> && $current is vec<_>)
                    ? vec($merged)
                    : $merged;
            } else {
                $base[$key] = $value;
            }
        }

        return $base;
    }

    private static function toDict(
        KeyedContainer<arraykey, mixed> $items,
    ): dict<arraykey, mixed> {
        $dict = dict[];
        foreach ($items as $key => $value) {
            $dict[$key] = $value;
        }
        return $dict;
    }

    // Determine if the given value is unsafe to use as part of a translation
    // file path.
    protected function isUnsafePathSegment(
        string $value,
        bool $allowSlashes = false,
    ): bool {
        return $value === '' ||
            Str\contains($value, '..') ||
            Str\contains($value, '\\') ||
            Str\contains($value, "\0") ||
            (!$allowSlashes && Str\contains($value, '/'));
    }

    // Add a new namespace to the loader.
    public function addNamespace(string $namespace, string $hint): void {
        $this->hints[$namespace] = $hint;
    }

    // Get an array of all the registered namespaces.
    public function namespaces(): dict<string, string> {
        return $this->hints;
    }

    // Add a new path to the loader.
    public function addPath(string $path): void {
        $this->paths[] = $path;
    }

    // Add a new JSON path to the loader.
    public function addJsonPath(string $path): void {
        $this->jsonPaths[] = $path;
    }

    // Get an array of all the registered paths to translation files.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function paths(): vec<string> {
        return $this->paths;
    }

    // Get an array of all the registered paths to JSON translation files.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function jsonPaths(): vec<string> {
        return $this->jsonPaths;
    }

    // The default reader: the local disk.
    private static function readLocalFile(string $path): ?string {
        if (!\is_file($path)) {
            return null;
        }
        $contents = \file_get_contents($path);
        return $contents is string ? $contents : null;
    }
}
