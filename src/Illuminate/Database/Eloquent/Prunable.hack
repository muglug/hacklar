namespace Illuminate\Database\Eloquent;

use type HackCompat\Database\EloquentModel;
use type Illuminate\Database\Console\PrunableModel;

/**
 * Laravel's Prunable. prunable() returns the typed query of records to
 * prune. Generated queries hydrate the generated model class rather than
 * the class using this trait, so pruneAll() passes each record to
 * pruneRecord(), which deletes it (force-deleting soft-deletable records);
 * prune() and its pruning() hook apply to the model the trait is used on.
 * Laravel dispatches ModelsPruned through the event helper and reports a
 * failing record to the exception handler; here the optional callback
 * receives the running total after each chunk (PruneCommand dispatches the
 * event from it) and a failing record's exception propagates.
 * pruneRegistration() describes the model for model:prune, which takes a
 * registry of prunable models where Laravel scans app/Models.
 */
trait Prunable<TFields, TModel as EloquentModel, TRelations> {
    abstract public static function isSoftDeletable(): bool;
    abstract public function delete(): Awaitable<?bool>;
    abstract public function forceDelete(): Awaitable<?bool>;

    public function prunable(): Builder<TFields, TModel, TRelations> {
        throw new \LogicException(
            'Please implement the prunable method on your model.',
        );
    }

    public async function pruneAll(
        int $chunkSize = 1000,
        ?(function(int): Awaitable<void>) $pruned = null,
    ): Awaitable<int> {
        $total = new \HH\Lib\Ref(0);
        $query = $this->prunable();
        if (static::isSoftDeletable())
            $query->withoutGlobalScope(nameof SoftDeletingScope);
        await $query->chunkById(
            $chunkSize,
            async ($models, $_) ==> {
                foreach ($models as $model) {
                    await $this->pruneRecord($model);
                    $total->value++;
                }
                if ($pruned is nonnull) await $pruned($total->value);
                return true;
            },
        );
        return $total->value;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function prune(): Awaitable<?bool> {
        await $this->pruning();
        if (static::isSoftDeletable()) return await $this->forceDelete();
        return await $this->delete();
    }

    protected async function pruning(): Awaitable<void> {}

    // Prunes one record of the prunable() query.
    protected async function pruneRecord(TModel $model): Awaitable<void> {
        if ($model::isSoftDeletable()) {
            await $model->forceDelete();
        } else {
            await $model->delete();
        }
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pruneRegistration(): PrunableModel {
        return shape(
            'prune' => (
                int $chunk,
                (function(int): Awaitable<void>) $pruned,
            ) ==> $this->pruneAll($chunk, $pruned),
            'count' => () ==> $this->prunable()->count(),
        );
    }
}
