namespace Illuminate\Database\Eloquent;

use type HackCompat\Database\EloquentModel;
use type Illuminate\Database\Console\PrunableModel;

/**
 * Laravel's MassPrunable: deletes the prunable() records in limited bulk
 * deletes without loading them, so no model events run. The optional
 * callback receives the running total after each chunk, where Laravel
 * dispatches ModelsPruned.
 */
trait MassPrunable<TFields, TModel as EloquentModel, TRelations> {
    abstract public static function isSoftDeletable(): bool;

    public function prunable(): Builder<TFields, TModel, TRelations> {
        throw new \LogicException(
            'Please implement the prunable method on your model.',
        );
    }

    public async function pruneAll(
        int $chunkSize = 1000,
        ?(function(int): Awaitable<void>) $pruned = null,
    ): Awaitable<int> {
        $query = $this->prunable();
        if (static::isSoftDeletable())
            $query->withoutGlobalScope(nameof SoftDeletingScope);
        if ($query->getLimit() is null) $query->limit($chunkSize);
        $total = 0;
        do {
            $count = await $query->clone()->forceDelete();
            $total += $count;
            if ($count > 0 && $pruned is nonnull) await $pruned($total);
        } while ($count > 0);
        return $total;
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
