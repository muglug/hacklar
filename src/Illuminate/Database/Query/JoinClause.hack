namespace Illuminate\Database\Query;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Sql;

/**
 * Laravel's JoinClause. Laravel's extends the query builder so a join can
 * take any where clause; here a join holds its type, table, optional alias
 * and typed conditions: on() compares two column fragments, where()
 * compares a column with a bound value, and orOn()/orWhere() join with OR.
 * The grammar compiles it with compileJoins().
 */
final class JoinClause {
    // Each condition, with whether it joins with OR.
    private vec<(bool, Sql)> $conditions = vec[];

    public function __construct(
        public string $type,
        public string $table,
        public ?string $alias = null,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function on(
        Sql $first,
        Sql $second,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return
            $this->condition(false, self::compare($first, $operator, $second));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function orOn(
        Sql $first,
        Sql $second,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return
            $this->condition(true, self::compare($first, $operator, $second));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function where(
        Sql $column,
        \HackCompat\Scalar $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            false,
            self::compare($column, $operator, Sql::value($value)),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function orWhere(
        Sql $column,
        \HackCompat\Scalar $value,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this {
        return $this->condition(
            true,
            self::compare($column, $operator, Sql::value($value)),
        );
    }

    private function condition(bool $or, Sql $clause): this {
        $this->conditions[] = tuple($or, $clause);
        return $this;
    }

    private static function compare(
        Sql $left,
        \Hacklar\Comparison $operator,
        Sql $right,
    ): Sql {
        switch ($operator) {
            case \Hacklar\Comparison::EQ:
                $sql = Sql::raw(' = ');
                break;
            case \Hacklar\Comparison::NE:
                $sql = Sql::raw(' <> ');
                break;
            case \Hacklar\Comparison::GT:
                $sql = Sql::raw(' > ');
                break;
            case \Hacklar\Comparison::LT:
                $sql = Sql::raw(' < ');
                break;
            case \Hacklar\Comparison::GTE:
                $sql = Sql::raw(' >= ');
                break;
            case \Hacklar\Comparison::LTE:
                $sql = Sql::raw(' <= ');
                break;
        }
        return $left->then($sql)->then($right);
    }

    // "<TYPE> JOIN table [AS alias] ON conditions".
    public function toSql(): Sql {
        switch ($this->type) {
            case 'inner':
                $keyword = Sql::raw('INNER JOIN ');
                break;
            case 'left':
                $keyword = Sql::raw('LEFT JOIN ');
                break;
            case 'right':
                $keyword = Sql::raw('RIGHT JOIN ');
                break;
            case 'cross':
                $keyword = Sql::raw('CROSS JOIN ');
                break;
            default:
                throw new \InvalidArgumentException(
                    'Unsupported join type ['.$this->type.'].',
                );
        }
        $alias = $this->alias;
        $sql = $keyword->then(Sql::identifier($this->table));
        if ($alias is nonnull)
            $sql = $sql->then(Sql::raw(' AS '))->then(Sql::identifier($alias));
        if (C\is_empty($this->conditions)) return $sql;
        $terms = Vec\map_with_key(
            $this->conditions,
            ($index, $condition) ==> $index === 0
                ? $condition[1]
                : ($condition[0] ? Sql::raw(' OR ') : Sql::raw(' AND '))
                    ->then($condition[1]),
        );
        return
            $sql->then(Sql::raw(' ON '))->then(Sql::join($terms, Sql::raw('')));
    }
}
