namespace Illuminate\Queue;

use type Illuminate\Contracts\Database\ModelIdentifier;

/**
 * Laravel's SerializesAndRestoresModelIdentifiers: models and collections
 * of models stored as ModelIdentifiers in a queued payload and reloaded
 * when the job runs.
 *
 * Hack-forced differences:
 * - Laravel finds the model class from the identifier's class name and
 *   builds its query by reflection. Here the caller passes the model's
 *   generated jobModel(), which carries the typed key decoding and the
 *   restoration query (the generated newQueryForRestoration()), so
 *   restoreModel() and restoreCollection() return the typed model.
 * - The connection named in the identifier is resolved through Model's
 *   connection resolver.
 * - Collections restore as vecs; wrap them with the model's
 *   newCollection().
 */
trait SerializesAndRestoresModelIdentifiers {
    // The value as it is stored in a payload: models and Eloquent
    // collections become ModelIdentifiers, other values stay as they are.
    protected function getSerializedPropertyValue(
        mixed $value,
        bool $withRelations = true,
    ): mixed {
        if ($value is \Illuminate\Database\Eloquent\Collection<_>) {
            $first = $value->first();
            return (
                new ModelIdentifier(
                    $first is null ? null : \get_class($first),
                    $value->getQueueableIds(),
                    $withRelations ? $value->getQueueableRelations() : vec[],
                    $value->getQueueableConnection(),
                )
            )->useCollectionClass(\get_class($value));
        }
        if ($value is \Illuminate\Contracts\Queue\QueueableEntity)
            return new ModelIdentifier(
                \get_class($value),
                $value->getQueueableId(),
                $withRelations ? $value->getQueueableRelations() : vec[],
                $value->getQueueableConnection(),
            );
        return $value;
    }

    // The stored value restored: a ModelIdentifier is reloaded as the
    // model, or a vec of models for a collection, through the model's
    // jobModel().
    protected async function getRestoredPropertyValue<
        TModel as nonnull,
        TKey as nonnull,
    >(mixed $value, \Hacklar\JobModel<TModel, TKey> $model): Awaitable<mixed> {
        if (!($value is ModelIdentifier)) return $value;
        if ($value->id is vec<_>) {
            return await $this->restoreCollection($value, $model);
        }
        return await $this->restoreModel($value, $model);
    }

    // The identified models, in the identifier's order, without the ones
    // that no longer exist.
    protected function restoreCollection<TModel as nonnull, TKey as nonnull>(
        ModelIdentifier $value,
        \Hacklar\JobModel<TModel, TKey> $model,
    ): Awaitable<vec<TModel>> {
        $ids = $value->id;
        return $model->restoreMany(
            self::restorationConnection($value),
            $ids is vec<_> ? $ids : vec[$ids],
            $value->relations,
        );
    }

    // The identified model with its relations reloaded; throws
    // Hacklar\JobModelMissing when it no longer exists.
    public function restoreModel<TModel as nonnull, TKey as nonnull>(
        ModelIdentifier $value,
        \Hacklar\JobModel<TModel, TKey> $model,
    ): Awaitable<TModel> {
        return $model->restore(
            self::restorationConnection($value),
            $value->id,
            $value->relations,
        );
    }

    // The query that reloads the identified models: the model's query
    // without global scopes, constrained to the keys. Override it to
    // change how models are restored, as in Laravel. The generated
    // jobModel() uses the model's typed newQueryForRestoration() instead.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getQueryForModelRestoration<
        TFields,
        TInsert,
        TUpdate,
        TModel,
        TRelations,
    >(
        \Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        > $model,
        \Illuminate\Database\Eloquent\RestorationKeys<\HackCompat\Scalar> $ids,
    ): \Illuminate\Database\Eloquent\Builder<TFields, TModel, TRelations> {
        $query = $model->newQueryWithoutScopes();
        $key = $model->getKeyName();
        return $ids is vec<_>
            ? $query->whereRaw(\Hacklar\Sql::inList($key, $ids))
            : $query->whereRaw(
                \Hacklar\Sql::compare($key, \Hacklar\Comparison::EQ, $ids),
            );
    }

    private static function restorationConnection(
        ModelIdentifier $value,
    ): \Hacklar\Executor {
        return \Illuminate\Database\Eloquent\Model::resolveConnection(
            $value->connection,
        );
    }
}
