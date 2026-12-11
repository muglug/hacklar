namespace Illuminate\Database\Eloquent\Relations\Concerns;

use namespace HH\Lib\{C, Dict, Keyset, Vec};
use type HackCompat\Database\{PivotChanges, ReportQuery};
use type Hacklar\{Comparison, Dialect, Sql, Transaction, Writes};
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Model;

/**
 * Pivot writes for BelongsToMany.
 *
 * Laravel accepts ids, models or collections, and a sync record can carry
 * per-id attributes. Here ids are a keyset of the related key type with
 * attributes shared by every id, and attachWithAttributes() and
 * syncWithAttributes() take Laravel's [id => attributes] form as a dict;
 * Hack has no union parameter types. Attribute values go through a custom
 * pivot's casts, as Laravel's forceFill() does. Each write takes the connection explicitly and runs in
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
    abstract public function getRelatedKeyName(): string;
    abstract protected function pivotConnection(): Connection;
    // The pivot rows that belong to the parent, as a WHERE predicate.
    abstract protected function pivotScope(): Sql;
    // Whether pivot writes go through pivot models, as Laravel's using().
    abstract protected function usesCustomPivotClass(): bool;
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
        return
            $this->change($db, Dict\fill_keys($ids, dict[]), true, false, true);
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
        return
            $this->change($db, Dict\fill_keys($ids, dict[]), true, $detaching);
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
        return
            $this->change($db, Dict\fill_keys($ids, $values), true, $detaching);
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
        dict<string, mixed> $attributes = dict[],
    ): Awaitable<void> {
        await $this->change(
            $db,
            $this->recordsFor($ids, $attributes),
            true,
            false,
            false,
            false,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function attachOrFail(
        Connection $db,
        keyset<T> $ids,
        dict<string, mixed> $attributes = dict[],
    ): Awaitable<void> {
        return $this->attach($db, $ids, $attributes);
    }

    // Laravel's attach([id => attributes]): each id with its own pivot
    // attributes.
    public async function attachWithAttributes(
        Connection $db,
        dict<T, dict<string, mixed>> $records,
    ): Awaitable<void> {
        await $this->change(
            $db,
            Dict\map($records, $attributes ==> $this->castPivot($attributes)),
            true,
            false,
            false,
            false,
        );
    }

    // Laravel's sync([id => attributes]): attaches the missing ids with
    // their attributes, updates the attached ones and, when detaching,
    // detaches the rest.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API (sync's $detaching). */
    public function syncWithAttributes(
        Connection $db,
        dict<T, dict<string, mixed>> $records,
        bool $detaching = true,
    ): Awaitable<PivotChanges<T>> {
        return $this->change(
            $db,
            Dict\map($records, $attributes ==> $this->castPivot($attributes)),
            true,
            $detaching,
        );
    }

    private function recordsFor(
        keyset<T> $ids,
        dict<string, mixed> $attributes,
    ): dict<T, dict<string, \HackCompat\Scalar>> {
        return Dict\fill_keys($ids, $this->castPivot($attributes));
    }

    // The attributes as a custom pivot stores them through its casts.
    private function castPivot(
        dict<string, mixed> $attributes,
    ): dict<string, \HackCompat\Scalar> {
        if (C\is_empty($attributes)) return dict[];
        $pivot = $this->newPivot();
        if (
            $pivot
                is \Illuminate\Database\Eloquent\Relations\Pivot<_, _, _, _, _>
        )
            return $pivot->castAttributesForStorage($attributes);
        $stored = dict[];
        foreach ($attributes as $key => $value) {
            invariant(
                $value is null ||
                    $value is int ||
                    $value is float ||
                    $value is string,
                'Pivot attribute %s must be a column value',
                $key,
            );
            $stored[$key] = $value;
        }
        return $stored;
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
                if ($ids is null && $this->usesCustomPivotClass())
                    return await $this->deletePivotRows($tx, null);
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

    // Inserts pivot rows for the ids not already attached, and returns them.
    protected async function attachNew(
        Transaction $tx,
        dict<T, dict<string, \HackCompat\Scalar>> $records,
        keyset<T> $current,
    ): Awaitable<vec<T>> {
        $attached =
            Vec\filter(Vec\keys($records), $id ==> !C\contains($current, $id));
        $rows = Vec\map(
            $attached,
            $id ==> $this->formatAttachRecord($id, $records[$id]),
        );
        if ($this->usesCustomPivotClass()) {
            // Laravel's attachUsingCustomClass(): save a pivot model per id.
            foreach ($rows as $record) {
                $pivot = $this->newPivot($record, false);
                invariant(
                    $pivot is Model<_, _, _, _, _>,
                    'Expected a pivot model',
                );
                await $pivot->save();
            }
            return $attached;
        }
        foreach (Vec\chunk($rows, 250) as $group)
            await Writes::insert($tx, $this->getTable(), $group);
        return $attached;
    }

    // The pivot rows to insert for the ids, each carrying the attributes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function formatAttachRecords(
        vec<T> $ids,
        dict<string, \HackCompat\Scalar> $attributes,
    ): vec<dict<string, \HackCompat\Scalar>> {
        return
            Vec\map($ids, $id ==> $this->formatAttachRecord($id, $attributes));
    }

    // The attributes, then the parent and related keys and timestamps.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    protected function formatAttachRecord(
        T $id,
        dict<string, \HackCompat\Scalar> $attributes,
        bool $hasTimestamps = true,
    ): dict<string, \HackCompat\Scalar> {
        return Dict\merge(
            $attributes,
            $this->baseAttachRecord($id, $hasTimestamps),
        );
    }

    protected function baseAttachRecord(
        T $id,
        bool $timed,
    ): dict<string, \HackCompat\Scalar> {
        return Dict\merge(
            $timed ? $this->addTimestampsToAttachment(dict[]) : dict[],
            $this->basePivotRow(),
            dict[$this->getRelatedPivotKeyName() => $id],
        );
    }

    // The record with the pivot's updated timestamp, and its created
    // timestamp unless the row already exists.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    protected function addTimestampsToAttachment(
        dict<string, \HackCompat\Scalar> $record,
        bool $exists = false,
    ): dict<string, \HackCompat\Scalar> {
        return Dict\merge($record, $this->pivotTimestamps(!$exists));
    }

    // Sync records keyed by id, each with the shared attributes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function formatRecordsList(
        keyset<T> $records,
        dict<string, \HackCompat\Scalar> $attributes = dict[],
    ): dict<T, dict<string, \HackCompat\Scalar>> {
        return Dict\fill_keys($records, $attributes);
    }

    // Related ids from a traversable of ids or models, a model or one id.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function parseIds(mixed $value): keyset<T> {
        if (!($value is Traversable<_>)) return keyset[$this->parseId($value)];
        $ids = keyset[];
        foreach ($value as $item)
            $ids[] = $this->parseId($item);
        return $ids;
    }

    protected function parseId(mixed $value): T {
        return $value is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>
            ? $this->castKey(
                $value->getAttributes()[$this->getRelatedKeyName()] ?? null,
            )
            : $this->castKey($value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function castKeys(Traversable<mixed> $keys): vec<T> {
        $cast = vec[];
        foreach ($keys as $key)
            $cast[] = $this->castKey($key);
        return $cast;
    }

    protected function castKey(mixed $key): T {
        return $this->decodeRelatedKey($key);
    }

    // The parent's pivot rows as pivot models.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getCurrentlyAttachedPivots(): Awaitable<vec<TPivot>> {
        return $this->getCurrentlyAttachedPivotsForIds();
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    protected async function getCurrentlyAttachedPivotsForIds(
        ?keyset<T> $ids = null,
    ): Awaitable<vec<TPivot>> {
        $query = $this->newPivotQuery();
        if ($ids is nonnull)
            $query = $query->where(
                C\is_empty($ids)
                    ? Sql::raw('0 = 1')
                    : Sql::inList($this->getRelatedPivotKeyName(), vec($ids)),
            );
        return Vec\map(
            await $query->get($this->pivotConnection()),
            $row ==> $this->newExistingPivot($row),
        );
    }

    private function pivotDelete(): Sql {
        return
            Sql::raw('DELETE FROM ')->then(Sql::identifier($this->getTable()));
    }

    private async function deletePivotRows(
        Transaction $tx,
        ?vec<T> $ids,
    ): Awaitable<int> {
        if ($this->usesCustomPivotClass()) {
            // Laravel's detachUsingCustomClass(): delete a pivot model per id.
            $deleted = 0;
            foreach (await $this->currentPivotRows($tx, $ids) as $row) {
                $pivot = $this->newPivot($row, true);
                invariant(
                    $pivot is Model<_, _, _, _, _>,
                    'Expected a pivot model',
                );
                if (await $pivot->delete() === true) $deleted++;
            }
            return $deleted;
        }
        invariant($ids is nonnull, 'Pass the ids to delete');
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

    // The pivot rows of the parent for the related ids.
    // Laravel's getCurrentlyAttachedPivotsForIds(), as raw rows.
    private async function currentPivotRows(
        Transaction $tx,
        ?vec<T> $ids,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        $sql = Sql::raw('SELECT * FROM ')
            ->then(Sql::identifier($this->getTable()))
            ->then(Sql::raw(' WHERE '))
            ->then($this->pivotScope());
        if ($ids is nonnull)
            $sql = $sql->then(Sql::raw(' AND '))
                ->then(Sql::inList($this->getRelatedPivotKeyName(), $ids));
        return (await $tx->execute($sql))['rows'];
    }

    private async function updatePivotRow(
        Transaction $tx,
        T $id,
        dict<string, \HackCompat\Scalar> $values,
    ): Awaitable<int> {
        if ($this->usesCustomPivotClass()) {
            // Laravel's updateExistingPivotUsingCustomClass(): fill the
            // attached pivot model and save it when that changes it.
            $row = C\first(await $this->currentPivotRows($tx, vec[$id]));
            if ($row is null) return 0;
            $pivot = $this->newPivot($row, true);
            invariant($pivot is Model<_, _, _, _, _>, 'Expected a pivot model');
            $pivot->setRawAttributes(Dict\merge($row, $values));
            if (!$pivot->isDirty()) return 0;
            await $pivot->save();
            return 1;
        }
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

    // Each id maps to the attributes its pivot row is written with.
    private async function change(
        Connection $db,
        dict<T, dict<string, \HackCompat\Scalar>> $records,
        bool $attach,
        bool $detaching,
        bool $toggle = false,
        bool $updateExisting = true,
    ): Awaitable<PivotChanges<T>> {
        $ids = Keyset\keys($records);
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
                    $existing[] = $this->castKey($row[$related] ?? null);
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
                if ($updateExisting && !$toggle) {
                    foreach (Keyset\intersect($ids, $existing) as $key) {
                        $attributes = $records[$key];
                        if (C\is_empty($attributes)) continue;
                        $values = Dict\merge(
                            $attributes,
                            $this->pivotTimestamps(false),
                        );
                        if (await $this->updatePivotRow($tx, $key, $values) > 0)
                            $changes['updated'][] = $key;
                    }
                }
                $changes['attached'] =
                    await $this->attachNew($tx, $records, $existing);
                return $changes;
            },
            1,
            $db->dialect() === Dialect::SQLITE,
        );
    }
}
