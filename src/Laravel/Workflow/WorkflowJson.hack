namespace Laravel\Workflow;

use namespace HH\Lib\C;
abstract final class WorkflowJson {
    public static function decode(string $body): mixed {
        $error = null;
        // HHVM's top-level scalar fallback accepts non-JSON inputs like NULL,
        // +1 and an empty string. Parse one array element with the strict lexer.
        $wrapper = \json_decode_with_error(
            '['.$body.']',
            inout $error,
            true,
            513,
            \JSON_FB_HACK_ARRAYS,
        );
        if (
            $error is nonnull ||
            !($wrapper is vec<_>) ||
            C\count($wrapper) !== 1
        )
            throw new \InvalidArgumentException(
                'Expected exactly one JSON value',
            );
        return C\firstx($wrapper);
    }
}
