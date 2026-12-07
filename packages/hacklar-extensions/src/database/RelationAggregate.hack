namespace Hacklar;

use namespace HH\Lib\{Regex, Str};

/* HAKANA_IGNORE[InterfaceSingleImplementor] A common type lets count and existence accept labels with different related models. */
interface AggregateRelation<TModel> {
    public function count(): RelationAggregate<TModel, int>;
    public function exists(): RelationAggregate<TModel, bool>;
}

enum RelationAggregateFunction: string {
    Count = 'count';
    Exists = 'exists';
    Min = 'min';
    Max = 'max';
    Sum = 'sum';
    Avg = 'avg';
}

type RelationAggregateValues =
    dict<string, shape('raw' => mixed, 'value' => mixed)>;

final class RelationAggregate<TModel, +TValue> {
    public function __construct(
        private string $alias,
        private (function(Executor, string): Sql) $query,
        private (function(mixed): TValue) $decode,
    )[write_props] {}

    public static function defaultAlias(
        string $relation,
        RelationAggregateFunction $function,
        ?string $field,
    )[]: string {
        $name =
            Str\lowercase(Regex\replace($relation, re'/(.)(?=[A-Z])/u', '$1_'));
        return $name.'_'.$function.($field is null ? '' : '_'.$field);
    }

    public function alias()[]: string {
        return $this->alias;
    }

    public function toSql(Executor $db, string $parentTable): Sql {
        return ($this->query)($db, $parentTable)
            ->then(Sql::raw(' AS '))
            ->then(Sql::identifier($this->alias));
    }

    // The correlated subquery without its alias, for relation existence
    // conditions.
    public function subquery(Executor $db, string $parentTable): Sql {
        return ($this->query)($db, $parentTable);
    }

    public function read(mixed $raw): TValue {
        return ($this->decode)($raw);
    }
}
