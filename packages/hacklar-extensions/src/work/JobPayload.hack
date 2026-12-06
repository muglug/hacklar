namespace Hacklar;

use namespace HH\Lib\Vec;
final class InvalidJobPayload extends \RuntimeException {}

final class JobModelMissing extends \RuntimeException {
    public function __construct(public string $model, public mixed $key) {
        parent::__construct('Queued model no longer exists: '.$model);
    }
}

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
            throw new \Hacklar\InvalidJobPayload(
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
            throw new \Hacklar\InvalidJobPayload('Invalid job input JSON');
        return $this->hydrateValue($db, $value);
    }
}

final class JobModel<TModel as nonnull, TKey as nonnull> {
    public function __construct(
        private string $name,
        private (function(TModel): TKey) $key,
        private (function(mixed): TKey) $decodeKey,
        private (function(\Hacklar\Executor, TKey): Awaitable<?TModel>) $load,
    ) {}

    public function asRows<TRow as nonnull>(
        (function(TRow): TKey) $rowKey,
        (function(TModel): TRow) $toRow,
    ): \Hacklar\JobModel<TRow, TKey> {
        return new \Hacklar\JobModel(
            $this->name,
            $rowKey,
            $this->decodeKey,
            async ($db, $key) ==> {
                $model = await ($this->load)($db, $key);
                return $model is null ? null : $toRow($model);
            },
        );
    }

    private function parseKey(mixed $input): TKey {
        try {
            return ($this->decodeKey)($input);
        } catch (\Hacklar\InvalidJobPayload $error) {
            throw $error;
        } catch (\Throwable $error) {
            throw new \Hacklar\InvalidJobPayload(
                'Invalid queued key for '.$this->name,
                0,
                $error is \Exception ? $error : null,
            );
        }
    }

    private async function loadRequired(
        \Hacklar\Executor $db,
        mixed $input,
    ): Awaitable<TModel> {
        $key = $this->parseKey($input);
        $model = await ($this->load)($db, $key);
        if ($model is null)
            throw new \Hacklar\JobModelMissing($this->name, $key);
        return $model;
    }

    public function required(): \Hacklar\JobPayload<TModel> {
        return new \Hacklar\JobPayload(
            $this->key,
            ($db, $input) ==> $this->loadRequired($db, $input),
        );
    }

    public function optional(): \Hacklar\JobPayload<?TModel> {
        return new \Hacklar\JobPayload(
            (?TModel $model) ==> $model is null ? null : ($this->key)($model),
            async ($db, $input) ==> {
                if ($input is null) return null;
                return await $this->loadRequired($db, $input);
            },
        );
    }

    public function many(): \Hacklar\JobPayload<vec<TModel>> {
        return new \Hacklar\JobPayload(
            (vec<TModel> $models) ==> Vec\map($models, $this->key),
            async ($db, $input) ==> {
                if (!($input is vec<_>))
                    throw new \Hacklar\InvalidJobPayload(
                        'Expected a list of queued model keys',
                    );
                $keys = Vec\map($input, $value ==> $this->parseKey($value));
                $models = vec[];
                foreach ($keys as $key) {
                    $model = await ($this->load)($db, $key);
                    if ($model is nonnull) $models[] = $model;
                }
                return $models;
            },
        );
    }
}

final class TypedJob<T as nonnull> {
    public function __construct(
        public string $name,
        public \Hacklar\JobPayload<T> $input,
    ) {}

    public function entry(T $input): \Hacklar\GroupEntry {
        return shape(
            'name' => $this->name,
            'payload' => $this->input->encode($input),
        );
    }

    public function command(
        T $input,
        ?string $connection = null,
        ?string $queue = null,
        int $delay = 0,
    ): \Hacklar\QueuedCommand {
        return new \Hacklar\QueuedCommand(
            shape(
                'name' => $this->name,
                'payload' => $this->input->encode($input),
                'delay' => $delay,
            ),
            $connection,
            $queue,
        );
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Applications can delay typed jobs. */
    public function push(
        \Hacklar\JobQueue $jobs,
        T $input,
        int $delay = 0,
    ): Awaitable<string> {
        return $jobs->push($this->name, $this->input->encode($input), $delay);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Applications can use the delivery ID. */
    public function enqueue(
        \Hacklar\JobQueue $jobs,
        \Hacklar\Executor $db,
        T $input,
        int $at,
    ): Awaitable<string> {
        return
            $jobs->enqueue($db, $this->name, $this->input->encode($input), $at);
    }

    public function dispatchSync(
        \Hacklar\JobQueue $jobs,
        T $input,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        return
            $jobs->dispatchSync($this->name, $this->input->encode($input), $tx);
    }
}
