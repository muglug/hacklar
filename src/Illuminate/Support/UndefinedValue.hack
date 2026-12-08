namespace Illuminate\Support;

// Laravel's UndefinedValue: a marker for a value that was not given. It
// encodes to JSON null.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class UndefinedValue implements \JsonSerializable {
    public static function equalsTo(mixed $value): bool {
        return $value is UndefinedValue || $value is null;
    }

    public function jsonSerialize(): mixed {
        return null;
    }
}
