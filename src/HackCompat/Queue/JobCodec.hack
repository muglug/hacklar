namespace HackCompat\Queue;

use namespace HH\Lib\C;
use type Illuminate\Queue\InvalidPayloadException;

/**
 * A queued job's codec: its job name and the typed encoding of its data.
 * bin/job-codecs generates one for each Codable job class (the class's
 * jobCodec()); the queue pushes and runs the job through it, so the job
 * needs no hand-written serialization. The payload is Laravel's queued
 * command data, {"commandName": ..., "command": ...}, with the job's
 * typed JSON as the command, so the queue's envelope carries it in data.
 * A ShouldBeEncrypted job's command is sealed with the application key
 * (Hacklar\QueuedDelivery), as Laravel encrypts the serialized command,
 * and an unsealed command is rejected for it.
 */
final class JobCodec<T> {
    public function __construct(
        public string $name,
        private (function(T): mixed) $encode,
        private (function(JobDecoder, mixed): Awaitable<T>) $decode,
        private bool $encrypted = false,
        private ?class<mixed> $class = null,
    ) {}

    // The job's data as a JSON-able value.
    public function encodeData(T $job): mixed {
        return ($this->encode)($job);
    }

    // The job rebuilt from its data, restoring models on the connection.
    public function decodeData(
        \Hacklar\Executor $db,
        mixed $data,
    ): Awaitable<T> {
        return ($this->decode)(new JobDecoder($db), $data);
    }

    // The queued payload of the job.
    public function payload(T $job): string {
        $command = $this->encodeData($job);
        if ($this->encrypted)
            $command = $this->delivery()
                ->seal(\Hacklar\QueuedCommand::encodeJson($command));
        return \Hacklar\QueuedCommand::encodeJson(dict[
            'commandName' => $this->commandName(),
            'command' => $command,
        ]);
    }

    // The job a queued payload describes. Throws InvalidPayloadException
    // when the payload is malformed or its data has the wrong types, and
    // Hacklar\JobModelMissing when a queued model no longer exists.
    public function decode(
        \Hacklar\Executor $db,
        string $payload,
    ): Awaitable<T> {
        $fields = \Hacklar\QueuedCommand::decodeJson($payload);
        if (
            !($fields is dict<_, _>) ||
            ($fields['commandName'] ?? null) !== $this->commandName() ||
            !C\contains_key($fields, 'command')
        )
            throw new InvalidPayloadException(
                'Malformed queued job ['.$this->name.']',
            );
        $command = $fields['command'];
        if ($this->encrypted) {
            if (!($command is string))
                throw new InvalidPayloadException(
                    'Unencrypted queued job ['.$this->name.']',
                );
            $opened = $this->delivery()->open($command);
            if ($opened['legacy'])
                throw new InvalidPayloadException(
                    'Unencrypted queued job ['.$this->name.']',
                );
            $command = \Hacklar\QueuedCommand::decodeJson($opened['payload']);
        }
        return $this->decodeData($db, $command);
    }

    // The class the job is, for its display name and queue attributes.
    public function commandName(): string {
        $class = $this->class;
        return $class is null ? $this->name : \HH\class_to_classname($class);
    }

    // The job options the job class's queue attributes declare.
    public function options(): \Hacklar\JobOptions {
        $class = $this->class;
        return $class is null
            ? shape()
            : \Hacklar\JobQueue::queueAttributeOptions($class);
    }

    public function entry(T $job): \Hacklar\QueueEntry {
        return shape('name' => $this->name, 'payload' => $this->payload($job));
    }

    // The bus command that pushes the job.
    public function command(
        T $job,
        ?string $connection = null,
        ?string $queue = null,
        ?int $delay = null,
    ): \Hacklar\QueuedCommand {
        $entry = $this->entry($job);
        if ($delay is nonnull && $delay > 0) $entry['delay'] = $delay;
        return new \Hacklar\QueuedCommand($entry, $connection, $queue);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Applications can delay typed jobs. */
    public function push(
        \Hacklar\JobQueue $jobs,
        T $job,
        int $delay = 0,
    ): Awaitable<string> {
        return $jobs->push($this->name, $this->payload($job), $delay);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Applications can use the delivery ID. */
    public function enqueue(
        \Hacklar\JobQueue $jobs,
        \Hacklar\Executor $db,
        T $job,
        int $at,
    ): Awaitable<string> {
        return $jobs->enqueue($db, $this->name, $this->payload($job), $at);
    }

    public function dispatchSync(
        \Hacklar\JobQueue $jobs,
        T $job,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        return $jobs->dispatchSync($this->name, $this->payload($job), $tx);
    }

    // A nullable value's encoding, for generated codecs.
    public static function encodeNullable<Tv>(
        ?Tv $value,
        (function(Tv): mixed) $encode,
    ): mixed {
        return $value is null ? null : $encode($value);
    }

    // The queue envelope's data for a payload: a codec payload's JSON
    // object, so the envelope holds the typed JSON as Laravel's holds its
    // command data, or the payload string itself.
    public static function envelopeData(string $payload): mixed {
        if (!\HH\Lib\Str\starts_with($payload, '{"commandName":'))
            return $payload;
        try {
            $decoded = \Hacklar\QueuedCommand::decodeJson($payload);
        } catch (InvalidPayloadException $_) {
            return $payload;
        }
        return $decoded is dict<_, _> &&
            C\count($decoded) === 2 &&
            ($decoded['commandName'] ?? null) is string &&
            C\contains_key($decoded, 'command')
            ? $decoded
            : $payload;
    }

    private function delivery(): \Hacklar\QueuedDelivery {
        return new \Hacklar\QueuedDelivery(
            $this->name,
            () ==> {
                $container = \Illuminate\Container\Container::getInstance();
                return $container->bound<\Illuminate\Encryption\Encrypter>()
                    ? $container->get<\Illuminate\Encryption\Encrypter>()
                    : \Hacklar\EncryptionConfig::configured();
            },
        );
    }
}
