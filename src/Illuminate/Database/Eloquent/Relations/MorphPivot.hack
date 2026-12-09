namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\Str;
use type Hacklar\{Comparison, Sql};

abstract class MorphPivot<TFields, TInsert, TUpdate, TModel, TRelations>
    extends Pivot<TFields, TInsert, TUpdate, TModel, TRelations> {
    // The pivot column holding the morph type.
    protected string $morphType = '';
    // The morph alias stored in that column.
    protected string $morphClass = '';

    <<__Override>>
    protected function getDeleteQuery(): Sql {
        return Sql::allOf(vec[
            parent::getDeleteQuery(),
            Sql::compare($this->morphType, Comparison::EQ, $this->morphClass),
        ]);
    }

    public function getMorphType(): string {
        return $this->morphType;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setMorphType(string $morphType): this {
        $this->morphType = $morphType;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setMorphClass(string $morphClass): this {
        $this->morphClass = $morphClass;
        return $this;
    }

    <<__Override>>
    public function getQueueableId(): mixed {
        $id = parent::getQueueableId();
        if (
            $this->morphType === '' ||
            \HH\Lib\C\count($this->getPersistenceKeyColumns()) === 1 ||
            !($id is string)
        )
            return $id;
        return Str\format('%s:%s:%s', $id, $this->morphType, $this->morphClass);
    }
}
