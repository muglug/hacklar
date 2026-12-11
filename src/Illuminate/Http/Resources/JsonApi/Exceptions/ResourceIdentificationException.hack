namespace Illuminate\Http\Resources\JsonApi\Exceptions;

use namespace HH\Lib\Str;

// Thrown when a JSON:API resource object's id or type cannot be resolved.
final class ResourceIdentificationException extends \RuntimeException {
    // The resource's id could not be resolved.
    public static function attemptingToDetermineIdFor(mixed $resource): this {
        return new self(Str\format(
            'Unable to resolve resource object ID for [%s].',
            self::typeOf($resource),
        ));
    }

    // The resource's type could not be resolved.
    public static function attemptingToDetermineTypeFor(mixed $resource): this {
        return new self(Str\format(
            'Unable to resolve resource object type for [%s].',
            self::typeOf($resource),
        ));
    }

    private static function typeOf(mixed $resource): string {
        if (\is_object($resource)) return \get_class($resource);
        $type = \gettype($resource);
        return (string)$type;
    }
}
