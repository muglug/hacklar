namespace Illuminate\Database\Concerns;

use type HH\EnumClass\Label;

/**
 * Laravel's BuildsWhereDateClauses: the past, future and today
 * comparisons against the current time, on column labels. Laravel takes
 * one column or a list; one label is taken here.
 */
trait BuildsWhereDateClauses<TFields> {
    abstract protected function column<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Column<T>;
    abstract protected function condition(\Hacklar\Sql $clause): this;
    abstract protected function orGroup((function(this): this) $group): this;
    abstract public function whereDate<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $column,
        string $date,
        \Hacklar\Comparison $operator = \Hacklar\Comparison::EQ,
    ): this;

    private static function currentTime(): \DateTimeImmutable {
        return new \DateTimeImmutable();
    }

    protected function wherePastOrFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
        \Hacklar\Comparison $operator,
    ): this {
        return $this->condition(\Hacklar\Sql::compare(
            $this->column($columns)->name(),
            $operator,
            self::currentTime()->format('Y-m-d H:i:s') as string,
        ));
    }

    protected function whereTodayBeforeOrAfter<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
        \Hacklar\Comparison $operator,
    ): this {
        return $this->whereDate(
            $columns,
            self::currentTime()->format('Y-m-d') as string,
            $operator,
        );
    }

    public function wherePast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->wherePastOrFuture($columns, \Hacklar\Comparison::LT);
    }

    public function orWherePast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->wherePast($columns));
    }

    public function whereNowOrPast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->wherePastOrFuture($columns, \Hacklar\Comparison::LTE);
    }

    public function orWhereNowOrPast<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereNowOrPast($columns));
    }

    public function whereFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->wherePastOrFuture($columns, \Hacklar\Comparison::GT);
    }

    public function orWhereFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereFuture($columns));
    }

    public function whereNowOrFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->wherePastOrFuture($columns, \Hacklar\Comparison::GTE);
    }

    public function orWhereNowOrFuture<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereNowOrFuture($columns));
    }

    public function whereToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return
            $this->whereTodayBeforeOrAfter($columns, \Hacklar\Comparison::EQ);
    }

    public function orWhereToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereToday($columns));
    }

    public function whereBeforeToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return
            $this->whereTodayBeforeOrAfter($columns, \Hacklar\Comparison::LT);
    }

    public function orWhereBeforeToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereBeforeToday($columns));
    }

    public function whereAfterToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return
            $this->whereTodayBeforeOrAfter($columns, \Hacklar\Comparison::GT);
    }

    public function orWhereAfterToday<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereAfterToday($columns));
    }

    public function whereTodayOrBefore<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return
            $this->whereTodayBeforeOrAfter($columns, \Hacklar\Comparison::LTE);
    }

    public function orWhereTodayOrBefore<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereTodayOrBefore($columns));
    }

    public function whereTodayOrAfter<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return
            $this->whereTodayBeforeOrAfter($columns, \Hacklar\Comparison::GTE);
    }

    public function orWhereTodayOrAfter<T as ?string>(
        Label<TFields, \Hacklar\Column<T>> $columns,
    ): this {
        return $this->orGroup($q ==> $q->whereTodayOrAfter($columns));
    }
}
