namespace Illuminate\View;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\View\ViewHints;
use type Illuminate\Filesystem\Filesystem;

/**
 * Laravel's FileViewFinder. Hack cannot include PHP templates, so the
 * default extensions are the static ones Laravel serves through its file
 * engine, css and html; the "blade.php" and "php" defaults are dropped.
 * Hack views are found by name in HackCompat\View\ViewRegistry, which
 * falls back to this finder. HHVM has no PHP_MAXPATHLEN, so the path
 * length limit is Linux's 4096.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's finder may be extended. */
class FileViewFinder implements ViewFinderInterface {
    const int MAX_PATH_LENGTH = 4096;

    // The array of active view paths.
    protected vec<string> $paths;

    // The array of views that have been located.
    protected dict<string, string> $views = dict[];

    // The namespace to file path hints.
    protected dict<string, vec<string>> $hints = dict[];

    // Register a view extension with the finder.
    protected vec<string> $extensions = vec['css', 'html'];

    // Create a new file view loader instance.
    public function __construct(
        protected Filesystem $files,
        vec<string> $paths,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<string> $extensions = null,
    ) {
        $this->paths = Vec\map($paths, $path ==> $this->resolvePath($path));

        if ($extensions is nonnull) {
            $this->extensions = $extensions;
        }
    }

    // Get the fully qualified location of the view.
    public function find(string $view): string {
        $found = $this->views[$view] ?? null;
        if ($found is nonnull) return $found;

        $view = Str\trim($view);
        $path = $this->hasHintInformation($view)
            ? $this->findNamespacedView($view)
            : $this->findInPaths($view, $this->paths);
        $this->views[$view] = $path;
        return $path;
    }

    // Get the path to a template with a named path.
    protected function findNamespacedView(string $name): string {
        list($namespace, $view) = $this->parseNamespaceSegments($name);

        return $this->findInPaths($view, $this->hints[$namespace]);
    }

    // Get the segments of a template with a named path.
    protected function parseNamespaceSegments(string $name): (string, string) {
        $segments = Str\split($name, self::HINT_PATH_DELIMITER);

        if (C\count($segments) !== 2) {
            throw new \InvalidArgumentException(
                'View ['.$name.'] has an invalid name.',
            );
        }

        if (!C\contains_key($this->hints, $segments[0])) {
            throw new \InvalidArgumentException(
                'No hint path defined for ['.$segments[0].'].',
            );
        }

        return tuple($segments[0], $segments[1]);
    }

    // Find the given view in the list of paths.
    protected function findInPaths(string $name, vec<string> $paths): string {
        foreach ($paths as $path) {
            foreach ($this->getPossibleViewFiles($name) as $file) {
                $viewPath = $path.'/'.$file;

                if (
                    Str\length($viewPath) < (self::MAX_PATH_LENGTH - 1) &&
                    $this->files->exists($viewPath)
                ) {
                    return $viewPath;
                }
            }
        }

        throw new \InvalidArgumentException('View ['.$name.'] not found.');
    }

    // Get an array of possible view files.
    protected function getPossibleViewFiles(string $name): vec<string> {
        return Vec\map(
            $this->extensions,
            $extension ==> Str\replace($name, '.', '/').'.'.$extension,
        );
    }

    // Add a location to the finder.
    public function addLocation(string $location): void {
        $this->paths[] = $this->resolvePath($location);
    }

    // Prepend a location to the finder.
    public function prependLocation(string $location): void {
        $this->paths =
            Vec\concat(vec[$this->resolvePath($location)], $this->paths);
    }

    // Resolve the path.
    protected function resolvePath(string $path): string {
        $real = \realpath($path);
        return $real is string && $real !== '' ? $real : $path;
    }

    // Add a namespace hint to the finder.
    public function addNamespace(string $namespace, ViewHints $hints): void {
        $hints = $this->resolveHints($hints);

        $existing = $this->hints[$namespace] ?? null;
        if ($existing is nonnull) {
            $hints = Vec\concat($existing, $hints);
        }

        $this->hints[$namespace] = $hints;
    }

    // Prepend a namespace hint to the finder.
    public function prependNamespace(
        string $namespace,
        ViewHints $hints,
    ): void {
        $hints = $this->resolveHints($hints);

        $existing = $this->hints[$namespace] ?? null;
        if ($existing is nonnull) {
            $hints = Vec\concat($hints, $existing);
        }

        $this->hints[$namespace] = $hints;
    }

    // Replace the namespace hints for the given namespace.
    public function replaceNamespace(
        string $namespace,
        ViewHints $hints,
    ): void {
        $this->hints[$namespace] = $this->resolveHints($hints);
    }

    private function resolveHints(ViewHints $hints): vec<string> {
        return Vec\map(
            $hints is string ? vec[$hints] : $hints,
            $hint ==> $this->resolvePath($hint),
        );
    }

    // Register an extension with the view finder.
    public function addExtension(string $extension): void {
        $this->extensions = Vec\concat(
            vec[$extension],
            Vec\filter($this->extensions, $known ==> $known !== $extension),
        );
    }

    // Returns whether or not the view name has any hint information.
    public function hasHintInformation(string $name): bool {
        $position = Str\search($name, self::HINT_PATH_DELIMITER);
        return $position is nonnull && $position > 0;
    }

    // Flush the cache of located views.
    public function flush(): void {
        $this->views = dict[];
    }

    // Get the filesystem instance.
    public function getFilesystem(): Filesystem {
        return $this->files;
    }

    // Set the active view paths.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setPaths(vec<string> $paths): this {
        $this->paths = $paths;

        return $this;
    }

    // Get the active view paths.
    public function getPaths(): vec<string> {
        return $this->paths;
    }

    // Get the views that have been located.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getViews(): dict<string, string> {
        return $this->views;
    }

    // Get the namespace to file path hints.
    public function getHints(): dict<string, vec<string>> {
        return $this->hints;
    }

    // Get registered extensions.
    public function getExtensions(): vec<string> {
        return $this->extensions;
    }
}
