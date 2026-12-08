namespace Illuminate\Support;

use namespace HH\Lib\{C, Math, Str};

/**
 * Laravel's Illuminate\Support\Number. HHVM ships the intl extension
 * (ICU), so the locale-aware methods use NumberFormatter as Laravel's
 * do. Macroable is not ported. Where Laravel returns false (parse,
 * parseInt, parseFloat) these return null; NumberFormatter's format
 * returns a string in HHVM, so the formatting methods return string.
 * ensureIntlExtensionIsInstalled() takes the calling method's name
 * instead of reading it from debug_backtrace(). HHVM's == does not equate
 * an int with the equal float (10 == 10.0 is false), so PHP's loose
 * number comparisons are (float) casts compared with ===.
 */
final class Number {
    // The current default locale.
    private static string $locale = 'en';

    // The current default currency.
    private static string $currency = 'USD';

    // Format the given number according to the current locale.
    public static function format(
        num $number,
        ?int $precision = null,
        ?int $maxPrecision = null,
        ?string $locale = null,
    ): string {
        self::ensureIntlExtensionIsInstalled(__FUNCTION__);

        $formatter = new \NumberFormatter(
            $locale ?? self::$locale,
            \NumberFormatter::DECIMAL,
        );

        if ($maxPrecision is nonnull) {
            $formatter->setAttribute(
                \NumberFormatter::MAX_FRACTION_DIGITS,
                $maxPrecision,
            );
        } else if ($precision is nonnull) {
            $formatter->setAttribute(
                \NumberFormatter::FRACTION_DIGITS,
                $precision,
            );
        }

        return $formatter->format(
            self::withoutNegativeZero($number, $n ==> $formatter->format($n)),
        );
    }

    // Parse the given string according to the specified format type.
    public static function parse(
        string $string,
        ?int $type = \NumberFormatter::TYPE_DOUBLE,
        ?string $locale = null,
    ): ?num {
        self::ensureIntlExtensionIsInstalled(__FUNCTION__);

        $formatter = new \NumberFormatter(
            $locale ?? self::$locale,
            \NumberFormatter::DECIMAL,
        );

        $parsed =
            $formatter->parse($string, $type ?? \NumberFormatter::TYPE_DEFAULT);

        return $parsed is num ? $parsed : null;
    }

    // Parse a string into an integer according to the specified locale.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function parseInt(
        string $string,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $locale = null,
    ): ?int {
        $parsed = self::parse($string, \NumberFormatter::TYPE_INT64, $locale);

        return $parsed is int ? $parsed : null;
    }

    // Parse a string into a float according to the specified locale.
    public static function parseFloat(
        string $string,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $locale = null,
    ): ?float {
        $parsed = self::parse($string, \NumberFormatter::TYPE_DOUBLE, $locale);

        return $parsed is float ? $parsed : null;
    }

    // Spell out the given number in the given locale.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function spell(
        num $number,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $locale = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $after = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $until = null,
    ): string {
        self::ensureIntlExtensionIsInstalled(__FUNCTION__);

        if ($after is nonnull && $number <= $after) {
            return self::format($number, null, null, $locale);
        }

        if ($until is nonnull && $number >= $until) {
            return self::format($number, null, null, $locale);
        }

        $formatter = new \NumberFormatter(
            $locale ?? self::$locale,
            \NumberFormatter::SPELLOUT,
        );

        return $formatter->format($number);
    }

    // Convert the given number to ordinal form.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function ordinal(
        num $number,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $locale = null,
    ): string {
        self::ensureIntlExtensionIsInstalled(__FUNCTION__);

        $formatter = new \NumberFormatter(
            $locale ?? self::$locale,
            \NumberFormatter::ORDINAL,
        );

        return $formatter->format($number);
    }

    // Spell out the given number in the given locale in ordinal form.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function spellOrdinal(
        num $number,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $locale = null,
    ): string {
        self::ensureIntlExtensionIsInstalled(__FUNCTION__);

        $formatter = new \NumberFormatter(
            $locale ?? self::$locale,
            \NumberFormatter::SPELLOUT,
        );

        $formatter->setTextAttribute(
            \NumberFormatter::DEFAULT_RULESET,
            '%spellout-ordinal',
        );

        return $formatter->format($number);
    }

    // Convert the given number to its percentage equivalent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function percentage(
        num $number,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $precision = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $maxPrecision = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $locale = null,
    ): string {
        self::ensureIntlExtensionIsInstalled(__FUNCTION__);

        $formatter = new \NumberFormatter(
            $locale ?? self::$locale,
            \NumberFormatter::PERCENT,
        );

        if ($maxPrecision is nonnull) {
            $formatter->setAttribute(
                \NumberFormatter::MAX_FRACTION_DIGITS,
                $maxPrecision,
            );
        } else {
            $formatter->setAttribute(
                \NumberFormatter::FRACTION_DIGITS,
                $precision,
            );
        }

        return $formatter->format(
            self::withoutNegativeZero(
                $number / 100,
                $n ==> $formatter->format($n),
            ),
        );
    }

    // Convert the given number to its currency equivalent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function currency(
        num $number,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $in = '',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $locale = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $precision = null,
    ): string {
        self::ensureIntlExtensionIsInstalled(__FUNCTION__);

        $formatter = new \NumberFormatter(
            $locale ?? self::$locale,
            \NumberFormatter::CURRENCY,
        );

        if ($precision is nonnull) {
            $formatter->setAttribute(
                \NumberFormatter::FRACTION_DIGITS,
                $precision,
            );
        }

        $currency = $in !== '' ? $in : self::$currency;

        return $formatter->formatCurrency(
            (float)self::withoutNegativeZero(
                $number,
                $n ==> $formatter->formatCurrency((float)$n, $currency),
            ),
            $currency,
        );
    }

    // Convert the given number to its file size equivalent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function fileSize(
        num $bytes,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $precision = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $maxPrecision = null,
    ): string {
        if (!\is_finite((float)$bytes)) {
            return self::format($bytes, $precision, $maxPrecision).' B';
        }

        $units = vec['B', 'KB', 'MB', 'GB', 'TB', 'PB', 'EB', 'ZB', 'YB'];

        $unitCount = C\count($units);

        for (
            $i = 0;
            (Math\abs($bytes) / 1024) > 0.9 && ($i < $unitCount - 1);
            $i++
        ) {
            $bytes /= 1024;
        }

        return self::format($bytes, $precision, $maxPrecision).' '.$units[$i];
    }

    // Convert the number to its human-readable equivalent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function abbreviate(
        num $number,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $precision = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $maxPrecision = null,
    ): string {
        return self::forHumans($number, $precision, $maxPrecision, true);
    }

    // Convert the number to its human-readable equivalent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function forHumans(
        num $number,
        int $precision = 0,
        ?int $maxPrecision = null,
        bool $abbreviate = false,
    ): string {
        return self::summarize(
            $number,
            $precision,
            $maxPrecision,
            $abbreviate
                ? dict[
                    3 => 'K',
                    6 => 'M',
                    9 => 'B',
                    12 => 'T',
                    15 => 'Q',
                ]
                : dict[
                    3 => ' thousand',
                    6 => ' million',
                    9 => ' billion',
                    12 => ' trillion',
                    15 => ' quadrillion',
                ],
        );
    }

    // Convert the number to its human-readable equivalent.
    // Without units, the abbreviations (K, M, B, T, Q) are used.
    protected static function summarize(
        num $number,
        int $precision = 0,
        ?int $maxPrecision = null,
        dict<int, string> $units = dict[],
    ): string {
        if (!\is_finite((float)$number)) {
            return self::format($number, $precision, $maxPrecision);
        }
        if (C\is_empty($units)) {
            $units = dict[3 => 'K', 6 => 'M', 9 => 'B', 12 => 'T', 15 => 'Q'];
        }

        if ((float)$number === 0.0) {
            return $precision > 0
                ? self::format(0, $precision, $maxPrecision)
                : '0';
        }

        if ($number < 0) {
            $summary = self::summarize(
                Math\abs($number),
                $precision,
                $maxPrecision,
                $units,
            );

            // Avoid a spurious "-0" when the magnitude rounds down to zero at
            // the given precision...
            return $summary ===
                self::summarize(0, $precision, $maxPrecision, $units)
                ? $summary
                : '-'.$summary;
        }

        if ($number >= 1e15) {
            return self::summarize(
                $number / 1e15,
                $precision,
                $maxPrecision,
                $units,
            ).
                C\lastx($units);
        }

        $numberExponent = (int)Math\floor(\log10((float)$number));
        $displayExponent =
            Math\maxva(0, $numberExponent - ($numberExponent % 3));
        $number /= 10 ** $displayExponent;

        $formatted = self::format($number, $precision, $maxPrecision);

        if (
            (self::parseFloat($formatted) ?? 0.0) >= 1000 &&
            C\contains_key($units, $displayExponent + 3)
        ) {
            $number /= 1000;
            $displayExponent += 3;
            $formatted = self::format($number, $precision, $maxPrecision);
        }

        return Str\trim($formatted.($units[$displayExponent] ?? ''));
    }

    // Clamp the given number between the given minimum and maximum.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function clamp(num $number, num $min, num $max): num {
        return Math\minva(Math\maxva($number, $min), $max);
    }

    // Split the given number into pairs of min/max values.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function pairs(
        num $to,
        num $by,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        num $start = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        num $offset = 1,
    ): vec<(num, num)> {
        if ((float)$by === 0.0) {
            throw new \InvalidArgumentException(
                'The $by argument must not be zero.',
            );
        }

        $by = Math\abs($by);

        $output = vec[];

        for ($lower = $start; $lower < $to; $lower += $by) {
            $upper = $lower + $by - $offset;

            if ($upper > $to) {
                $upper = $to;
            }

            $output[] = tuple($lower, $upper);
        }

        if (
            $output !== vec[] &&
            (float)$lower === (float)$to &&
            C\lastx($output)[1] < $to
        ) {
            $output[] = tuple($lower, $to);
        }

        return $output;
    }

    // Remove any trailing zero digits after the decimal point of the given
    // number.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function trim(num $number): num {
        if ($number is float && !\is_finite($number)) {
            return $number;
        }

        $encoded = \json_encode($number);
        $trimmed = $encoded is string ? \json_decode($encoded) : null;

        return $trimmed is num ? $trimmed : $number;
    }

    // Execute the given callback using the given locale.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function withLocale<T>(
        string $locale,
        (function(): T) $callback,
    ): T {
        $previousLocale = self::$locale;

        self::useLocale($locale);

        try {
            return $callback();
        } finally {
            self::useLocale($previousLocale);
        }
    }

    // Execute the given callback using the given currency.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function withCurrency<T>(
        string $currency,
        (function(): T) $callback,
    ): T {
        $previousCurrency = self::$currency;

        self::useCurrency($currency);

        try {
            return $callback();
        } finally {
            self::useCurrency($previousCurrency);
        }
    }

    // Set the default locale.
    public static function useLocale(string $locale): void {
        self::$locale = $locale;
    }

    // Set the default currency.
    public static function useCurrency(string $currency): void {
        self::$currency = $currency;
    }

    // Get the default locale.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function defaultLocale(): string {
        return self::$locale;
    }

    // Get the default currency.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function defaultCurrency(): string {
        return self::$currency;
    }

    // Ensure the "intl" PHP extension is installed.
    protected static function ensureIntlExtensionIsInstalled(
        string $method,
    ): void {
        if (!\extension_loaded('intl')) {
            throw new \RuntimeException(
                'The "intl" PHP extension is required to use the ['.
                $method.
                '] method.',
            );
        }
    }

    // Replace a negative number that would be formatted as zero with zero,
    // avoiding a "-0" result.
    protected static function withoutNegativeZero(
        num $number,
        (function(num): string) $format,
    ): num {
        if ((float)$number === 0.0) {
            return 0;
        }

        return $number < 0 && $format(Math\abs($number)) === $format(0)
            ? 0
            : $number;
    }
}
