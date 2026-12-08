namespace Illuminate\Support;

use namespace HH\Lib\Str;
use type Illuminate\Contracts\Support\{Arrayable, Htmlable, Jsonable};

/**
 * Laravel's Illuminate\Support\Js: data as a JavaScript expression safe to
 * embed in HTML. Hack enums are their values, so Laravel's UnitEnum
 * unwrapping is not needed. HHVM has neither JSON_THROW_ON_ERROR nor
 * JSON_INVALID_UTF8_SUBSTITUTE: encoding errors, invalid UTF-8 among them,
 * throw an UnexpectedValueException rather than a JsonException.
 */
final class Js implements Htmlable, \StringishObject {
    // The JavaScript string.
    protected string $js = '';

    // Flags that should be used when encoding to JSON.
    const int REQUIRED_FLAGS = 0 |
        \JSON_HEX_TAG |
        \JSON_HEX_APOS |
        \JSON_HEX_AMP |
        \JSON_HEX_QUOT |
        \JSON_UNESCAPED_UNICODE;

    // Create a new class instance.
    public function __construct(
        mixed $data,
        ?int $flags = 0,
        int $depth = 512,
    ) {
        $this->js = $this->convertDataToJavaScriptExpression(
            $data,
            $flags ?? 0,
            $depth,
        );
    }

    // Create a new JavaScript string from the given data.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function from(
        mixed $data,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $flags = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $depth = 512,
    ): Js {
        return new Js($data, $flags, $depth);
    }

    // Convert the given data to a JavaScript expression.
    protected function convertDataToJavaScriptExpression(
        mixed $data,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $flags = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $depth = 512,
    ): string {
        if ($data is Js) {
            return $data->toHtml();
        }

        if (
            $data is Htmlable &&
            !($data is Arrayable<_, _>) &&
            !($data is Jsonable) &&
            !($data is \JsonSerializable)
        ) {
            $data = $data->toHtml();
        }

        $json = self::encode($data, $flags, $depth);

        if ($data is string) {
            return "'".Str\slice($json, 1, Str\length($json) - 2)."'";
        }

        return $this->convertJsonToJavaScriptExpression($json, $flags);
    }

    // Encode the given data as JSON.
    public static function encode(
        mixed $data,
        int $flags = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $depth = 512,
    ): string {
        if ($data is Jsonable) {
            return $data->toJson($flags | self::REQUIRED_FLAGS);
        }

        if ($data is Arrayable<_, _> && !($data is \JsonSerializable)) {
            $data = $data->toArray();
        }

        return self::jsonEncode($data, $flags | self::REQUIRED_FLAGS, $depth);
    }

    // Convert the given JSON to a JavaScript expression.
    protected function convertJsonToJavaScriptExpression(
        string $json,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $flags = 0,
    ): string {
        if ($json === '[]' || $json === '{}') {
            return $json;
        }

        if (
            Str\starts_with($json, '"') ||
            Str\starts_with($json, '{') ||
            Str\starts_with($json, '[')
        ) {
            $quoted =
                self::jsonEncode($json, $flags | self::REQUIRED_FLAGS, 512);
            return "JSON.parse('".
                Str\slice($quoted, 1, Str\length($quoted) - 2).
                "')";
        }

        return $json;
    }

    private static function jsonEncode(
        mixed $data,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $flags = 0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $depth = 512,
    ): string {
        $error = null;
        $json = \json_encode_with_error($data, inout $error, $flags, $depth);
        if ($error is nonnull) throw new \UnexpectedValueException($error[1]);
        return $json as string;
    }

    // Get the string representation of the data for use in HTML.
    public function toHtml(): string {
        return $this->js;
    }

    // Get the string representation of the data for use in HTML.
    public function __toString(): string {
        return $this->toHtml();
    }
}
