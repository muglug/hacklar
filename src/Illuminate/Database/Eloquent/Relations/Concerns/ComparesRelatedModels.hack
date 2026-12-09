namespace Illuminate\Database\Eloquent\Relations\Concerns;

use type Illuminate\Database\Eloquent\Model;

/**
 * Laravel's is() accepts any model or null. Here the candidate is typed as
 * the relation's related model, so a model of another class does not
 * typecheck; the table and connection checks still apply to subclasses.
 */
trait ComparesRelatedModels<TModel> {
    abstract public function getParentKey(): mixed;
    abstract public function getRelated(): TModel;

    // The key on a candidate model that the parent key must match.
    abstract protected function getRelatedKeyFrom(TModel $model): mixed;

    public function is(?TModel $model): bool {
        if ($model is null) return false;
        $match = $this->compareKeys(
            $this->getParentKey(),
            $this->getRelatedKeyFrom($model),
        );
        if (!$match) return false;
        $related = $this->getRelated();
        if (
            !($related is Model<_, _, _, _, _>) ||
            !($model is Model<_, _, _, _, _>)
        )
            return true;
        return $related->getTable() === $model->getTable() &&
            $related->getConnectionName() === $model->getConnectionName();
    }

    public function isNot(?TModel $model): bool {
        return !$this->is($model);
    }

    // As in Laravel, empty keys never match and integer keys compare as
    // integers.
    protected function compareKeys(mixed $parentKey, mixed $relatedKey): bool {
        if (
            $parentKey is null ||
            $relatedKey is null ||
            $parentKey === '' ||
            $relatedKey === '' ||
            $parentKey === 0 ||
            $relatedKey === 0
        )
            return false;
        if ($parentKey is int || $relatedKey is int) {
            return \HH\Lib\Str\to_int((string)$parentKey) ===
                \HH\Lib\Str\to_int((string)$relatedKey);
        }
        return $parentKey === $relatedKey;
    }
}
