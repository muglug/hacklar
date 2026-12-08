namespace Illuminate\Validation;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{Comparison, Sql};
use type HackCompat\Scalar;

/**
 * Laravel's presence verifier over a connection resolver. Laravel builds
 * the count with the string-column query builder; the builder here takes
 * typed column labels, so the count is Hacklar\Sql with quoted
 * identifiers and parameterized values. Table and column names come from
 * the application. Laravel casts SQLite JSON paths (column->key) to text;
 * JSON path columns are not supported here. Booleans and integers are
 * compared as strings, as Laravel's prepareValue does.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel API: applications may extend it. */
class DatabasePresenceVerifier implements DatabasePresenceVerifierInterface {
    // The database connection to use.
    protected ?string $connection = null;

    // Create a new database presence verifier.
    public function __construct(
        protected \Illuminate\Database\ConnectionResolverInterface $db,
    ) {}

    // Count the number of objects in a collection having the given value.
    public async function getCount(
        string $collection,
        string $column,
        PresenceValue $value,
        ?Scalar $excludeId = null,
        ?string $idColumn = null,
        dict<string, string> $extra = dict[],
    ): Awaitable<int> {
        $wheres = vec[
            Sql::compare($column, Comparison::EQ, self::prepareValue($value)),
        ];
        if ($excludeId is nonnull && $excludeId !== 'NULL')
            $wheres[] = Sql::compare(
                ($idColumn is null || $idColumn === '') ? 'id' : $idColumn,
                Comparison::NE,
                $excludeId,
            );
        $query = Sql::raw('SELECT COUNT(*) AS aggregate FROM ')
            ->then(Sql::identifier($collection))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::allOf(Vec\concat($wheres, self::conditions($extra))));
        return await $this->count($query);
    }

    // Count the number of objects in a collection with the given values.
    public async function getMultiCount(
        string $collection,
        string $column,
        vec<PresenceValue> $values,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $extra = dict[],
    ): Awaitable<int> {
        if (C\is_empty($values)) return 0;
        $query = Sql::raw('SELECT COUNT(DISTINCT ')
            ->then(Sql::identifier($column))
            ->then(Sql::raw(') AS aggregate FROM '))
            ->then(Sql::identifier($collection))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::allOf(Vec\concat(
                vec[Sql::inList(
                    $column,
                    Vec\map($values, $value ==> self::prepareValue($value)),
                )],
                self::conditions($extra),
            )));
        return await $this->count($query);
    }

    // Prepare the given value for the query.
    protected static function prepareValue(PresenceValue $value): Scalar {
        if ($value is bool) return (string)(int)$value;
        if ($value is int) return (string)$value;
        return $value;
    }

    // The extra conditions as where clauses.
    protected static function conditions(
        dict<string, string> $conditions,
    ): vec<Sql> {
        $wheres = vec[];
        foreach ($conditions as $key => $value)
            $wheres[] = self::addWhere($key, $value);
        return $wheres;
    }

    // A where clause for an extra condition.
    protected static function addWhere(string $key, string $extraValue): Sql {
        if ($extraValue === 'NULL')
            return Sql::compare($key, Comparison::EQ, null);
        if ($extraValue === 'NOT_NULL')
            return Sql::compare($key, Comparison::NE, null);
        if (Str\starts_with($extraValue, '!'))
            return Sql::compare(
                $key,
                Comparison::NE,
                (string)\mb_substr($extraValue, 1),
            );
        return Sql::compare($key, Comparison::EQ, $extraValue);
    }

    private async function count(Sql $query): Awaitable<int> {
        $result =
            await $this->db->connection($this->connection)->execute($query);
        return (int)($result['rows'][0]['aggregate'] ?? 0);
    }

    // Set the connection to be used.
    public function setConnection(?string $connection): void {
        $this->connection = $connection;
    }
}
