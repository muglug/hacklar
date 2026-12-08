namespace Illuminate\View;

use type Illuminate\Contracts\View\ViewHints;

/**
 * Laravel's view finder contract. prependLocation() is part of the Hack
 * interface: Laravel's Factory calls it on whatever finder it holds, which
 * Hack checks statically.
 */
interface ViewFinderInterface {
    // Hint path delimiter value.
    const string HINT_PATH_DELIMITER = '::';

    // Get the fully qualified location of the view.
    public function find(string $view): string;

    // Add a location to the finder.
    public function addLocation(string $location): void;

    // Prepend a location to the finder.
    public function prependLocation(string $location): void;

    // Add a namespace hint to the finder.
    public function addNamespace(string $namespace, ViewHints $hints): void;

    // Prepend a namespace hint to the finder.
    public function prependNamespace(string $namespace, ViewHints $hints): void;

    // Replace the namespace hints for the given namespace.
    public function replaceNamespace(string $namespace, ViewHints $hints): void;

    // Add a valid view extension to the finder.
    public function addExtension(string $extension): void;

    // Flush the cache of located views.
    public function flush(): void;
}
