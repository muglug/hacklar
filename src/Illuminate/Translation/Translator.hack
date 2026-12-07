namespace Illuminate\Translation;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Contracts\Translation\Loader;
use type Illuminate\Contracts\Translation\Translator as TranslatorContract;
use type Illuminate\Support\{Arr, NamespacedItemResolver};

// The loaded lines: namespace => group => locale => lines.
type LoadedTranslations =
    dict<string, dict<string, dict<string, dict<arraykey, mixed>>>>;

// Laravel's missing translation key callback: ($key, $replace, $locale,
// $fallback), returning the key to use, or null for the given key.
type MissingTranslationKeyCallback = (function(
    string,
    dict<arraykey, mixed>,
    string,
    bool,
): ?string);

/**
 * Laravel's Illuminate\Translation\Translator, without Macroable.
 *
 * Replacement values are strings, ints, floats, bools, null (as ''),
 * Hack enum values (which are their values), objects with a stringable()
 * handler for their exact class, other \StringishObjects, and Closures
 * taking the tag's contents for <tag>...</tag> replacements. stringable()
 * takes the handled class as a type argument, where Laravel reflects the
 * closure's parameter type.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's translator may be extended. */
class Translator
    extends NamespacedItemResolver
    implements TranslatorContract {
    // The default locale being used by the translator.
    protected string $locale = '';

    // The fallback locale used by the translator.
    protected ?string $fallback = null;

    // The array of loaded translation groups.
    protected LoadedTranslations $loaded = dict[];

    // The message selector.
    protected ?MessageSelector $selector = null;

    // The callable that should be invoked to determine applicable locales.
    protected ?(function(vec<string>): vec<string>) $determineLocalesUsing =
        null;

    // The custom rendering callbacks for stringable objects, by class.
    protected dict<string, (function(mixed): string)> $stringableHandlers =
        dict[];

    // The callback that is responsible for handling missing translation keys.
    protected ?MissingTranslationKeyCallback $missingTranslationKeyCallback =
        null;

    // Indicates whether missing translation keys should be handled.
    protected bool $handleMissingTranslationKeys = true;

    // Create a new translator instance.
    public function __construct(protected Loader $loader, string $locale) {
        $this->setLocale($locale);
    }

    // Determine if a translation exists for a given locale.
    public function hasForLocale(string $key, ?string $locale = null): bool {
        return $this->has($key, $locale, false);
    }

    // Determine if a translation exists.
    public function has(
        string $key,
        ?string $locale = null,
        bool $fallback = true,
    ): bool {
        $locale = $this->localeOrDefault($locale);

        // We should temporarily disable the handling of missing translation keys
        // while performing the existence check. After the check, we will turn
        // the missing translation keys handling back to its original value.
        $handleMissingTranslationKeys = $this->handleMissingTranslationKeys;

        $this->handleMissingTranslationKeys = false;

        $line = $this->get($key, dict[], $locale, $fallback);

        $this->handleMissingTranslationKeys = $handleMissingTranslationKeys;

        // For JSON translations, the loaded files will contain the correct line.
        // Otherwise, we must assume we are handling typical translation file
        // and check if the returned line is not the same as the given key.
        $json = $this->loaded['*']['*'][$locale] ?? dict[];
        if (self::lineFor($json, $key) is nonnull) {
            return true;
        }

        return $line !== $key;
    }

    // Get the translation for the given key: a string, or a vec or dict of
    // a group's lines.
    public function get(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
        bool $fallback = true,
    ): mixed {
        $locale = $this->localeOrDefault($locale);

        // For JSON translations, there is only one file per locale, so we will simply load
        // that file and then we will be ready to check the array for the key. These are
        // only one level deep so we do not need to do any fancy searching through it.
        $this->load('*', '*', $locale);

        $line = self::lineFor($this->loaded['*']['*'][$locale] ?? dict[], $key);

        // If we can't find a translation for the JSON key, we will attempt to translate it
        // using the typical translation file. This way developers can always just use a
        // helper such as __ instead of having to pick between trans or __ with views.
        if ($line is null) {
            $segments = $this->parseKey($key);
            $namespace = $segments[0] as nonnull;
            $group = $segments[1] as nonnull;
            $item = $segments[2];

            // Here we will get the locale that should be used for the language line. If one
            // was not passed, we will use the default locales which was given to us when
            // the translator was instantiated. Then, we can load the lines and return.
            $locales = $fallback ? $this->localeArray($locale) : vec[$locale];

            foreach ($locales as $languageLineLocale) {
                $line = $this->getLine(
                    $namespace,
                    $group,
                    $languageLineLocale,
                    $item,
                    $replace,
                );
                if ($line is nonnull) {
                    return $line;
                }
            }

            $key = $this->handleMissingTranslationKey(
                $key,
                $replace,
                $locale,
                $fallback,
            );
        }

        // If the line doesn't exist, we will return back the key which was requested as
        // that will be quick to spot in the UI if language keys are wrong or missing
        // from the application's language files. Otherwise we can return the line.
        return $this->makeReplacements(
            ($line is string && $line !== '' && $line !== '0') ? $line : $key,
            $replace,
        );
    }

    // Get the specified string translation value.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: callers may skip the fallback locale. */
    public function string(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
        bool $fallback = true,
    ): string {
        $value = $this->get($key, $replace, $locale, $fallback);

        if (!($value is string)) {
            throw new \InvalidArgumentException(Str\format(
                'Translation value for key [%s] must be a string, %s given.',
                $key,
                self::typeName($value),
            ));
        }

        return $value;
    }

    // Get the specified array translation value.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: callers may skip the fallback locale. */
    public function array(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
        bool $fallback = true,
    ): KeyedContainer<arraykey, mixed> {
        $value = $this->get($key, $replace, $locale, $fallback);

        if ($value is vec<_>) {
            return $value;
        }
        if ($value is dict<_, _>) {
            return $value;
        }

        throw new \InvalidArgumentException(Str\format(
            'Translation value for key [%s] must be an array, %s given.',
            $key,
            self::typeName($value),
        ));
    }

    // PHP's gettype, with vecs and dicts as arrays.
    private static function typeName(mixed $value): string {
        return $value is Container<_> ? 'array' : (string)\gettype($value);
    }

    // Get a translation according to an integer value. $number is an int,
    // float, numeric string, Container or Countable.
    public function choice(
        string $key,
        mixed $number,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
    ): string {
        $locale = $this->localeForChoice($key, $locale);
        $line = $this->get($key, dict[], $locale);

        // If the given "number" is actually an array or countable we will simply count the
        // number of elements in an instance. This allows developers to pass an array of
        // items without having to count it on their end first which gives bad syntax.
        if ($number is Container<_>) {
            $number = C\count($number);
        } else if ($number is \Countable) {
            $number = $number->count();
        }

        if (
            !(
                $number is int ||
                $number is float ||
                $number is string ||
                $number is null
            )
        ) {
            throw new \InvalidArgumentException(
                'A choice number must be an int, float, string, array or Countable.',
            );
        }

        if (($replace['count'] ?? null) is null) {
            $replace['count'] = $number;
        }

        if (!($line is string)) {
            throw new \InvalidArgumentException(Str\format(
                'Translation value for key [%s] must be a string, %s given.',
                $key,
                self::typeName($line),
            ));
        }

        return $this->makeReplacements(
            $this->getSelector()->choose($line, $number, $locale ?? ''),
            $replace,
        );
    }

    // Get the proper locale for a choice operation.
    protected function localeForChoice(string $key, ?string $locale): ?string {
        $locale = $this->localeOrDefault($locale);

        return $this->hasForLocale($key, $locale) ? $locale : $this->fallback;
    }

    // Retrieve a language line out the loaded array.
    protected function getLine(
        string $namespace,
        string $group,
        string $locale,
        ?string $item,
        dict<arraykey, mixed> $replace,
    ): mixed {
        $this->load($namespace, $group, $locale);

        $line = Arr::get($this->loaded[$namespace][$group][$locale], $item);

        if ($line is string) {
            return $this->makeReplacements($line, $replace);
        } else if (
            ($line is vec<_> || $line is dict<_, _>) && !C\is_empty($line)
        ) {
            return $this->replaceRecursive($line, $replace);
        }

        return null;
    }

    // PHP's array_walk_recursive over a group's lines, replacing in each
    // string.
    private function replaceRecursive(
        mixed $value,
        dict<arraykey, mixed> $replace,
    ): mixed {
        if ($value is string) {
            return $this->makeReplacements($value, $replace);
        }
        if ($value is vec<_>) {
            return
                Vec\map($value, $v ==> $this->replaceRecursive($v, $replace));
        }
        if ($value is dict<_, _>) {
            $lines = dict[];
            foreach ($value as $key => $v) {
                $lines[$key] = $this->replaceRecursive($v, $replace);
            }
            return $lines;
        }
        return $value;
    }

    // Make the place-holder replacements on a line.
    protected function makeReplacements(
        string $line,
        dict<arraykey, mixed> $replace,
    ): string {
        if (C\is_empty($replace)) {
            return $line;
        }

        $shouldReplace = dict[];

        foreach ($replace as $key => $value) {
            $key = (string)$key;

            if ($value is \Closure) {
                $line = self::replaceTags($line, $key, $value);

                continue;
            }

            $value = $this->replacementString($value);

            $shouldReplace[':'.\Illuminate\Support\Str::ucfirst($key)] =
                \Illuminate\Support\Str::ucfirst($value);
            $shouldReplace[':'.\Illuminate\Support\Str::upper($key)] =
                \Illuminate\Support\Str::upper($value);
            $shouldReplace[':'.$key] = $value;
        }

        /* HAKANA_IGNORE[PHPStandardLibrary] strtr's array form replaces the longest keys first, once each. */
        return (string)\strtr($line, $shouldReplace);
    }

    // A replacement value as a string.
    private function replacementString(mixed $value): string {
        if ($value is null) {
            return '';
        }
        if ($value is string) {
            return $value;
        }
        if ($value is int || $value is float) {
            return (string)$value;
        }
        if ($value is bool) {
            return $value ? '1' : '';
        }
        if (\is_object($value)) {
            $handler = $this->stringableHandlers[\get_class($value)] ?? null;
            if ($handler is nonnull) {
                return $handler($value);
            }
            if ($value is \StringishObject) {
                return $value->__toString();
            }
        }
        throw new \InvalidArgumentException(Str\format(
            'Translation replacement values must be strings, numbers, enums or stringable, %s given.',
            self::typeName($value),
        ));
    }

    // Laravel's preg_replace_callback over /<key>(.*?)<\/key>/: each
    // <key>...</key> on one line becomes the callback's result.
    private static function replaceTags(
        string $line,
        string $key,
        \Closure $callback,
    ): string {
        $open = '<'.$key.'>';
        $close = '</'.$key.'>';
        $offset = 0;
        while (true) {
            $start = Str\search($line, $open, $offset);
            if ($start is null) {
                break;
            }
            $contentStart = $start + Str\length($open);
            $end = Str\search($line, $close, $contentStart);
            if ($end is null) {
                break;
            }
            $children = Str\slice($line, $contentStart, $end - $contentStart);
            if (Str\contains($children, "\n")) {
                $offset = $start + 1;
                continue;
            }
            /* HH_FIXME[4009] A runtime Closure is callable; Hack cannot recover its erased signature. */
            $replacement = (string)$callback($children);
            $line = Str\slice($line, 0, $start).
                $replacement.
                Str\slice($line, $end + Str\length($close));
            $offset = $start + Str\length($replacement);
        }
        return $line;
    }

    // Add translation lines to the given locale.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API: packages add lines to their namespace. */
    public function addLines(
        dict<arraykey, mixed> $lines,
        string $locale,
        string $namespace = '*',
    ): void {
        foreach ($lines as $key => $value) {
            $parts = Str\split((string)$key, '.', 2);
            $group = $parts[0];
            $item = $parts[1] ?? '';

            $this->loaded[$namespace] ??= dict[];
            $this->loaded[$namespace][$group] ??= dict[];
            $groupLines = $this->loaded[$namespace][$group][$locale] ?? dict[];
            /* HAKANA_IGNORE[UnusedReturnValue] set() updates $groupLines. */
            Arr::set(inout $groupLines, $item, $value);
            $this->loaded[$namespace][$group][$locale] = $groupLines;
        }
    }

    // Load the specified language group.
    public function load(
        string $namespace,
        string $group,
        string $locale,
    ): void {
        if ($this->isLoaded($namespace, $group, $locale)) {
            return;
        }

        // The loader is responsible for returning the array of language lines for the
        // given namespace, group, and locale. We'll set the lines in this array of
        // lines that have already been loaded so that we can easily access them.
        $lines = $this->loader->load($locale, $group, $namespace);

        $this->loaded[$namespace] ??= dict[];
        $this->loaded[$namespace][$group] ??= dict[];
        $this->loaded[$namespace][$group][$locale] = $lines;
    }

    // Determine if the given group has been loaded.
    protected function isLoaded(
        string $namespace,
        string $group,
        string $locale,
    ): bool {
        return C\contains_key(
            $this->loaded[$namespace][$group] ?? dict[],
            $locale,
        );
    }

    // Handle a missing translation key.
    protected function handleMissingTranslationKey(
        string $key,
        dict<arraykey, mixed> $replace,
        string $locale,
        bool $fallback,
    ): string {
        $callback = $this->missingTranslationKeyCallback;
        if (!$this->handleMissingTranslationKeys || $callback is null) {
            return $key;
        }

        // Prevent infinite loops...
        $this->handleMissingTranslationKeys = false;

        $key = $callback($key, $replace, $locale, $fallback) ?? $key;

        $this->handleMissingTranslationKeys = true;

        return $key;
    }

    // Register a callback that is responsible for handling missing
    // translation keys.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's registration is fluent. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function handleMissingKeysUsing(
        ?MissingTranslationKeyCallback $callback,
    ): this {
        $this->missingTranslationKeyCallback = $callback;

        return $this;
    }

    // Add a new namespace to the loader.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function addNamespace(string $namespace, string $hint): void {
        $this->loader->addNamespace($namespace, $hint);
    }

    // Add a new path to the loader. Laravel's Loader contract has no
    // addPath, so like PHP's call on a loader without one, this fails for
    // loaders other than FileLoader.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function addPath(string $path): void {
        $loader = $this->loader;
        if (!($loader is FileLoader)) {
            throw new \BadMethodCallException(
                'Call to undefined method '.\get_class($loader).'::addPath()',
            );
        }
        $loader->addPath($path);
    }

    // Add a new JSON path to the loader.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function addJsonPath(string $path): void {
        $this->loader->addJsonPath($path);
    }

    // Parse a key into namespace, group, and item.
    <<__Override>>
    public function parseKey(string $key): vec<?string> {
        $segments = parent::parseKey($key);

        if ($segments[0] is null) {
            $segments[0] = '*';
        }

        return $segments;
    }

    // Get the array of locales to be checked.
    protected function localeArray(?string $locale): vec<string> {
        $locales = Vec\filter(
            vec[$this->localeOrDefault($locale), $this->fallback],
            $value ==> $value is nonnull && $value !== '' && $value !== '0',
        )
            |> Vec\map($$, $value ==> $value as nonnull);

        $callback = $this->determineLocalesUsing;
        $determined = $callback is null ? $locales : $callback($locales);

        return Vec\unique($determined);
    }

    // Specify a callback that should be invoked to determined the applicable
    // locale array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function determineLocalesUsing(
        (function(vec<string>): vec<string>) $callback,
    ): void {
        $this->determineLocalesUsing = $callback;
    }

    // Get the message selector instance.
    public function getSelector(): MessageSelector {
        $selector = $this->selector;
        if ($selector is null) {
            $selector = new MessageSelector();
            $this->selector = $selector;
        }

        return $selector;
    }

    // Set the message selector instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setSelector(MessageSelector $selector): void {
        $this->selector = $selector;
    }

    // Get the language line loader implementation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getLoader(): Loader {
        return $this->loader;
    }

    // Get the default locale being used.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function locale(): string {
        return $this->getLocale();
    }

    // Get the default locale being used.
    public function getLocale(): string {
        return $this->locale;
    }

    // Set the default locale.
    public function setLocale(string $locale): void {
        if (
            \Illuminate\Support\Str::contains(
                $locale,
                vec['/', '\\', '..', "\0"],
            )
        ) {
            throw new \InvalidArgumentException(
                'Invalid characters present in locale.',
            );
        }

        $this->locale = $locale;
    }

    // Get the fallback locale being used.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getFallback(): ?string {
        return $this->fallback;
    }

    // Set the fallback locale being used.
    public function setFallback(string $fallback): void {
        $this->fallback = $fallback;
    }

    // Set the loaded translation groups.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setLoaded(LoadedTranslations $loaded): void {
        $this->loaded = $loaded;
    }

    // Add a handler to be executed in order to format a given class to a
    // string during translation replacements. Laravel reads the class from
    // the closure's parameter type; here it is the type argument.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function stringable<<<__Enforceable>> reify T as nonnull>(
        (function(T): string) $handler,
    ): void {
        $class = \HH\ReifiedGenerics\get_classname<T>();
        $this->stringableHandlers[$class] = (mixed $value): string ==>
            $handler($value as T);
    }

    // PHP's $locale ?: $this->locale.
    private function localeOrDefault(?string $locale): string {
        return ($locale is null || $locale === '' || $locale === '0')
            ? $this->locale
            : $locale;
    }

    // A line by key, reading an integer-like key as PHP's arrays do.
    private static function lineFor(
        dict<arraykey, mixed> $lines,
        string $key,
    ): mixed {
        $line = $lines[$key] ?? null;
        if ($line is null && Str\to_int($key) is nonnull) {
            $line = $lines[(int)$key] ?? null;
        }
        return $line;
    }
}
