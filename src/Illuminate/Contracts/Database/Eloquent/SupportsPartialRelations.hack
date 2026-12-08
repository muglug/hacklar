namespace Illuminate\Contracts\Database\Eloquent;

use type HH\EnumClass\Label;

/**
 * Laravel's SupportsPartialRelations: a one-of-many relation. ofMany()
 * ranks by a column label and direction in place of Laravel's column
 * name and aggregate function; getOneOfManySubQuery() is left out, as the
 * rank is a correlated predicate rather than a joined subquery.
 */
interface SupportsPartialRelations<TFields> {
    public function ofMany<TValue as \HackCompat\Scalar>(
        Label<TFields, \Hacklar\Column<TValue>> $column,
        \Hacklar\Direction $direction = \Hacklar\Direction::DESC,
    ): this;
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isOneOfMany(): bool;
}
