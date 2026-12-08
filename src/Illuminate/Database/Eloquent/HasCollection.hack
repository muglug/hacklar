namespace Illuminate\Database\Eloquent;

use type HackCompat\Database\EloquentModel;
use type Illuminate\Database\Eloquent\Attributes\CollectedBy;

/**
 * Laravel's HasCollection. Laravel constructs the class named by the
 * CollectedBy attribute; here bin/models reads the model's "collection"
 * option, emits the attribute and overrides newCollection() with the typed
 * class, so the attribute is only reported by
 * resolveCollectionFromAttribute().
 */
trait HasCollection<TModel as EloquentModel> {
    public function newCollection(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<TModel> $models = vec[],
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        return new \Illuminate\Database\Eloquent\Collection($models);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveCollectionFromAttribute(): ?string {
        $reflection = new \ReflectionClass(static::class);
        while ($reflection is \ReflectionClass) {
            $attribute = $reflection->getAttributeClass(CollectedBy::class);
            if ($attribute is nonnull) return $attribute->collectionClass;
            $reflection = $reflection->getParentClass();
        }
        return null;
    }
}
