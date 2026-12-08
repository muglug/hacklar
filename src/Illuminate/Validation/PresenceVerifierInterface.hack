namespace Illuminate\Validation;

// A value the exists and unique checks compare: a scalar, or a boolean,
// which the database verifier compares as "0" or "1".
case type PresenceValue = int | float | string | bool | null;

/**
 * Laravel's store for the exists and unique checks. The counts are
 * awaitables, as database reads are asynchronous here. Extra conditions
 * map a column to a value, with Laravel's NULL, NOT_NULL and !value
 * forms; Laravel's Closure conditions over a query builder are not
 * ported, as the builder takes typed column labels.
 */
interface PresenceVerifierInterface {
    // Count the number of objects in a collection having the given value.
    public function getCount(
        string $collection,
        string $column,
        PresenceValue $value,
        ?\HackCompat\Scalar $excludeId = null,
        ?string $idColumn = null,
        dict<string, string> $extra = dict[],
    ): Awaitable<int>;

    // Count the number of objects in a collection with the given values.
    public function getMultiCount(
        string $collection,
        string $column,
        vec<PresenceValue> $values,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, string> $extra = dict[],
    ): Awaitable<int>;
}
