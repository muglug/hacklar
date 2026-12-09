namespace Hacklar;

use namespace HH\Lib\{C, Dict, Keyset, Regex, Vec};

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
        } catch (\Illuminate\Queue\InvalidPayloadException $error) {
            throw $error;
        } catch (\Throwable $error) {
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Invalid queued key for '.$this->name,
                null,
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
            throw new \Illuminate\Queue\InvalidPayloadException(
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
                throw new \Illuminate\Queue\InvalidPayloadException(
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
        return await $this->restore($db, $value, $relations);
    }

    // The model with the queued key, with the relation paths reloaded;
    // Illuminate\Queue\SerializesAndRestoresModelIdentifiers restores
    // ModelIdentifiers through this.
    public async function restore(
        \Hacklar\Executor $db,
        mixed $id,
        vec<string> $relations = vec[],
    ): Awaitable<TModel> {
        $key = $this->parseKey($id);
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

    // The model's queued identifier: its key, with the loaded relation
    // paths when there are any and $withRelations is true.
    public function encode(TModel $model, bool $withRelations = true): mixed {
        return $this->encodeIdentifier(
            'id',
            ($this->key)($model),
            vec[$model],
            $withRelations,
        );
    }

    // The model a queued identifier names, with its relations reloaded.
    // Throws Hacklar\JobModelMissing when it no longer exists.
    public function decode(
        \Hacklar\Executor $db,
        mixed $input,
    ): Awaitable<TModel> {
        return $this->loadRequired($db, $input);
    }

    // The queued identifier of a list of models: their keys, with the
    // relation paths loaded on all of them.
    public function encodeMany(
        vec<TModel> $models,
        bool $withRelations = true,
    ): mixed {
        return $this->encodeIdentifier(
            'ids',
            Vec\map($models, $this->key),
            $models,
            $withRelations,
        );
    }

    // The models a queued list identifier names, in key order and without
    // the missing ones.
    public function decodeMany(
        \Hacklar\Executor $db,
        mixed $input,
    ): Awaitable<vec<TModel>> {
        return $this->loadCollection($db, $input);
    }

    private async function loadCollection(
        \Hacklar\Executor $db,
        mixed $input,
    ): Awaitable<vec<TModel>> {
        list($values, $relations) = $this->decodeIdentifier('ids', $input);
        if (!($values is vec<_>))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Expected a list of queued model keys',
            );
        return await $this->restoreMany($db, $values, $relations);
    }

    // The models with the queued keys, in key order and without the missing
    // ones, with the relation paths reloaded.
    public async function restoreMany(
        \Hacklar\Executor $db,
        vec<mixed> $values,
        vec<string> $relations = vec[],
    ): Awaitable<vec<TModel>> {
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
