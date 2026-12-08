namespace Illuminate\Support;

use type Illuminate\Contracts\Support\{DeferringDisplayableValue, Htmlable};

// Encodes a value and whether to double encode; replaces convert().
type HtmlEncoder = (function(?string, bool): string);

/**
 * Laravel's EncodedHtmlString: text HTML-escaped when displayed. The
 * value is text (null, a string, an int or a Hack enum value, which stands
 * for Laravel's BackedEnum), an Htmlable kept as it is, or a
 * DeferringDisplayableValue resolved when displayed; other values throw.
 * It is kept apart from HtmlString's string, so isEmpty() checks it.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class EncodedHtmlString extends HtmlString {
    protected static ?HtmlEncoder $encodeUsingFactory = null;

    public function __construct(
        private mixed $value = '',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected bool $doubleEncode = true,
    ) {
        if (
            !(
                $value is null ||
                $value is arraykey ||
                $value is Htmlable ||
                $value is DeferringDisplayableValue
            )
        )
            throw new \InvalidArgumentException(
                'EncodedHtmlString takes text, an Htmlable or a deferred value.',
            );
        parent::__construct($value is arraykey ? (string)$value : null);
    }

    // htmlspecialchars() with or without quotes, as Laravel's e() uses it.
    public static function convert(
        ?string $value,
        bool $withQuote = true,
        bool $doubleEncode = true,
    ): string {
        $flag = $withQuote ? \ENT_QUOTES : \ENT_NOQUOTES;
        return \htmlspecialchars(
            $value ?? '',
            $flag | \ENT_SUBSTITUTE,
            'UTF-8',
            $doubleEncode,
        );
    }

    <<__Override>>
    public function toHtml(): string {
        $value = $this->value;
        if ($value is DeferringDisplayableValue) {
            $resolved = $value->resolveDisplayableValue();
            if ($resolved is Htmlable) return $resolved->toHtml();
            $value = $resolved;
        }
        if ($value is Htmlable) return $value->toHtml();
        $text = $value is arraykey ? (string)$value : null;
        $factory = static::$encodeUsingFactory;
        return $factory is null
            ? static::convert($text, true, $this->doubleEncode)
            : $factory($text, $this->doubleEncode);
    }

    <<__Override>>
    public function isEmpty(): bool {
        $value = $this->value;
        return $value is null || $value === '';
    }

    public static function encodeUsing(?HtmlEncoder $factory = null): void {
        static::$encodeUsingFactory = $factory;
    }

    public static function flushState(): void {
        static::$encodeUsingFactory = null;
    }
}
