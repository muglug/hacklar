namespace HackCompat\View;

use namespace HH\Lib\{C, Str};
use type Facebook\XHP\Core\node;
use type Illuminate\Contracts\View\ViewHints;
use type Illuminate\View\{ViewFinderInterface, ViewName};

// A view registered as a callback: the view data in, rendered HTML out.
type ViewRenderer = (function(dict<string, mixed>): Awaitable<string>);

// A view registered as XHP: the view data in, an XHP tree out.
type XhpViewRenderer = (function(dict<string, mixed>): node);

/**
 * The typed view registry: how a Laravel view name resolves to Hack code.
 *
 * Laravel's finder maps a view name to a template file that its PHP or
 * Blade engine includes. HHVM runs a compiled repo and cannot include
 * template files, so views are Hack callbacks or XHP renderers registered
 * by name here (callback() and xhp()). The registry is the factory's
 * finder: find() normalizes the name as Laravel does and returns a
 * pseudo-path, the name plus ".callback" or ".xhp", which the factory maps
 * to the CallbackEngine or XhpEngine by extension, as it maps ".html" to
 * the file engine. Names that are not registered fall back to the wrapped
 * finder (a FileViewFinder for static html and css files), which also
 * receives the location, namespace and extension calls. Namespaced views
 * are registered under their full "namespace::name".
 */
final class ViewRegistry implements ViewFinderInterface {
    const string CALLBACK_EXTENSION = 'callback';
    const string XHP_EXTENSION = 'xhp';

    private dict<string, ViewRenderer> $callbacks = dict[];
    private dict<string, XhpViewRenderer> $xhp = dict[];

    public function __construct(private ?ViewFinderInterface $files = null) {}

    // Register a view rendered by a callback.
    /* HAKANA_IGNORE[UnusedReturnValue] Part of the registry API. */
    public function callback(string $name, ViewRenderer $renderer): this {
        $name = ViewName::normalize($name);
        unset($this->xhp[$name]);
        $this->callbacks[$name] = $renderer;
        return $this;
    }

    // Register a view rendered from an XHP tree.
    /* HAKANA_IGNORE[UnusedReturnValue] Part of the registry API. */
    public function xhp(string $name, XhpViewRenderer $renderer): this {
        $name = ViewName::normalize($name);
        unset($this->callbacks[$name]);
        $this->xhp[$name] = $renderer;
        return $this;
    }

    // Determine if a view of the given name is registered.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Part of the registry API. */
    public function has(string $name): bool {
        $name = ViewName::normalize($name);
        return C\contains_key($this->callbacks, $name) ||
            C\contains_key($this->xhp, $name);
    }

    // Get the pseudo-path of a registered view, or find a file view.
    public function find(string $view): string {
        $name = ViewName::normalize(Str\trim($view));
        if (C\contains_key($this->callbacks, $name))
            return $name.'.'.self::CALLBACK_EXTENSION;
        if (C\contains_key($this->xhp, $name))
            return $name.'.'.self::XHP_EXTENSION;
        $files = $this->files;
        if ($files is nonnull) return $files->find($view);
        throw new \InvalidArgumentException('View ['.$name.'] not found.');
    }

    // The callback registered for a pseudo-path from find().
    public function callbackAt(string $path): ViewRenderer {
        $name = self::nameAt($path, self::CALLBACK_EXTENSION);
        $renderer = $this->callbacks[$name] ?? null;
        if ($renderer is null)
            throw new \InvalidArgumentException('View ['.$name.'] not found.');
        return $renderer;
    }

    // The XHP renderer registered for a pseudo-path from find().
    public function xhpAt(string $path): XhpViewRenderer {
        $name = self::nameAt($path, self::XHP_EXTENSION);
        $renderer = $this->xhp[$name] ?? null;
        if ($renderer is null)
            throw new \InvalidArgumentException('View ['.$name.'] not found.');
        return $renderer;
    }

    private static function nameAt(string $path, string $extension): string {
        return Str\strip_suffix($path, '.'.$extension);
    }

    // The finder for views that are not registered.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Part of the registry API. */
    public function getFileFinder(): ?ViewFinderInterface {
        return $this->files;
    }

    public function addLocation(string $location): void {
        $this->files?->addLocation($location);
    }

    public function prependLocation(string $location): void {
        $this->files?->prependLocation($location);
    }

    public function addNamespace(string $namespace, ViewHints $hints): void {
        $this->files?->addNamespace($namespace, $hints);
    }

    public function prependNamespace(
        string $namespace,
        ViewHints $hints,
    ): void {
        $this->files?->prependNamespace($namespace, $hints);
    }

    public function replaceNamespace(
        string $namespace,
        ViewHints $hints,
    ): void {
        $this->files?->replaceNamespace($namespace, $hints);
    }

    public function addExtension(string $extension): void {
        $this->files?->addExtension($extension);
    }

    public function flush(): void {
        $this->files?->flush();
    }
}
