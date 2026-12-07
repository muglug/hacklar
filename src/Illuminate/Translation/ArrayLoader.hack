namespace Illuminate\Translation;

use type Illuminate\Contracts\Translation\Loader;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's loaders may be extended. */
class ArrayLoader implements Loader {
    // All of the translation messages: namespace => locale => group => lines.
    protected dict<string, dict<string, dict<string, dict<arraykey, mixed>>>>
        $messages = dict[];

    // Load the messages for the given locale.
    public function load(
        string $locale,
        string $group,
        ?string $namespace = null,
    ): dict<arraykey, mixed> {
        $namespace =
            ($namespace is null || $namespace === '') ? '*' : $namespace;

        return $this->messages[$namespace][$locale][$group] ?? dict[];
    }

    // Add a new namespace to the loader.
    public function addNamespace(
        /* HAKANA_IGNORE[UnusedParameter] Laravel's array loader ignores namespaces. */
        string $namespace,
        /* HAKANA_IGNORE[UnusedParameter] Laravel's array loader ignores namespaces. */
        string $hint,
    ): void {}

    // Add a new JSON path to the loader.
    public function addJsonPath(
        /* HAKANA_IGNORE[UnusedParameter] Laravel's array loader ignores paths. */
        string $path,
    ): void {}

    // Add messages to the loader.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: packages add messages to their namespace. */
    public function addMessages(
        string $locale,
        string $group,
        dict<arraykey, mixed> $messages,
        ?string $namespace = null,
    ): this {
        $namespace =
            ($namespace is null || $namespace === '') ? '*' : $namespace;

        $this->messages[$namespace] ??= dict[];
        $this->messages[$namespace][$locale] ??= dict[];
        $this->messages[$namespace][$locale][$group] = $messages;

        return $this;
    }

    // Get an array of all the registered namespaces.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function namespaces(): dict<string, string> {
        return dict[];
    }
}
