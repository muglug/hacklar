namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\Vec;
use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, Sql};

/**
 * A relation to models reached through an intermediate table.
 *
 * Laravel joins the intermediate model's table and keeps that model as the
 * relation's parent. Models here have no untyped instance for the
 * intermediate row, so the relation names the intermediate table and
 * constrains the related query with a key subquery over it, as
 * BelongsToMany does over its pivot table. getParent() and getFarParent()
 * both return the declaring model; getThroughTable() names the
 * intermediate table. The keys keep Laravel's names: the first key is the
 * intermediate column holding the far parent's local key, the second key
 * is the related column holding the intermediate table's second local key.
 */
abstract class HasOneOrManyThrough<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as arraykey,
    TResult,
> extends Relation<TFields, TModel, TParent, TQuery, TResult> {
    use Concerns\InteractsWithDictionary;

    public function __construct(
        TQuery $query,
        TParent $farParent,
        protected string $throughTable,
        protected string $firstKey,
        protected Column<TKey> $secondKey,
        protected string $localKey,
        protected string $secondLocalKey,
        protected (function(): ?arraykey) $farParentKey,
        bool $constrain = true,
    ) {
        parent::__construct($query, $farParent);
        if ($constrain) $this->addConstraints();
    }

    public function addConstraints(): void {
        $this->query->whereRaw($this->throughKeys($this->getParentKey()));
    }

    // The related column in the intermediate keys reached from the parent.
    private function throughKeys(?arraykey $parentKey): Sql {
        return Sql::column($this->relatedTable(), $this->secondKey->name())
            ->then(Sql::raw(' IN (SELECT '))
            ->then(Sql::identifier($this->secondLocalKey))
            ->then(Sql::raw(' FROM '))
            ->then(Sql::identifier($this->throughTable))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::compare($this->firstKey, Comparison::EQ, $parentKey))
            ->then(Sql::raw(' AND '))
            ->then(Sql::compare($this->firstKey, Comparison::NE, null))
            ->then(Sql::raw(')'));
    }

    // The far parent's local key value.
    public function getParentKey(): ?arraykey {
        return ($this->farParentKey)();
    }

    public function getFarParent(): TParent {
        return $this->parent;
    }

    public function getThroughTable(): string {
        return $this->throughTable;
    }

    /**
     * Laravel's intermediate model may soft delete; an intermediate table
     * has no model scope here, so it never does.
     */
    public function throughParentSoftDeletes(): bool {
        return false;
    }

    // The intermediate column the related rows point at.
    <<__Override>>
    public function getQualifiedParentKeyName(): string {
        return $this->throughTable.'.'.$this->secondLocalKey;
    }

    public function getQualifiedFarKeyName(): string {
        return $this->getQualifiedForeignKeyName();
    }

    public function getFirstKeyName(): string {
        return $this->firstKey;
    }

    public function getQualifiedFirstKeyName(): string {
        return $this->throughTable.'.'.$this->firstKey;
    }

    public function getForeignKeyName(): string {
        return $this->secondKey->name();
    }

    public function getQualifiedForeignKeyName(): string {
        return $this->relatedTable().'.'.$this->secondKey->name();
    }

    public function getLocalKeyName(): string {
        return $this->localKey;
    }

    public function getQualifiedLocalKeyName(): string {
        $parent = $this->parent;
        invariant(
            $parent is Model<_, _, _, _>,
            'Expected a parent Eloquent model',
        );
        return $parent->getTable().'.'.$this->localKey;
    }

    public function getSecondLocalKeyName(): string {
        return $this->secondLocalKey;
    }

    // The primary keys of the related models.
    public async function allRelatedIds(): Awaitable<vec<mixed>> {
        return Vec\map(
            await $this->get(),
            $model ==> {
                invariant(
                    $model is Model<_, _, _, _>,
                    'Expected a related Eloquent model',
                );
                return $model->getKey();
            },
        );
    }

    // The related models grouped by the dictionary key of their second key.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function buildDictionary(
        vec<TModel> $results,
    ): dict<arraykey, vec<TModel>> {
        $dictionary = dict[];
        $name = $this->secondKey->name();
        foreach ($results as $result) {
            invariant(
                $result is Model<_, _, _, _>,
                'Expected a related Eloquent model',
            );
            $key = $this->getDictionaryKey(
                $result->getAttributes()[$name] ?? null,
            );
            $dictionary[$key] ??= vec[];
            $dictionary[$key][] = $result;
        }
        return $dictionary;
    }

    protected function relatedTable(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable();
    }
}
