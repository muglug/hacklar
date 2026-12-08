namespace HackCompat\View;

/**
 * PHP's string conversion of a view value, as Laravel's (string) casts do
 * in attribute bags: null and false are empty, true is "1", numbers and
 * stringish objects convert, and other values are rejected.
 */
function string_value(mixed $value): string {
    if ($value is string) return $value;
    if ($value is null || $value === false) return '';
    if ($value === true) return '1';
    if ($value is int || $value is float) return (string)$value;
    if ($value is \StringishObject) return $value->__toString();
    throw new \InvalidArgumentException(
        'View value of type '.
        \gettype($value).
        ' cannot be converted to a string.',
    );
}
