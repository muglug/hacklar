namespace Illuminate\Database\Eloquent;

class JsonEncodingException extends \RuntimeException {
    // Takes the model's class and key, since Model is invariant in its type
    // parameters.
    public static function forModel(
        string $class,
        mixed $key,
        string $message,
    ): JsonEncodingException {
        return new JsonEncodingException(
            'Error encoding model ['.
            $class.
            '] with ID ['.
            self::display($key).
            '] to JSON: '.
            $message,
        );
    }

    public static function forAttribute(
        string $model,
        string $key,
        string $message,
    ): JsonEncodingException {
        return new JsonEncodingException(
            'Unable to encode attribute ['.
            $key.
            '] for model ['.
            $model.
            '] to JSON: '.
            $message.
            '.',
        );
    }

    // Takes the resource's class and its model's class and key, as the
    // resource's value is typed by the resource.
    public static function forResource(
        string $resource,
        string $model,
        mixed $key,
        string $message,
    ): JsonEncodingException {
        return new JsonEncodingException(
            'Error encoding resource ['.
            $resource.
            '] with model ['.
            $model.
            '] with ID ['.
            self::display($key).
            '] to JSON: '.
            $message,
        );
    }

    private static function display(mixed $key): string {
        return $key is arraykey || $key is num ? (string)$key : '';
    }
}
