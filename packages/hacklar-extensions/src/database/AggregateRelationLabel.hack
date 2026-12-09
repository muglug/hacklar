namespace Hacklar;

use namespace HH\Lib\C;
use type HackCompat\{Scalar};

use type HH\MemberOf;
use type Illuminate\Database\Eloquent\Builder;

// These keys come from the same declaration as the eager and lazy relation.
type RelationAggregateJoin = shape(
    'table' => string,
    'local' => string,
    'foreign' => string,
    ?'discriminator' => (string, string),
    // A soft-deleting through model's deleted_at column: trashed
    // intermediate rows join nothing, as in Laravel's performJoin().
    ?'deleted_at' => string,
);

// A related query constraint, as Laravel's eager-load closures take one.
type EagerConstraint<TFields, TRelated, TRelatedRelations> = (function(
    Builder<TFields, TRelated, TRelatedRelations>,
): mixed);

final class AggregateRelationLabel<
    TModel,
    TFields,
    TRelated,
    TRelatedRelations,
    TValue,
>
    extends RelatedRelationLabel<TModel, TRelated, TValue>
    implements AggregateRelation<TModel>, ProjectedEagerLoad {
    // The constraints a constrained selection applies to the related query,
    // and the label it was made from, which caches the loaded value.
    private vec<EagerConstraint<TFields, TRelated, TRelatedRelations>>
        $constraints = vec[];
    private ?AggregateRelationLabel<
        TModel,
        TFields,
        TRelated,
        TRelatedRelations,
        TValue,
    > $base = null;

    public function __construct(
        string $name,
        (function(TModel): Awaitable<TValue>) $lazy,
        private (function(
            Executor,
            vec<TModel>,
            ?EagerConstraint<TFields, TRelated, TRelatedRelations>,
        ): Awaitable<vec<TValue>>) $constrainedEager,
        (function(TModel, RelationLabel<TModel, TValue>, TValue): void) $assign,
        (function(mixed): TValue) $decode,
        (function(
            TModel,
            RelationLabel<TModel, TValue>,
        ): vec<TRelated>) $cached,
        private (function(
            Executor,
        ): Builder<TFields, TRelated, TRelatedRelations>) $newQuery,
        private string $parentKey,
        private string $relatedKey,
        private ?RelationAggregateJoin $join = null,
    )[write_props] {
        parent::__construct(
            $name,
            $lazy,
            ($db, $models)[defaults] ==> $constrainedEager($db, $models, null),
            $assign,
            $decode,
            $cached,
        );
    }

    // Laravel's with(['relation' => fn($query) => ...]): an eager load of
    // this relation whose related query the callback narrows. Constraints
    // stack in order; the loaded value is cached under this relation.
    public function constrain(
        EagerConstraint<TFields, TRelated, TRelatedRelations> $constraint,
    ): this {
        $selection = clone $this;
        $selection->base ??= $this;
        $selection->constraints[] = $constraint;
        return $selection;
    }

    public function hasEagerLoadProjection(): bool {
        return $this->base is nonnull;
    }

    <<__Override>>
    public function eagerLoadIdentity(): AggregateRelationLabel<
        TModel,
        TFields,
        TRelated,
        TRelatedRelations,
        TValue,
    > {
        return $this->base ?? $this;
    }

    <<__Override>>
    protected function loadEagerValues(
        Executor $db,
        vec<TModel> $models,
    ): Awaitable<vec<TValue>> {
        $constraints = $this->constraints;
        return ($this->constrainedEager)(
            $db,
            $models,
            C\is_empty($constraints)
                ? null
                : (Builder<TFields, TRelated, TRelatedRelations> $query) ==> {
                    foreach ($constraints as $constraint)
                        $constraint($query);
                },
        );
    }

    // The key column on the model the relation belongs to.
    public function getParentKeyName(): string {
        return $this->parentKey;
    }

    // The key column on the related model.
    public function getRelatedKeyName(): string {
        return $this->relatedKey;
    }

    // A query for the related models, unconstrained by the relation.
    public function newRelatedQuery(
        Executor $db,
    ): Builder<TFields, TRelated, TRelatedRelations> {
        return ($this->newQuery)($db);
    }

    // The pivot or through table, for relations that join one.
    public function getJoin(): ?RelationAggregateJoin {
        return $this->join;
    }

    public function count(
        ?string $alias = null,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope = null,
    ): RelationAggregate<TModel, int> {
        return $this->projection(
            RelationAggregateFunction::Count,
            null,
            $alias,
            $scope,
            $value ==> $value is null ? 0 : Value::integer($value),
        );
    }

    public function exists(
        ?string $alias = null,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope = null,
    ): RelationAggregate<TModel, bool> {
        return $this->projection(
            RelationAggregateFunction::Exists,
            null,
            $alias,
            $scope,
            $value ==> Value::integer($value) !== 0,
        );
    }

    public function min<T as Scalar>(
        MemberOf<TFields, Column<T>> $column,
        ?string $alias = null,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope = null,
    ): RelationAggregate<TModel, ?T> {
        return $this->extreme(
            RelationAggregateFunction::Min,
            $column,
            $alias,
            $scope,
        );
    }

    public function max<T as Scalar>(
        MemberOf<TFields, Column<T>> $column,
        ?string $alias = null,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope = null,
    ): RelationAggregate<TModel, ?T> {
        return $this->extreme(
            RelationAggregateFunction::Max,
            $column,
            $alias,
            $scope,
        );
    }

    public function sum<T as ?num>(
        MemberOf<TFields, Column<T>> $column,
        ?string $alias = null,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope = null,
    ): RelationAggregate<TModel, ?num> {
        return $this->projection(
            RelationAggregateFunction::Sum,
            $column->name(),
            $alias,
            $scope,
            $value ==> $value is null ? null : Value::number($value),
        );
    }

    public function avg<T as ?num>(
        MemberOf<TFields, Column<T>> $column,
        ?string $alias = null,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope = null,
    ): RelationAggregate<TModel, ?float> {
        return $this->projection(
            RelationAggregateFunction::Avg,
            $column->name(),
            $alias,
            $scope,
            $value ==> $value is null ? null : Value::decimalFloat($value),
        );
    }

    private function extreme<T as Scalar>(
        RelationAggregateFunction $function,
        MemberOf<TFields, Column<T>> $column,
        ?string $alias,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope,
    ): RelationAggregate<TModel, ?T> {
        $field = $column->name();
        return $this->projection(
            $function,
            $field,
            $alias,
            $scope,
            $value ==>
                $value is null ? null : $column->read(dict[$field => $value]),
        );
    }

    // Laravel's withSum('relation', 'pivot_table.column'): the sum of a
    // column of the relation's pivot or through table, named by a label
    // of the pivot model's fields. The label value does not carry the
    // pivot model's type, so a column of another table fails in SQL.
    public function pivotSum<T as ?num>(
        Column<T> $column,
        ?string $alias = null,
    ): RelationAggregate<TModel, ?num> {
        return $this->projection(
            RelationAggregateFunction::Sum,
            $column->name(),
            $alias,
            null,
            $value ==> $value is null ? null : Value::number($value),
            true,
        );
    }

    private function projection<T>(
        RelationAggregateFunction $function,
        ?string $field,
        ?string $alias,
        ?(function(
            Builder<TFields, TRelated, TRelatedRelations>,
        ): mixed) $scope,
        (function(mixed): T) $decode,
        bool $fieldOnPivot = false,
    ): RelationAggregate<TModel, T> {
        return new RelationAggregate(
            $alias ??
                RelationAggregate::defaultAlias(
                    $this->name(),
                    $function,
                    $field,
                ),
            ($db, $parentTable) ==> {
                $query = ($this->newQuery)($db);
                if ($scope is nonnull) $query = $query->callScope($scope);
                return $query->relationAggregateSql(
                    $function,
                    $field,
                    $parentTable,
                    $this->parentKey,
                    $this->relatedKey,
                    $this->join,
                    $fieldOnPivot,
                );
            },
            $decode,
        );
    }
}
