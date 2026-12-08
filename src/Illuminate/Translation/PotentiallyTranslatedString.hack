namespace Illuminate\Translation;

use type Illuminate\Contracts\Translation\Translator as TranslatorContract;

// Laravel's Illuminate\Translation\PotentiallyTranslatedString: a string
// that renders as its translation once translated.
/* HAKANA_IGNORE[UnusedClass] Laravel API, for validation rule messages. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel extends it for validation rule messages. */
class PotentiallyTranslatedString implements \StringishObject {
    // The translated string.
    protected ?string $translation = null;

    // Create a new potentially translated string.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function __construct(
        protected string $string,
        protected TranslatorContract $translator,
    ) {}

    // Translate the string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function translate(
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
    ): this {
        $translation = $this->translator->get($this->string, $replace, $locale);
        $this->translation =
            $translation is string ? $translation : $this->string;

        return $this;
    }

    // Translates the string based on a count.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function translateChoice(
        mixed $number,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
    ): this {
        $this->translation = $this->translator
            ->choice($this->string, $number, $replace, $locale);

        return $this;
    }

    // Get the original string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function original(): string {
        return $this->string;
    }

    // Get the potentially translated string.
    public function __toString(): string {
        return $this->translation ?? $this->string;
    }

    // Get the potentially translated string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toString(): string {
        return $this->__toString();
    }
}
