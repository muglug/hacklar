namespace Illuminate\Database\Eloquent\Casts;

// Laravel's Json helper for the JSON casts, with replaceable encoder and
// decoder callbacks.
final abstract class Json {
    private static ?(function(mixed, int): string) $encoder = null;
    private static ?(function(string, bool): mixed) $decoder = null;

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function encode(mixed $value, int $flags = 0): string {
        $encoder = self::$encoder;
        if ($encoder is nonnull) return $encoder($value, $flags);
        return (string)\json_encode($value, $flags);
    }

    public static function decode(
        ?string $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?bool $associative = true,
    ): mixed {
        if ($value is null) return null;
        $decoder = self::$decoder;
        if ($decoder is nonnull) return $decoder($value, $associative ?? false);
        return \json_decode($value, $associative ?? false);
    }

    public static function encodeUsing(
        ?(function(mixed, int): string) $encoder,
    ): void {
        self::$encoder = $encoder;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function decodeUsing(
        ?(function(string, bool): mixed) $decoder,
    ): void {
        self::$decoder = $decoder;
    }
}
