namespace Hacklar;

use namespace HH\Lib\{C, Dict, Keyset, Regex, Vec};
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
        private ?(function(
            \Hacklar\Executor,
            vec<TKey>,
        ): Awaitable<vec<TModel>>) $loadMany = null,
        private ?(function(TModel): vec<string>) $getRelations = null,
        private ?(function(
            \Hacklar\Executor,
            vec<TModel>,
            vec<string>,
        ): Awaitable<void>) $restoreRelations = null,
    ) {}

    public function asRows<TRow as nonnull>(
        (function(TRow): TKey) $rowKey,
        (function(TModel): TRow) $toRow,
    ): \Hacklar\JobModel<TRow, TKey> {
        $loadMany = $this->loadMany;
        return new \Hacklar\JobModel(
            $this->name,
            $rowKey,
            $this->decodeKey,
            async ($db, $key) ==> {
                $model = await ($this->load)($db, $key);
                return $model is null ? null : $toRow($model);
            },
            $loadMany is null
                ? null
                : async (\Hacklar\Executor $db, vec<TKey> $keys) ==>
                    Vec\map(await $loadMany($db, $keys), $toRow),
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

    private function encodeIdentifier(
        string $keyField,
        mixed $value,
        vec<TModel> $models,
        bool $withRelations,
    ): mixed {
        $getRelations = $this->getRelations;
        $first = C\first($models);
        if (!$withRelations || $getRelations is null || $first is null)
            return $value;

        $paths = keyset($getRelations($first));
        foreach (Vec\drop($models, 1) as $model) {
            $paths = Keyset\intersect($paths, $getRelations($model));
            if (C\is_empty($paths)) return $value;
        }
        return C\is_empty($paths)
            ? $value
            : dict[$keyField => $value, 'relations' => vec($paths)];
    }

    private function decodeIdentifier(
        string $keyField,
        mixed $input,
    ): (mixed, vec<string>) {
        if ($this->loadMany is null || !($input is dict<_, _>))
            return tuple($input, vec[]);

        $relations = $input['relations'] ?? null;
        if (
            C\count($input) !== 2 ||
            !C\contains_key($input, $keyField) ||
            !($relations is vec<_>)
        )
            throw new \Hacklar\InvalidJobPayload(
                'Invalid queued model identifier',
            );

        $paths = keyset[];
        foreach ($relations as $path) {
            if (
                !($path is string) ||
                !Regex\matches(
                    $path,
                    re'/^[a-zA-Z_][a-zA-Z_0-9]*(?:\.[a-zA-Z_][a-zA-Z_0-9]*)*$/D',
                )
            )
                throw new \Hacklar\InvalidJobPayload(
                    'Invalid queued model relation path',
                );
            $paths[] = $path;
        }
        return tuple($input[$keyField], vec($paths));
    }

    private async function loadRequired(
        \Hacklar\Executor $db,
        mixed $input,
    ): Awaitable<TModel> {
        list($value, $relations) = $this->decodeIdentifier('id', $input);
        $key = $this->parseKey($value);
        $model = await ($this->load)($db, $key);
        if ($model is null)
            throw new \Hacklar\JobModelMissing($this->name, $key);
        await $this->loadRelations($db, vec[$model], $relations);
        return $model;
    }

    private async function loadRelations(
        \Hacklar\Executor $db,
        vec<TModel> $models,
        vec<string> $relations,
    ): Awaitable<void> {
        $restore = $this->restoreRelations;
        if (
            $restore is nonnull &&
            !C\is_empty($models) &&
            !C\is_empty($relations)
        )
            await $restore($db, $models, $relations);
    }

    public function required(
        bool $withRelations = true,
    ): \Hacklar\JobPayload<TModel> {
        return new \Hacklar\JobPayload(
            (TModel $model) ==> $this->encodeIdentifier(
                'id',
                ($this->key)($model),
                vec[$model],
                $withRelations,
            ),
            ($db, $input) ==> $this->loadRequired($db, $input),
        );
    }

    public function optional(
        bool $withRelations = true,
    ): \Hacklar\JobPayload<?TModel> {
        return new \Hacklar\JobPayload(
            (?TModel $model) ==> $model is null
                ? null
                : $this->encodeIdentifier(
                    'id',
                    ($this->key)($model),
                    vec[$model],
                    $withRelations,
                ),
            async ($db, $input) ==> {
                if ($input is null) return null;
                return await $this->loadRequired($db, $input);
            },
        );
    }

    public function many(
        bool $withRelations = true,
    ): \Hacklar\JobPayload<vec<TModel>> {
        return new \Hacklar\JobPayload(
            (vec<TModel> $models) ==> $this->encodeIdentifier(
                'ids',
                Vec\map($models, $this->key),
                $models,
                $withRelations,
            ),
            ($db, $input) ==> $this->loadCollection($db, $input),
        );
    }

    private async function loadCollection(
        \Hacklar\Executor $db,
        mixed $input,
    ): Awaitable<vec<TModel>> {
        list($values, $relations) = $this->decodeIdentifier('ids', $input);
        if (!($values is vec<_>))
            throw new \Hacklar\InvalidJobPayload(
                'Expected a list of queued model keys',
            );
        $keys = Vec\map($values, $value ==> $this->parseKey($value));
        if (C\is_empty($keys)) return vec[];

        $loadMany = $this->loadMany;
        if ($loadMany is null) {
            $models = vec[];
            foreach ($keys as $key) {
                $model = await ($this->load)($db, $key);
                if ($model is nonnull) $models[] = $model;
            }
            return $models;
        }

        // Generated keys are scalars or fixed tuples of scalars.
        $uniqueKeys =
            Dict\pull($keys, $key ==> $key, $key ==> \serialize($key));
        $rows = await $loadMany($db, vec($uniqueKeys));
        $byKey = Dict\pull(
            $rows,
            $model ==> $model,
            $model ==> \serialize(($this->key)($model)),
        );
        $models = vec[];
        foreach ($keys as $key) {
            $model = $byKey[\serialize($key)] ?? null;
            if ($model is nonnull) $models[] = $model;
        }
        await $this->loadRelations($db, $models, $relations);
        return $models;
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
