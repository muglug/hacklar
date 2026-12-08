namespace Illuminate\Contracts\Database\Query;

/**
 * Laravel's raw SQL expression contract. getValue() returns a checked
 * \Hacklar\Sql fragment rather than a string, since raw SQL here is built
 * from literals, identifiers and values.
 */
interface Expression {
    public function getValue(
        \Illuminate\Database\Grammar $grammar,
    ): \Hacklar\Sql;
}
