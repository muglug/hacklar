namespace Illuminate\Database\Query;

use namespace HH\Lib\{C, Vec};
use type HH\EnumClass\Label;
use type Hacklar\{Column, Comparison, Sql};

/**
 * Laravel's JoinClause, typed. Builder::join() and its variants hand the
 * callback a JoinClause<TFields, TJoined>: on() compares a column of the
 * parent query (a TFields label) with one of the joined table (a TJoined
 * label), and where(), whereNull() and whereIn() filter the joined table's
 * columns against bound values. Both sides compile qualified with their
 * table or alias, so self-joins work through from() aliases.
 *
 * Laravel's JoinClause extends the query builder, so a join takes any where
 * clause over string columns; this one takes the typed clauses below, raw
 * SQL through whereRaw(), and nested groups through whereNested().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] JoinLateralClause extends it, as in Laravel. */
class JoinClause<TFields, TJoined> {
    // Each condition, with whether it joins with OR.
    private vec<(bool, Sql)> $conditions = vec[];

    public function __construct(
        public Builder<TFields> $parentQuery,
        public string $type,
        // The joined table reference, with any alias, as the grammar
        // compiles it.
        public Sql $table,
        private Builder<TJoined> $joined,
        // The name that qualifies the joined table's columns.
        private string $joinedName,
    ) {}

    public function on<T>(
        Label<TFields, Column<T>> $first,
        Label<TJoined, Column<T>> $second,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        Comparison $operator = Comparison::EQ,
    ): this {
        return $this->condition(
            false,
            self::compare(
                $this->parentQuery->qualifiedColumn($first),
                $operator,
                $this->joinedColumn($second),
            ),
        );
    }

    public function orOn<T>(
        Label<TFields, Column<T>> $first,
        Label<TJoined, Column<T>> $second,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        Comparison $operator = Comparison::EQ,
    ): this {
        return $this->condition(
            true,
            self::compare(
                $this->parentQuery->qualifiedColumn($first),
                $operator,
                $this->joinedColumn($second),
            ),
        );
    }

    public function where<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        T $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        Comparison $operator = Comparison::EQ,
    ): this {
        return $this->condition(
            false,
            $this->compareValue($column, $operator, $value),
        );
    }

    public function orWhere<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        T $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        Comparison $operator = Comparison::EQ,
    ): this {
        return $this->condition(
            true,
            $this->compareValue($column, $operator, $value),
        );
    }

    public function whereNull<T>(Label<TJoined, Column<T>> $column): this {
        return $this->condition(
            false,
            $this->joinedColumn($column)->then(Sql::raw(' IS NULL')),
        );
    }

    public function orWhereNull<T>(Label<TJoined, Column<T>> $column): this {
        return $this->condition(
            true,
            $this->joinedColumn($column)->then(Sql::raw(' IS NULL')),
        );
    }

    public function whereNotNull<T>(Label<TJoined, Column<T>> $column): this {
        return $this->condition(
            false,
            $this->joinedColumn($column)->then(Sql::raw(' IS NOT NULL')),
        );
    }

    public function orWhereNotNull<T>(Label<TJoined, Column<T>> $column): this {
        return $this->condition(
            true,
            $this->joinedColumn($column)->then(Sql::raw(' IS NOT NULL')),
        );
    }

    // An empty list matches nothing, as Laravel compiles it.
    public function whereIn<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->condition(false, $this->in($column, $values, false));
    }

    public function orWhereIn<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->condition(true, $this->in($column, $values, false));
    }

    // An empty list excludes nothing.
    public function whereNotIn<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->condition(false, $this->in($column, $values, true));
    }

    public function orWhereNotIn<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        vec<T> $values,
    ): this {
        return $this->condition(true, $this->in($column, $values, true));
    }

    public function whereRaw(Sql $sql): this {
        return $this->condition(false, $sql);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function orWhereRaw(Sql $sql): this {
        return $this->condition(true, $sql);
    }

    // Parenthesizes the conditions the callback adds to a fresh clause.
    public function whereNested(
        (function(JoinClause<TFields, TJoined>): mixed) $callback,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $or = false,
    ): this {
        $nested = $this->newQuery();
        $callback($nested);
        $conditions = $nested->getConditions();
        return $conditions is null
            ? $this
            : $this->condition($or, $conditions->parens());
    }

    // A clause over the same tables with no conditions.
    public function newQuery(): JoinClause<TFields, TJoined> {
        return new JoinClause(
            $this->parentQuery,
            $this->type,
            $this->table,
            $this->joined,
            $this->joinedName,
        );
    }

    // The ON conditions joined with AND and OR, or null when there are none.
    public function getConditions(): ?Sql {
        if (C\is_empty($this->conditions)) return null;
        return Sql::join(
            Vec\map_with_key(
                $this->conditions,
                ($index, $condition) ==> $index === 0
                    ? $condition[1]
                    : ($condition[0] ? Sql::raw(' OR ') : Sql::raw(' AND '))
                        ->then($condition[1]),
            ),
            Sql::raw(''),
        );
    }

    private function joinedColumn<T>(Label<TJoined, Column<T>> $column): Sql {
        return $this->joined->qualifiedColumn($column, $this->joinedName);
    }

    private function compareValue<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        Comparison $operator,
        T $value,
    ): Sql {
        $field = $this->joinedColumn($column);
        if ($value is null && $operator === Comparison::EQ)
            return $field->then(Sql::raw(' IS NULL'));
        if ($value is null && $operator === Comparison::NE)
            return $field->then(Sql::raw(' IS NOT NULL'));
        return self::compare($field, $operator, Sql::value($value));
    }

    private function in<T as \HackCompat\Scalar>(
        Label<TJoined, Column<T>> $column,
        vec<T> $values,
        bool $not,
    ): Sql {
        if (C\is_empty($values))
            return $not ? Sql::raw('1 = 1') : Sql::raw('0 = 1');
        return $this->joinedColumn($column)
            ->then($not ? Sql::raw(' NOT IN ') : Sql::raw(' IN '))
            ->then(
                Sql::join(
                    Vec\map($values, $value ==> Sql::value($value)),
                    Sql::raw(', '),
                )->parens(),
            );
    }

    private function condition(bool $or, Sql $clause): this {
        $this->conditions[] = tuple($or, $clause);
        return $this;
    }

    private static function compare(
        Sql $left,
        Comparison $operator,
        Sql $right,
    ): Sql {
        switch ($operator) {
            case Comparison::EQ:
                $sql = Sql::raw(' = ');
                break;
            case Comparison::NE:
                $sql = Sql::raw(' <> ');
                break;
            case Comparison::GT:
                $sql = Sql::raw(' > ');
                break;
            case Comparison::LT:
                $sql = Sql::raw(' < ');
                break;
            case Comparison::GTE:
                $sql = Sql::raw(' >= ');
                break;
            case Comparison::LTE:
                $sql = Sql::raw(' <= ');
                break;
        }
        return $left->then($sql)->then($right);
    }
}
