namespace Illuminate\Foundation\Http\Concerns;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Support\Arr;
use type Illuminate\Database\Eloquent\Builder;

/**
 * Laravel's InteractsWithModels: models looked up by the keys the request
 * input holds.
 *
 * Hack-forced differences:
 * - Laravel takes the model class (or guesses it from the input key with
 *   guessModelClass()) and calls its static query(). A Hack class cannot
 *   be found or built from its name, and a generated model's query needs
 *   its connection, so each method takes the model's query instead, and
 *   guessModelClass() is left out.
 * - The callback that constrains the query returns the builder, as the
 *   typed whereNested() needs; it runs in a nested where group, as
 *   Laravel's where($callback) does.
 * - Only scalar identifiers are used: list and dict input values are
 *   skipped, as Laravel skips arrays.
 * - The lookups are async, as queries are.
 */
trait InteractsWithModels {
    require implements \HackCompat\Support\InteractsWithData;

    // Retrieve the model identified by the given input.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function model<TFields, TModel, TRelations>(
        string $key,
        Builder<TFields, TModel, TRelations> $query,
        ?(function(
            Builder<TFields, TModel, TRelations>,
        ): \Illuminate\Database\Query\Builder<TFields>) $callback = null,
    ): Awaitable<?TModel> {
        $id = $this->modelIdentifier($key);
        if ($id is null) return null;
        return await $this->newModelQuery($key, $query, $callback)
            ->whereKey($id)
            ->first();
    }

    // Retrieve the model identified by the given input or throw a
    // ModelNotFoundException.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function modelOrFail<TFields, TModel, TRelations>(
        string $key,
        Builder<TFields, TModel, TRelations> $query,
        ?(function(
            Builder<TFields, TModel, TRelations>,
        ): \Illuminate\Database\Query\Builder<TFields>) $callback = null,
    ): Awaitable<TModel> {
        return await $this->newModelQuery($key, $query, $callback)
            ->whereKey($this->modelIdentifier($key))
            ->firstOrFail();
    }

    // Retrieve the models identified by the given input.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function models<TFields, TModel, TRelations>(
        string $key,
        Builder<TFields, TModel, TRelations> $query,
        ?(function(
            Builder<TFields, TModel, TRelations>,
        ): \Illuminate\Database\Query\Builder<TFields>) $callback = null,
    ): Awaitable<vec<TModel>> {
        $ids = $this->modelIdentifiers($key);
        if (C\is_empty($ids)) return vec[];
        return await $this->newModelQuery($key, $query, $callback)
            ->whereNested($group ==> {
                foreach ($ids as $id)
                    $group->orWhereKey($id);
                return $group;
            })
            ->get();
    }

    // Get the single model identifier from the given input.
    protected function modelIdentifier(string $key): ?arraykey {
        $id = Arr::get($this->all(), $key);
        return $this->isNotFilled($key) || !($id is arraykey) ? null : $id;
    }

    // Get the model identifiers from the given input.
    protected function modelIdentifiers(string $key): vec<arraykey> {
        return Vec\filter_nulls(
            Vec\map($this->array($key), $id ==> $id is arraykey ? $id : null),
        );
    }

    // Create a model query for the given input key: the given query,
    // constrained by the callback in a nested where group.
    protected function newModelQuery<TFields, TModel, TRelations>(
        string $key,
        Builder<TFields, TModel, TRelations> $query,
        ?(function(
            Builder<TFields, TModel, TRelations>,
        ): \Illuminate\Database\Query\Builder<TFields>) $callback = null,
    ): Builder<TFields, TModel, TRelations> {
        return $callback is null ? $query : $query->whereNested($callback);
    }
}
