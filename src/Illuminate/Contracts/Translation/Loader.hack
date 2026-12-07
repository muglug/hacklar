namespace Illuminate\Contracts\Translation;

// Loads the language lines of a locale's group, in a namespace or '*'.
interface Loader {
    // Load the messages for the given locale.
    public function load(
        string $locale,
        string $group,
        ?string $namespace = null,
    ): dict<arraykey, mixed>;

    // Add a new namespace to the loader.
    public function addNamespace(string $namespace, string $hint): void;

    // Add a new JSON path to the loader.
    public function addJsonPath(string $path): void;

    // Get an array of all the registered namespaces.
    public function namespaces(): dict<string, string>;
}
