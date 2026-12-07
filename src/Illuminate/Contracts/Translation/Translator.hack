namespace Illuminate\Contracts\Translation;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract; applications may bind their own translator. */
interface Translator {
    // Get the translation for a given key: a string, or a group's lines.
    public function get(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
    ): mixed;

    // Get a translation according to an integer value. $number is an int,
    // float, numeric string, Container or Countable.
    public function choice(
        string $key,
        mixed $number,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
    ): string;

    // Get the default locale being used.
    public function getLocale(): string;

    // Set the default locale.
    public function setLocale(string $locale): void;
}
