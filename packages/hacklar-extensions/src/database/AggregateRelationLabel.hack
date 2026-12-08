namespace Hacklar;

use type HackCompat\{Scalar};

use type HH\MemberOf;
use type Illuminate\Database\Eloquent\Builder;

// These keys come from the same declaration as the eager and lazy relation.
type RelationAggregateJoin = shape(
    'table' => string,
    'local' => string,
    'foreign' => string,
    ?'discriminator' => (string, string),
);

final class AggregateRelationLabel<TModel, TFields, TRelated, TValue>
    extends RelatedRelationLabel<TModel, TRelated, TValue>
    implements AggregateRelation<TModel> {
    public function __construct(
        string $name,
        (function(TModel): Awaitable<TValue>) $lazy,
        (function(Executor, vec<TModel>): Awaitable<vec<TValue>>) $eager,
        (function(TModel, RelationLabel<TModel, TValue>, TValue): void) $assign,
        (function(mixed): TValue) $decode,
        (function(
            TModel,
            RelationLabel<TModel, TValue>,
        ): vec<TRelated>) $cached,
        private (function(Executor): Builder<TFields, TRelated>) $newQuery,
        private string $parentKey,
        private string $relatedKey,
        private ?RelationAggregateJoin $join = null,
    )[write_props] {
        parent::__construct($name, $lazy, $eager, $assign, $decode, $cached);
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
    public function newRelatedQuery(Executor $db): Builder<TFields, TRelated> {
        return ($this->newQuery)($db);
    }

    // The pivot or through table, for relations that join one.
    public function getJoin(): ?RelationAggregateJoin {
        return $this->join;
    }

    public function count(
        ?string $alias = null,
        ?(function(Builder<TFields, TRelated>): mixed) $scope = null,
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
        ?(function(Builder<TFields, TRelated>): mixed) $scope = null,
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
        ?(function(Builder<TFields, TRelated>): mixed) $scope = null,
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
        ?(function(Builder<TFields, TRelated>): mixed) $scope = null,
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
        ?(function(Builder<TFields, TRelated>): mixed) $scope = null,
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
        ?(function(Builder<TFields, TRelated>): mixed) $scope = null,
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
        ?(function(Builder<TFields, TRelated>): mixed) $scope,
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

    private function projection<T>(
        RelationAggregateFunction $function,
        ?string $field,
        ?string $alias,
        ?(function(Builder<TFields, TRelated>): mixed) $scope,
        (function(mixed): T) $decode,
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
                );
            },
            $decode,
        );
    }
}
