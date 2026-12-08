namespace Hacklar;

use namespace HH\Lib\{C, Dict, Keyset, Regex, Vec};

final class JobPayload<T> {
    public function __construct(
        private (function(T): mixed) $encoder,
        private (function(\Hacklar\Executor, mixed): Awaitable<T>) $decoder,
    ) {}

    public function encodeValue(T $input): mixed {
        return ($this->encoder)($input);
    }

    public function hydrateValue(
        \Hacklar\Executor $db,
        mixed $input,
    ): Awaitable<T> {
        return ($this->decoder)($db, $input);
    }

    public function encode(T $input): string {
        $error = null;
        $json = \json_encode_with_error(
            $this->encodeValue($input),
            inout $error,
            \JSON_PRESERVE_ZERO_FRACTION,
        );
        if ($error is nonnull || !($json is string))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Cannot encode job input as JSON',
            );
        return $json;
    }

    public function hydrate(
        \Hacklar\Executor $db,
        string $payload,
    ): Awaitable<T> {
        $error = null;
        $value = \json_decode_with_error(
            $payload,
            inout $error,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        );
        if ($error is nonnull)
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Invalid job input JSON',
            );
        return $this->hydrateValue($db, $value);
    }
}
