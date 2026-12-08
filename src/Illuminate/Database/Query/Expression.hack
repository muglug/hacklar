namespace Illuminate\Database\Query;

/**
 * Laravel's raw expression. It wraps a checked \Hacklar\Sql fragment, as
 * Laravel's DB::raw() wraps a string: Hack raw SQL is built from literal
 * format strings, identifiers and values, never from runtime strings.
 */
final class Expression
    implements \Illuminate\Contracts\Database\Query\Expression {
    public function __construct(protected \Hacklar\Sql $value) {}

    public function getValue(
        \Illuminate\Database\Grammar $_grammar,
    ): \Hacklar\Sql {
        return $this->value;
    }
}
