namespace HackCompat\Support;

use namespace HH\Lib\C;

// PHP's truthiness of a value, as an if () condition reads it: null,
// false, 0, 0.0, '', '0' and empty containers are false.
function truthy(mixed $value): bool {
    if ($value is null) return false;
    if ($value is bool) return $value;
    if ($value is int) return $value !== 0;
    if ($value is float) return $value !== 0.0;
    if ($value is string) return $value !== '' && $value !== '0';
    if ($value is Container<_>) return !C\is_empty($value);
    return true;
}
