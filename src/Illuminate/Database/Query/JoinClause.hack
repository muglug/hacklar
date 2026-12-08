namespace Illuminate\Database\Query;

use namespace HH\Lib\{C, Vec};
use type HH\EnumClass\Label;
use type Hacklar\{Column, Comparison, NamedColumn, Sql};

/**
 * Laravel's JoinClause: a query builder over the joined table whose where
 * clauses become the join's ON conditions. Builder::join() and its variants
 * hand the callback a JoinClause<TFields, TJoined>, which extends
 * Builder<TJoined> as Laravel's extends Builder: every where clause of the
 * builder filters the joined table's columns (TJoined labels), compiled
 * qualified with the joined table or alias, and on() compares a column of
 * the parent query (a TFields label) with one of the joined table.
 *
 * Hack-forced differences:
 * - Builder is abstract over a generated table class, so the table
 *   constants are empty here and the joined table's query supplies the
 *   column definitions and the name that qualifies them.
 * - Laravel's on() takes a closure for nested conditions; whereNested()
 *   does that here.
 * - The conditions compile in order joined with AND and OR, as Laravel's
 *   compileWheres() does, rather than in the parent builder's grouping.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] JoinLateralClause extends it, as in Laravel. */
class JoinClause<TParentFields, TFields> extends Builder<TFields> {
    const string TABLE = '';
    const vec<string> FIELDS = vec[];
    const type TInsert = shape();
    const type TUpdate = shape();

    // Each condition, with whether it joins with OR.
    private vec<(bool, Sql)> $joinConditions = vec[];

    public function __construct(
        public Builder<TParentFields> $parentQuery,
        public string $type,
        // The joined table reference, with any alias, as the grammar
        // compiles it.
        public Sql $table,
        private Builder<TFields> $joined,
        // The name that qualifies the joined table's columns.
        private string $joinedName,
    ) {
        parent::__construct($parentQuery->getConnection());
    }

    <<__Override>>
    protected function column<T>(Label<TFields, Column<T>> $key): Column<T> {
        return $this->joined->column($key);
    }

    <<__Override>>
    protected function namedColumn(
        Label<TFields, NamedColumn> $key,
    ): NamedColumn {
        return $this->joined->namedColumn($key);
    }

    <<__Override>>
    public function getGrammar(): Grammars\Grammar {
        return $this->parentQuery->getGrammar();
    }

    // Joined columns always compile qualified.
    <<__Override>>
    protected function isJoined(): bool {
        return true;
    }

    <<__Override>>
    protected function tableName(): string {
        return $this->joinedName;
    }

    // Laravel's on(): compares a column of the parent query with one of the
    // joined table.
    public function on<T>(
        Label<TParentFields, Column<T>> $first,
        Label<TFields, Column<T>> $second,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        Comparison $operator = Comparison::EQ,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        string $boolean = 'and',
    ): this {
        $clause = self::compare(
            $this->parentQuery->qualifiedColumn($first),
            $operator,
            $this->qualifiedColumn($second),
        );
        return $boolean === 'or'
            ? $this->alternative($clause)
            : $this->condition($clause);
    }

    public function orOn<T>(
        Label<TParentFields, Column<T>> $first,
        Label<TFields, Column<T>> $second,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        Comparison $operator = Comparison::EQ,
    ): this {
        return $this->on($first, $second, $operator, 'or');
    }

    <<__Override>>
    public function orWhereRaw(Sql $sql): this {
        return $this->alternative($sql);
    }

    // A clause over the same tables with no conditions.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function newQuery(): JoinClause<TParentFields, TFields> {
        return new JoinClause(
            $this->parentQuery,
            $this->type,
            $this->table,
            $this->joined,
            $this->joinedName,
        );
    }

    // A query of the parent's table for a subquery inside the join.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function forSubQuery(): Builder<TParentFields> {
        return $this->newParentQuery();
    }

    // A copy of the parent's query without its where clauses, as Laravel's
    // newParentQuery() makes a fresh one.
    protected function newParentQuery(): Builder<TParentFields> {
        $query = clone $this->parentQuery;
        $query->setConditions(vec[]);
        return $query;
    }

    // The ON conditions joined with AND and OR, or null when there are none.
    public function getConditions(): ?Sql {
        if (C\is_empty($this->joinConditions)) return null;
        $grammar = $this->getGrammar();
        return $grammar->concatenate(
            $grammar->compileWheresToArray($this->joinConditions),
        );
    }

    <<__Override>>
    protected function condition(Sql $clause): this {
        $this->joinConditions[] = tuple(false, $clause);
        return $this;
    }

    <<__Override>>
    protected function alternative(Sql $clause): this {
        $this->joinConditions[] =
            tuple(!C\is_empty($this->joinConditions), $clause);
        return $this;
    }

    // The conditions as AND-joined terms; an OR among them groups them all.
    <<__Override>>
    protected function conditions(): vec<Sql> {
        if (!C\any($this->joinConditions, $condition ==> $condition[0]))
            return Vec\map($this->joinConditions, $condition ==> $condition[1]);
        $all = $this->getConditions();
        return $all is null ? vec[] : vec[$all->parens()];
    }

    <<__Override>>
    protected function setConditions(vec<Sql> $conditions): void {
        $this->joinConditions =
            Vec\map($conditions, $condition ==> tuple(false, $condition));
    }

    // Laravel's whereNested(): the group's conditions in parentheses.
    <<__Override>>
    protected function allOf((function(this): Builder<TFields>) $group): this {
        $conditions = $this->groupConditions($group);
        return $conditions is null
            ? $this
            : $this->condition($this->getGrammar()->whereNested($conditions));
    }

    // "... OR condition" for one condition, "... OR (conditions)" for more.
    <<__Override>>
    protected function orGroup(
        (function(this): Builder<TFields>) $group,
    ): this {
        $empty = $this->withoutConditions();
        $group($empty);
        $added = $empty->joinConditions;
        if (C\is_empty($added)) return $this;
        if (C\count($added) === 1) return $this->alternative($added[0][1]);
        $conditions = $empty->getConditions();
        return $conditions is null
            ? $this
            : $this->alternative($this->getGrammar()->whereNested($conditions));
    }

    private function groupConditions(
        (function(this): Builder<TFields>) $group,
    ): ?Sql {
        $empty = $this->withoutConditions();
        $group($empty);
        return $empty->getConditions();
    }

    private function withoutConditions(): this {
        $empty = clone $this;
        $empty->joinConditions = vec[];
        return $empty;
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
