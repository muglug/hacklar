namespace Illuminate\Http;

use namespace HH\Lib\{C, Regex, Str};
use type Illuminate\Contracts\Support\{Arrayable, Jsonable};

// Laravel's JsonResponse over Symfony's. The data is kept encoded, and
// getData() decodes it into Hack arrays, as Hack has no stdClass property
// access. Null data encodes as an empty object, as Symfony's ArrayObject
// default does.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's JsonResponse can be extended. */
class JsonResponse extends Response {
    // Symfony's default: JSON_HEX_TAG | JSON_HEX_APOS | JSON_HEX_AMP |
    // JSON_HEX_QUOT.
    const int DEFAULT_ENCODING_OPTIONS = 15;

    const keyset<string> RESERVED_CALLBACK_WORDS = keyset[
        'break',
        'do',
        'instanceof',
        'typeof',
        'case',
        'else',
        'new',
        'var',
        'catch',
        'finally',
        'return',
        'void',
        'continue',
        'for',
        'switch',
        'while',
        'debugger',
        'function',
        'this',
        'with',
        'default',
        'if',
        'throw',
        'delete',
        'in',
        'try',
        'class',
        'enum',
        'extends',
        'super',
        'const',
        'export',
        'import',
        'implements',
        'let',
        'private',
        'public',
        'yield',
        'interface',
        'package',
        'protected',
        'static',
        'null',
        'true',
        'false',
    ];

    protected string $data = '{}';
    protected ?string $callback = null;
    protected int $encodingOptions;

    public function __construct(
        mixed $data = null,
        int $status = 200,
        dict<string, string> $headers = dict[],
        int $options = 0,
        bool $json = false,
    ) {
        $this->encodingOptions = $options;
        parent::__construct('', $status, $headers);
        if ($json) {
            if (!($data is string)) {
                throw new \TypeError(
                    'JsonResponse::__construct(): Argument #1 ($data) must be a string when $json is true.',
                );
            }
            $this->setJson($data);
        } else if ($data is null) {
            $this->original = null;
            $this->setJson('{}');
        } else {
            $this->setData($data);
        }
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public static function fromJsonString(
        ?string $data = null,
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): JsonResponse {
        return new JsonResponse($data, $status, $headers, 0, true);
    }

    // Sets the JSONP callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withCallback(?string $callback = null): this {
        return $this->setCallback($callback);
    }

    // Symfony's setCallback: each dotted part must be a JavaScript
    // identifier, optionally indexed, and not a reserved word.
    public function setCallback(?string $callback): this {
        if ($callback is nonnull) {
            foreach (Str\split($callback, '.') as $part) {
                if (
                    !Regex\matches(
                        $part,
                        re'/^[$_\p{L}][$_\p{L}\p{Mn}\p{Mc}\p{Nd}\p{Pc}\x{200C}\x{200D}]*(?:\[(?:"(?:\\\\.|[^"\\\\])*"|\'(?:\\\\.|[^\'\\\\])*\'|\d+)\])*?$/u',
                    ) ||
                    C\contains_key(self::RESERVED_CALLBACK_WORDS, $part)
                ) {
                    throw new \InvalidArgumentException(
                        'The callback name is not valid.',
                    );
                }
            }
        }
        $this->callback = $callback;
        return $this->update();
    }

    // Sets already-encoded JSON as the data.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setJson(string $json): this {
        $this->data = $json;
        return $this->update();
    }

    // The decoded data, with JSON objects as dicts.
    public function getData(): mixed {
        return \json_decode($this->data, true, 512, \JSON_FB_HACK_ARRAYS);
    }

    // Encodes the data with the encoding options. Encoding errors throw,
    // except recursion, INF/NAN and unsupported types when
    // JSON_PARTIAL_OUTPUT_ON_ERROR is set.
    public function setData(mixed $data = dict[]): this {
        $this->original = $data;
        if ($data is Jsonable) {
            $this->data = $data->toJson($this->encodingOptions);
            return $this->update();
        }
        $value = $data is \JsonSerializable
            ? $data->jsonSerialize()
            : ($data is Arrayable<_, _> ? $data->toArray() : $data);
        $error = null;
        $encoded = \json_encode_with_error(
            $value,
            inout $error,
            $this->encodingOptions,
        );
        if ($error is nonnull && !$this->hasValidJson($error[0])) {
            throw new \InvalidArgumentException($error[1]);
        }
        if (!($encoded is string)) {
            throw new \InvalidArgumentException(
                $error is nonnull ? $error[1] : 'Malformed JSON',
            );
        }
        $this->data = $encoded;
        return $this->update();
    }

    protected function hasValidJson(int $jsonError): bool {
        if ($jsonError === \JSON_ERROR_NONE) return true;
        return $this->hasEncodingOption(\JSON_PARTIAL_OUTPUT_ON_ERROR) &&
            C\contains(
                vec[
                    \JSON_ERROR_RECURSION,
                    \JSON_ERROR_INF_OR_NAN,
                    \JSON_ERROR_UNSUPPORTED_TYPE,
                ],
                $jsonError,
            );
    }

    public function getEncodingOptions(): int {
        return $this->encodingOptions;
    }

    // Re-encodes the current data with the new options.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setEncodingOptions(int $options): this {
        $this->encodingOptions = $options;
        return $this->setData($this->getData());
    }

    public function hasEncodingOption(int $option): bool {
        return ($this->encodingOptions & $option) !== 0;
    }

    // Symfony's update: the content and content type for the data and any
    // JSONP callback.
    protected function update(): this {
        $callback = $this->callback;
        $type = null;
        foreach ($this->headers as $name => $value) {
            if (Str\lowercase($name) === 'content-type') $type = $value;
        }
        if ($callback is nonnull) {
            $this->header('Content-Type', 'text/javascript');
            $this->body = '/**/'.$callback.'('.$this->data.');';
            return $this;
        }
        if ($type is null || $type === 'text/javascript') {
            $this->header('Content-Type', 'application/json');
        }
        $this->body = $this->data;
        return $this;
    }
}
