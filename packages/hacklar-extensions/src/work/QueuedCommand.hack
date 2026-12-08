namespace Hacklar;

use namespace HH\Lib\{C, Vec};

/**
 * A queued bus command: a registered job name and its payload, with
 * Laravel's Queueable connection, queue, delay and chain and Batchable's
 * batch ID. A command with a batch or chain is queued as the envelope job
 * JOB, whose payload is the serialized command; JobQueue unwraps it, runs
 * the job, and then records the batch outcome and dispatches the next job
 * in the chain, as Laravel's CallQueuedHandler does. The envelope also
 * carries the command's through() middleware, its message group and its
 * deduplication ID (the deduplicator's result, computed when it is
 * queued).
 */
final class QueuedCommand {
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Bus\Batchable;

    // The envelope job name for commands that carry a batch or a chain.
    const string JOB = 'bus.queued';

    // The deduplication ID the envelope carries: the deduplicator's
    // result for the payload and queue, computed when the command is first
    // serialized.
    public ?string $deduplicationId = null;

    public function __construct(
        public \Hacklar\QueueEntry $entry,
        ?string $connection = null,
        ?string $queue = null,
    ) {
        $this->connection = $connection;
        $this->queue = $queue;
        $delay = $entry['delay'] ?? null;
        if ($delay is nonnull && $delay > 0) $this->delay = $delay;
    }

    // Whether the command carries a batch or chain and needs the envelope.
    public function needsEnvelope(): bool {
        return $this->batchId is nonnull ||
            !C\is_empty($this->chained) ||
            !C\is_empty($this->chainCatchCallbacks ?? vec[]) ||
            !C\is_empty($this->middleware) ||
            $this->messageGroup is nonnull ||
            $this->deduplicator is nonnull ||
            $this->deduplicationId is nonnull;
    }

    // The deduplication ID for SQS FIFO queues: the stored one, or the
    // deduplicator's result for the payload and queue.
    public function deduplicationId(): ?string {
        $deduplicator = $this->deduplicator;
        if ($this->deduplicationId is null && $deduplicator is nonnull)
            $this->deduplicationId =
                $deduplicator($this->entry['payload'], $this->queue);
        return $this->deduplicationId;
    }

    // The entry to queue: the job itself, or the envelope that carries it.
    public function toQueueEntry(): \Hacklar\QueueEntry {
        $entry = $this->needsEnvelope()
            ? shape('name' => self::JOB, 'payload' => $this->serialize())
            : shape(
                'name' => $this->entry['name'],
                'payload' => $this->entry['payload'],
            );
        $delay = $this->delay;
        if ($delay is nonnull && $delay > 0) $entry['delay'] = $delay;
        return $entry;
    }

    // The command as JSON, as Laravel serializes a chained job. Payloads
    // may be binary, so the payload is base64-encoded.
    public function serialize(): string {
        $fields = dict[
            'name' => $this->entry['name'],
            'payload' => \base64_encode($this->entry['payload']),
        ];
        if ($this->connection is nonnull)
            $fields['connection'] = $this->connection;
        if ($this->queue is nonnull) $fields['queue'] = $this->queue;
        if ($this->delay is nonnull) $fields['delay'] = $this->delay;
        if ($this->batchId is nonnull) $fields['batchId'] = $this->batchId;
        if (!C\is_empty($this->chained)) $fields['chained'] = $this->chained;
        if ($this->chainConnection is nonnull)
            $fields['chainConnection'] = $this->chainConnection;
        if ($this->chainQueue is nonnull)
            $fields['chainQueue'] = $this->chainQueue;
        if ($this->chainCatchCallbacks is nonnull)
            $fields['chainCatchCallbacks'] = $this->chainCatchCallbacks;
        if (!C\is_empty($this->middleware))
            $fields['middleware'] =
                \HackCompat\Queue\QueuedMiddleware::encode($this->middleware);
        if ($this->messageGroup is nonnull)
            $fields['messageGroup'] = $this->messageGroup;
        $deduplicationId = $this->deduplicationId();
        if ($deduplicationId is nonnull)
            $fields['deduplicationId'] = $deduplicationId;
        return self::encodeJson($fields);
    }

    // The command a serialized command describes.
    public static function unserialize(string $serialized): QueuedCommand {
        $fields = self::stringKeyed(self::decodeJson($serialized));
        $name = $fields['name'] ?? null;
        $encoded = $fields['payload'] ?? null;
        if (!($encoded is string))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued command',
            );
        $payload = \base64_decode($encoded, true);
        if (!($name is string) || !($payload is string))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued command',
            );
        $command = new QueuedCommand(
            shape('name' => $name, 'payload' => $payload),
            self::optionalString($fields['connection'] ?? null),
            self::optionalString($fields['queue'] ?? null),
        );
        $delay = $fields['delay'] ?? null;
        $command->delay = $delay is int ? $delay : null;
        $command->batchId = self::optionalString($fields['batchId'] ?? null);
        $command->chained = self::strings($fields['chained'] ?? vec[]);
        $command->chainConnection =
            self::optionalString($fields['chainConnection'] ?? null);
        $command->chainQueue =
            self::optionalString($fields['chainQueue'] ?? null);
        $catch = $fields['chainCatchCallbacks'] ?? null;
        $command->chainCatchCallbacks =
            $catch is null ? null : self::strings($catch);
        $middleware = $fields['middleware'] ?? null;
        if ($middleware is nonnull)
            $command->middleware =
                \HackCompat\Queue\QueuedMiddleware::decode($middleware);
        $command->messageGroup =
            self::optionalString($fields['messageGroup'] ?? null);
        $command->deduplicationId =
            self::optionalString($fields['deduplicationId'] ?? null);
        return $command;
    }

    // The command a queued job runs: the envelope's, or the job itself.
    public static function fromQueueEntry(
        string $name,
        string $payload,
    ): QueuedCommand {
        return $name === self::JOB
            ? self::unserialize($payload)
            : new QueuedCommand(shape('name' => $name, 'payload' => $payload));
    }

    // JSON-encodes a queued value.
    public static function encodeJson(mixed $value): string {
        $error = null;
        $json = \json_encode_with_error(
            $value,
            inout $error,
            \JSON_UNESCAPED_SLASHES | \JSON_PRESERVE_ZERO_FRACTION,
        );
        if ($error is nonnull || !($json is string))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Cannot encode queued data',
            );
        return $json;
    }

    // Decodes queued JSON into dicts and vecs.
    public static function decodeJson(string $json): mixed {
        $error = null;
        $value = \json_decode_with_error(
            $json,
            inout $error,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        );
        if ($error is nonnull)
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued data',
            );
        return $value;
    }

    // A decoded JSON object as a dict; an empty object may arrive as [].
    public static function stringKeyed(mixed $value): dict<string, mixed> {
        if ($value is null) return dict[];
        if ($value is vec<_> && C\is_empty($value)) return dict[];
        if (!($value is dict<_, _>))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued data',
            );
        $fields = dict[];
        foreach ($value as $key => $field)
            $fields[(string)$key] = $field;
        return $fields;
    }

    private static function optionalString(mixed $value): ?string {
        return $value is string ? $value : null;
    }

    private static function strings(mixed $value): vec<string> {
        if (!($value is vec<_>))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed queued data',
            );
        return Vec\map($value, $item ==> {
            if (!($item is string))
                throw new \Illuminate\Queue\InvalidPayloadException(
                    'Malformed queued data',
                );
            return $item;
        });
    }
}
