namespace Illuminate\Contracts\View;

use type Illuminate\Contracts\Support\Arrayable;

// View data: a dict, or an Arrayable of string keys, as Laravel accepts.
case type ViewData = dict<string, mixed> | Arrayable<string, mixed>;

// A view name or a list of them (composer() and creator() take either).
case type ViewNames = string | vec<string>;

// Namespace hint paths: one path or a list of them.
case type ViewHints = string | vec<string>;

// share() takes one key and its value, or a dict of shared data.
case type SharedData = string | dict<string, mixed>;

/**
 * A view composer or creator. Laravel also takes "Class@method" strings
 * that the container resolves; Hack cannot call a method by name, so
 * composers are callbacks.
 */
type ViewCallback = (function(View): mixed);

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract; applications may bind their own factory. */
interface Factory {
    // Determine if a given view exists.
    public function exists(string $view): bool;

    // Get the evaluated view contents for the given path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function file(
        string $path,
        ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): View;

    // Get the evaluated view contents for the given view.
    public function make(
        string $view,
        ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): View;

    // Add a piece of shared data to the environment.
    public function share(SharedData $key, mixed $value = null): mixed;

    // Register a view composer event.
    public function composer(
        ViewNames $views,
        ViewCallback $callback,
    ): vec<ViewCallback>;

    // Register a view creator event.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function creator(
        ViewNames $views,
        ViewCallback $callback,
    ): vec<ViewCallback>;

    // Add a new namespace to the loader.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function addNamespace(string $namespace, ViewHints $hints): this;

    // Replace the namespace hints for the given namespace.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceNamespace(string $namespace, ViewHints $hints): this;
}
