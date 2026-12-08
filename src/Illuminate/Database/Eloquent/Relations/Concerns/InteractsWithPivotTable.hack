namespace Illuminate\Database\Eloquent\Relations\Concerns;

use namespace HH\Lib\{C, Dict, Keyset, Vec};
use type HackCompat\Database\{PivotChanges, ReportQuery};
use type Hacklar\{Comparison, Dialect, Sql, Transaction, Writes};
use type Illuminate\Database\Connection;

/**
 * Pivot writes for BelongsToMany.
 *
 * Laravel accepts ids, models or collections, and a sync record can carry
 * per-id attributes. Here ids are a keyset of the related key type and pivot
 * attributes are raw column values shared by every id; Hack has no union
 * parameter types. Each write takes the connection explicitly and runs in
 * one transaction that first locks the parent row, so the OrFail variants
 * behave like the plain ones. attach() skips ids that are already attached
 * instead of inserting duplicates.
 */
trait InteractsWithPivotTable<T as arraykey, TPivot> {
    private vec<string> $pivotColumns = vec[];

    abstract public function getTable(): string;
    abstract public function getForeignPivotKeyName(): string;
    abstract public function getRelatedPivotKeyName(): string;
    abstract public function getParentKeyName(): string;
    abstract protected function parentTable(): string;
    abstract protected function pivotOwner(): arraykey;
    abstract protected function decodeRelatedKey(mixed $value): T;
    // The pivot rows that belong to the parent, as a WHERE predicate.
    abstract protected function pivotScope(): Sql;
    // The column values every new pivot row of the parent carries.
    abstract protected function basePivotRow(
    ): dict<string, \HackCompat\Scalar>;
    // Timestamp values for new and updated pivot rows.
    abstract protected function pivotTimestamps(
        bool $creating,
    ): dict<string, \HackCompat\Scalar>;
    abstract protected function newPivotInstance(
        \HackCompat\RawRow $attributes,
        bool $exists,
    ): TPivot;

    public function toggle(
        Connection $db,
        keyset<T> $ids,
    ): Awaitable<PivotChanges<T>> {
        return $this->change($db, $ids, dict[], true, false, true);
    }

    public function toggleOrFail(
        Connection $db,
        keyset<T> $ids,
    ): Awaitable<PivotChanges<T>> {
        return $this->toggle($db, $ids);
    }

    public function syncWithoutDetaching(
        Connection $db,
        keyset<T> $ids,
    ): Awaitable<PivotChanges<T>> {
        return $this->sync($db, $ids, false);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function syncWithoutDetachingOrFail(
        Connection $db,
        keyset<T> $ids,
    ): Awaitable<PivotChanges<T>> {
        return $this->syncWithoutDetaching($db, $ids);
    }

    public function sync(
        Connection $db,
        keyset<T> $ids,
        bool $detaching = true,
    ): Awaitable<PivotChanges<T>> {
        return $this->change($db, $ids, dict[], true, $detaching);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function syncOrFail(
        Connection $db,
        keyset<T> $ids,
        bool $detaching = true,
    ): Awaitable<PivotChanges<T>> {
        return $this->sync($db, $ids, $detaching);
    }

    // Syncs the ids and writes the values to every attached or kept row.
    public function syncWithPivotValues(
        Connection $db,
        keyset<T> $ids,
        dict<string, \HackCompat\Scalar> $values,
        bool $detaching = true,
    ): Awaitable<PivotChanges<T>> {
        return $this->change($db, $ids, $values, true, $detaching);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function syncWithPivotValuesOrFail(
        Connection $db,
        keyset<T> $ids,
        dict<string, \HackCompat\Scalar> $values,
        bool $detaching = true,
    ): Awaitable<PivotChanges<T>> {
        return $this->syncWithPivotValues($db, $ids, $values, $detaching);
    }

    // Updates the parent's pivot row for one related id.
    public async function updateExistingPivot(
        Connection $db,
        T $id,
        dict<string, \HackCompat\Scalar> $attributes,
    ): Awaitable<int> {
        $values = Dict\merge($attributes, $this->pivotTimestamps(false));
        if (C\is_empty($values)) return 0;
        return await $db->transaction(
            async $tx ==> {
                await $this->lockParent($tx);
                return await $this->updatePivotRow($tx, $id, $values);
            },
            1,
            $db->dialect() === Dialect::SQLITE,
        );
    }

    public function updateExistingPivotOrFail(
        Connection $db,
        T $id,
        dict<string, \HackCompat\Scalar> $attributes,
    ): Awaitable<int> {
        return $this->updateExistingPivot($db, $id, $attributes);
    }

    public async function attach(
        Connection $db,
        keyset<T> $ids,
        dict<string, \HackCompat\Scalar> $attributes = dict[],
    ): Awaitable<void> {
        await $this->change($db, $ids, $attributes, true, false, false, false);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function attachOrFail(
        Connection $db,
        keyset<T> $ids,
        dict<string, \HackCompat\Scalar> $attributes = dict[],
    ): Awaitable<void> {
        return $this->attach($db, $ids, $attributes);
    }

    // Detaches the ids, or every related model when $ids is null, and
    // returns the number of pivot rows deleted.
    public async function detach(
        Connection $db,
        ?keyset<T> $ids = null,
    ): Awaitable<int> {
        if ($ids is nonnull && C\is_empty($ids)) return 0;
        return await $db->transaction(
            async $tx ==> {
                await $this->lockParent($tx);
                if ($ids is null)
                    return (
                        await $tx->execute(
                            $this->pivotDelete()
                                ->then(Sql::raw(' WHERE '))
                                ->then($this->pivotScope()),
                        )
                    )['affected'];
                $deleted = 0;
                foreach (Vec\chunk(vec($ids), 250) as $group)
                    $deleted += await $this->deletePivotRows($tx, $group);
                return $deleted;
            },
            1,
            $db->dialect() === Dialect::SQLITE,
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function detachOrFail(
        Connection $db,
        ?keyset<T> $ids = null,
    ): Awaitable<int> {
        return $this->detach($db, $ids);
    }

    // Whether the relation selects the pivot column with withPivot().
    public function hasPivotColumn(string $column): bool {
        return C\contains($this->pivotColumns, $column);
    }

    public function withPivot(string ...$columns): this {
        $this->pivotColumns =
            Vec\unique(Vec\concat($this->pivotColumns, $columns));
        return $this;
    }

    public function getPivotColumns(): vec<string> {
        return $this->pivotColumns;
    }

    public function newPivot(
        \HackCompat\RawRow $attributes = dict[],
        bool $exists = false,
    ): TPivot {
        return $this->newPivotInstance($attributes, $exists);
    }

    public function newExistingPivot(
        \HackCompat\RawRow $attributes = dict[],
    ): TPivot {
        return $this->newPivot($attributes, true);
    }

    // Every row of the pivot table.
    public function newPivotStatement(): ReportQuery {
        return new ReportQuery($this->getTable(), vec[Sql::raw('*')]);
    }

    // The pivot rows for one related id, across every parent.
    public function newPivotStatementForId(T $id): ReportQuery {
        return $this->newPivotStatement()->where(
            Sql::compare($this->getRelatedPivotKeyName(), Comparison::EQ, $id),
        );
    }

    // The parent's pivot rows.
    public function newPivotQuery(): ReportQuery {
        return $this->newPivotStatement()->where($this->pivotScope());
    }

    private function pivotDelete(): Sql {
        return
            Sql::raw('DELETE FROM ')->then(Sql::identifier($this->getTable()));
    }

    private async function deletePivotRows(
        Transaction $tx,
        vec<T> $ids,
    ): Awaitable<int> {
        return (
            await $tx->execute(
                $this->pivotDelete()
                    ->then(Sql::raw(' WHERE '))
                    ->then($this->pivotScope())
                    ->then(Sql::raw(' AND '))
                    ->then(Sql::inList($this->getRelatedPivotKeyName(), $ids)),
            )
        )['affected'];
    }

    private async function updatePivotRow(
        Transaction $tx,
        T $id,
        dict<string, \HackCompat\Scalar> $values,
    ): Awaitable<int> {
        return (
            await $tx->execute(
                Sql::raw('UPDATE ')
                    ->then(Sql::identifier($this->getTable()))
                    ->then(Sql::raw(' SET '))
                    ->then(Writes::assignments($values))
                    ->then(Sql::raw(' WHERE '))
                    ->then($this->pivotScope())
                    ->then(Sql::raw(' AND '))
                    ->then(Sql::compare(
                        $this->getRelatedPivotKeyName(),
                        Comparison::EQ,
                        $id,
                    )),
            )
        )['affected'];
    }

    // Serializes pivot writes for the parent; the parent row must exist.
    private async function lockParent(Transaction $tx): Awaitable<void> {
        $key = $this->getParentKeyName();
        $parent = Sql::raw('SELECT ')
            ->then(Sql::identifier($key))
            ->then(Sql::raw(' FROM '))
            ->then(Sql::identifier($this->parentTable()))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::compare($key, Comparison::EQ, $this->pivotOwner()));
        if ($tx->dialect() === Dialect::MYSQL)
            $parent = $parent->then(Sql::raw(' FOR UPDATE'));
        invariant(
            !C\is_empty((await $tx->execute($parent))['rows']),
            'Parent record does not exist',
        );
    }

    private async function change(
        Connection $db,
        keyset<T> $ids,
        dict<string, \HackCompat\Scalar> $attributes,
        bool $attach,
        bool $detaching,
        bool $toggle = false,
        bool $updateExisting = true,
    ): Awaitable<PivotChanges<T>> {
        if (C\is_empty($ids) && !$detaching)
            return shape(
                'attached' => vec[],
                'detached' => vec[],
                'updated' => vec[],
            );
        return await $db->transaction(
            async $tx ==> {
                $changes = shape(
                    'attached' => vec[],
                    'detached' => vec[],
                    'updated' => vec[],
                );
                await $this->lockParent($tx);
                $related = $this->getRelatedPivotKeyName();
                $select = Sql::raw('SELECT ')
                    ->then(Sql::identifier($related))
                    ->then(Sql::raw(' FROM '))
                    ->then(Sql::identifier($this->getTable()))
                    ->then(Sql::raw(' WHERE '))
                    ->then($this->pivotScope());
                if ($tx->dialect() === Dialect::MYSQL)
                    $select = $select->then(Sql::raw(' FOR UPDATE'));
                $existing = keyset[];
                foreach ((await $tx->execute($select))['rows'] as $row)
                    $existing[] =
                        $this->decodeRelatedKey($row[$related] ?? null);
                $remove = vec[];
                foreach ($existing as $key) {
                    $wanted = C\contains($ids, $key);
                    if (($detaching && !$wanted) || ($toggle && $wanted))
                        $remove[] = $key;
                }
                foreach (Vec\chunk($remove, 250) as $group)
                    await $this->deletePivotRows($tx, $group);
                $changes['detached'] = $remove;
                if (!$attach) return $changes;
                if ($updateExisting && !$toggle && !C\is_empty($attributes)) {
                    $values =
                        Dict\merge($attributes, $this->pivotTimestamps(false));
                    foreach (Keyset\intersect($ids, $existing) as $key) {
                        if (await $this->updatePivotRow($tx, $key, $values) > 0)
                            $changes['updated'][] = $key;
                    }
                }
                $rows = vec[];
                foreach ($ids as $key) {
                    if (C\contains($existing, $key)) continue;
                    $rows[] = Dict\merge(
                        $attributes,
                        $this->pivotTimestamps(true),
                        $this->basePivotRow(),
                        dict[$related => $key],
                    );
                    $changes['attached'][] = $key;
                }
                foreach (Vec\chunk($rows, 250) as $group)
                    await Writes::insert($tx, $this->getTable(), $group);
                return $changes;
            },
            1,
            $db->dialect() === Dialect::SQLITE,
        );
    }
}
