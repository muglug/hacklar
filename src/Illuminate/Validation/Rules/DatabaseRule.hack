namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Validation\{RuleValue, RuleValueList};

// A where clause of a database rule: the column, the operator ("=", "!=",
// "NULL" or "NOT_NULL") and the value.
type DatabaseRuleWhere = shape(
    'column' => string,
    'operator' => string,
    'value' => ?string,
);

// A whereIn or whereNotIn condition, which Laravel applies through a query
// callback rather than the rule string: the column, the values and whether
// they are excluded.
type DatabaseRuleInCondition = shape(
    'column' => string,
    'values' => vec<RuleValue>,
    'not' => bool,
);

// Laravel's Illuminate\Validation\Rules\DatabaseRule trait, shared by Exists
// and Unique. Tables are named directly: Laravel also resolves an Eloquent
// model class string to its connection and table, which needs the class to
// be constructed by name. Laravel's where(Closure) and using() query
// callbacks are not ported; whereIn and whereNotIn are kept as typed
// conditions that queryConditions() reports, as Laravel keeps them in
// query callbacks.
trait DatabaseRule {
    // The table to run the query against.
    protected string $table;

    // The column to check on.
    protected string $column;

    // The extra where clauses for the query.
    protected vec<DatabaseRuleWhere> $wheres = vec[];

    // The whereIn and whereNotIn conditions for the query.
    protected vec<DatabaseRuleInCondition> $using = vec[];

    // Create a new rule instance.
    public function __construct(string $table, string $column = 'NULL') {
        $this->column = $column;
        // resolveTableName() returns plain table names unchanged.
        $this->table = $table;
    }

    // Resolves the name of the table from the given string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveTableName(string $table): string {
        return $table;
    }

    // Set a "where" constraint on the query. A list value is a whereIn and
    // null a whereNull, as in Laravel.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's constraint builders are fluent. */
    public function where(
        string $column,
        \HackCompat\Validation\RuleValues $value = null,
    ): this {
        $list = RuleValueList::list($value);
        if ($list is nonnull) return $this->whereIn($column, $list);

        $value = RuleValueList::single($value);
        if ($value is null) return $this->whereNull($column);

        if ($value === false) $value = 0;

        $this->wheres[] = shape(
            'column' => $column,
            'operator' => '=',
            'value' => RuleValueList::string($value),
        );

        return $this;
    }

    // Set a "where not" constraint on the query. A list value is a
    // whereNotIn, as in Laravel.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's constraint builders are fluent. */
    public function whereNot(
        string $column,
        \HackCompat\Validation\RuleValues $value,
    ): this {
        $list = RuleValueList::list($value);
        if ($list is nonnull) return $this->whereNotIn($column, $list);

        $value = RuleValueList::single($value);
        if ($value === false) $value = 0;

        $this->wheres[] = shape(
            'column' => $column,
            'operator' => '!=',
            'value' => RuleValueList::string($value),
        );

        return $this;
    }

    // Set a "where null" constraint on the query.
    public function whereNull(string $column): this {
        $this->wheres[] =
            shape('column' => $column, 'operator' => 'NULL', 'value' => null);

        return $this;
    }

    // Set a "where not null" constraint on the query.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's constraint builders are fluent. */
    public function whereNotNull(string $column): this {
        $this->wheres[] = shape(
            'column' => $column,
            'operator' => 'NOT_NULL',
            'value' => null,
        );

        return $this;
    }

    // Set a "where in" constraint on the query.
    public function whereIn(
        string $column,
        Traversable<RuleValue> $values,
    ): this {
        $this->using[] = shape(
            'column' => $column,
            'values' => vec($values),
            'not' => false,
        );

        return $this;
    }

    // Set a "where not in" constraint on the query.
    public function whereNotIn(
        string $column,
        Traversable<RuleValue> $values,
    ): this {
        $this->using[] =
            shape('column' => $column, 'values' => vec($values), 'not' => true);

        return $this;
    }

    // Ignore soft deleted models during the existence check.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's constraint builders are fluent. */
    public function withoutTrashed(
        string $deletedAtColumn = 'deleted_at',
    ): this {
        $this->whereNull($deletedAtColumn);

        return $this;
    }

    // Only include soft deleted models during the existence check.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's constraint builders are fluent. */
    public function onlyTrashed(string $deletedAtColumn = 'deleted_at'): this {
        $this->whereNotNull($deletedAtColumn);

        return $this;
    }

    // Get the whereIn and whereNotIn conditions for the query.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function queryCallbacks(): vec<DatabaseRuleInCondition> {
        return $this->using;
    }

    // Whether the query has conditions the rule string cannot carry: a
    // second condition on one column, a literal "NULL", "NOT_NULL" or
    // "!"-prefixed value, or whereIn and whereNotIn conditions. Laravel
    // returns the conditions themselves, as query closures; the parser only
    // asks whether there are any.
    public function queryConditions(): bool {
        if (!C\is_empty($this->using)) return true;
        $columns = keyset[];
        foreach ($this->wheres as $where) {
            $value = $where['value'];
            if (
                $where['operator'] === '=' &&
                $value is nonnull &&
                (
                    $value === 'NULL' ||
                    $value === 'NOT_NULL' ||
                    Str\starts_with($value, '!')
                )
            )
                return true;
            if (C\contains_key($columns, $where['column'])) return true;
            $columns[] = $where['column'];
        }
        return false;
    }

    // Get the where clauses keyed by column, as the presence verifier reads
    // them: a value, "!"-prefixed for "!=", or "NULL" / "NOT_NULL".
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereValues(): dict<string, string> {
        $values = dict[];
        foreach ($this->wheres as $where) {
            $values[$where['column']] =
                $this->formatWhereValue($where['operator'], $where['value']);
        }
        return $values;
    }

    // Format the where value for the rule string.
    protected function formatWhereValue(
        string $operator,
        ?string $value,
    ): string {
        switch ($operator) {
            case '=':
                return $value ?? '';
            case '!=':
                return '!'.($value ?? '');
            default:
                return $operator;
        }
    }

    // Format the where clauses.
    protected function formatWheres(): string {
        return Str\join(
            Vec\map(
                $this->wheres,
                $where ==> $where['column'].
                    ','.
                    '"'.
                    Str\replace(
                        $this->formatWhereValue(
                            $where['operator'],
                            $where['value'],
                        ),
                        '"',
                        '""',
                    ).
                    '"',
            ),
            ',',
        );
    }
}
