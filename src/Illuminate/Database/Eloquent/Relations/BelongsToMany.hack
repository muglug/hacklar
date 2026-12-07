namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\C;
// A many-to-many relation through a pivot table. Reads run on the related
// query, which the generated model constrains to the parent's pivot rows;
// pivot writes serialize through the parent row, including the first link.
final class BelongsToMany<
    TFields,
    TModel,
    TParent,
    TQuery as \Illuminate\Database\Eloquent\Builder<TFields, TModel>,
    T as arraykey,
> extends Relation<TFields, TModel, TParent, TQuery, vec<TModel>> {
    public function __construct(
        TQuery $query,
        TParent $parent,
        private string $parentTable,
        private string $ownerKey,
        private arraykey $owner,
        private string $table,
        private string $local,
        private string $foreign,
        private (function(mixed): T) $decode,
        private ?(string, string) $discriminator = null,
    ) {
        parent::__construct($query, $parent);
    }

    public function getResults(): Awaitable<vec<TModel>> {
        return $this->get();
    }

    // The pivot table.
    public function getTable(): string {
        return $this->table;
    }

    // The pivot column holding the parent's key.
    public function getForeignPivotKeyName(): string {
        return $this->local;
    }

    // The pivot column holding the related model's key.
    public function getRelatedPivotKeyName(): string {
        return $this->foreign;
    }

    public function getParentKeyName(): string {
        return $this->ownerKey;
    }

    public function getQualifiedForeignPivotKeyName(): string {
        return $this->table.'.'.$this->local;
    }

    public function getQualifiedRelatedPivotKeyName(): string {
        return $this->table.'.'.$this->foreign;
    }

    public function getQualifiedParentKeyName(): string {
        return $this->parentTable.'.'.$this->ownerKey;
    }

    // The morph type column and value of a polymorphic pivot, if any.
    public function getMorphType(): ?string {
        return $this->discriminator is null ? null : $this->discriminator[0];
    }

    public function getMorphClass(): ?string {
        return $this->discriminator is null ? null : $this->discriminator[1];
    }

    // The related model's key, which the pivot's related column points at.
    public function getRelatedKeyName(): string {
        return $this->relatedKey()[1];
    }

    public function getQualifiedRelatedKeyName(): string {
        list($table, $key) = $this->relatedKey();
        return $table.'.'.$key;
    }

    // The related model's table and key column.
    private function relatedKey(): (string, string) {
        $related = $this->getRelated();
        invariant(
            $related is \Illuminate\Database\Eloquent\Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return tuple($related->getTable(), $related->getKeyName());
    }

    public function qualifyPivotColumn(string $column): string {
        return \HH\Lib\Str\contains($column, '.')
            ? $column
            : $this->table.'.'.$column;
    }

    private function pivotScope(): \Hacklar\Sql {
        $where = \Hacklar\Sql::compare(
            $this->local,
            \Hacklar\Comparison::EQ,
            $this->owner,
        );
        $discriminator = $this->discriminator;
        if ($discriminator is nonnull)
            $where = $where->then(\Hacklar\Sql::raw(' AND '))
                ->then(\Hacklar\Sql::compare(
                    $discriminator[0],
                    \Hacklar\Comparison::EQ,
                    $discriminator[1],
                ));
        return $where;
    }

    // The related ids attached to the parent, read from the pivot table.
    public async function allRelatedIds(): Awaitable<vec<T>> {
        $rows = (
            await $this->query->getConnection()->execute(
                \Hacklar\Sql::raw('SELECT ')
                    ->then(\Hacklar\Sql::identifier($this->foreign))
                    ->then(\Hacklar\Sql::raw(' FROM '))
                    ->then(\Hacklar\Sql::identifier($this->table))
                    ->then(\Hacklar\Sql::raw(' WHERE '))
                    ->then($this->pivotScope()),
            )
        )['rows'];
        return \HH\Lib\Vec\map(
            $rows,
            $row ==> ($this->decode)($row[$this->foreign] ?? null),
        );
    }

    /**
     * Laravel joins the pivot table and filters on its columns. Reads here
     * select related rows by key, so a pivot filter becomes a key subquery
     * over the parent's pivot rows that also match the condition.
     */
    private function pivotCondition(\Hacklar\Sql $condition): \Hacklar\Sql {
        list($table, $key) = $this->relatedKey();
        return \Hacklar\Sql::column($table, $key)
            ->then(\Hacklar\Sql::raw(' IN (SELECT '))
            ->then(\Hacklar\Sql::identifier($this->foreign))
            ->then(\Hacklar\Sql::raw(' FROM '))
            ->then(\Hacklar\Sql::identifier($this->table))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then($this->pivotScope())
            ->then(\Hacklar\Sql::raw(' AND ('))
            ->then($condition)
            ->then(\Hacklar\Sql::raw('))'));
    }

    private function addPivotWhere(\Hacklar\Sql $condition, bool $or): this {
        $sql = $this->pivotCondition($condition);
        if ($or) $this->query->orWhereRaw($sql);
        else $this->query->whereRaw($sql);
        return $this;
    }

    public function wherePivot(
        string $column,
        \Hacklar\Comparison $operator,
        \HackCompat\Scalar $value,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::compare($column, $operator, $value),
            false,
        );
    }

    public function orWherePivot(
        string $column,
        \Hacklar\Comparison $operator,
        \HackCompat\Scalar $value,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::compare($column, $operator, $value),
            true,
        );
    }

    public function wherePivotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return
            $this->addPivotWhere(\Hacklar\Sql::inList($column, $values), false);
    }

    public function orWherePivotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return
            $this->addPivotWhere(\Hacklar\Sql::inList($column, $values), true);
    }

    public function wherePivotNotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::raw('NOT ')->then(
                \Hacklar\Sql::inList($column, $values),
            ),
            false,
        );
    }

    public function orWherePivotNotIn(
        string $column,
        vec<\HackCompat\Scalar> $values,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::raw('NOT ')->then(
                \Hacklar\Sql::inList($column, $values),
            ),
            true,
        );
    }

    public function wherePivotNull(string $column): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::compare($column, \Hacklar\Comparison::EQ, null),
            false,
        );
    }

    public function orWherePivotNull(string $column): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::compare($column, \Hacklar\Comparison::EQ, null),
            true,
        );
    }

    public function wherePivotNotNull(string $column): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::compare($column, \Hacklar\Comparison::NE, null),
            false,
        );
    }

    public function orWherePivotNotNull(string $column): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::compare($column, \Hacklar\Comparison::NE, null),
            true,
        );
    }

    public function wherePivotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::between($column, $low, $high),
            false,
        );
    }

    public function orWherePivotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::between($column, $low, $high),
            true,
        );
    }

    public function wherePivotNotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::raw('NOT ')->then(
                \Hacklar\Sql::between($column, $low, $high),
            ),
            false,
        );
    }

    public function orWherePivotNotBetween(
        string $column,
        num $low,
        num $high,
    ): this {
        return $this->addPivotWhere(
            \Hacklar\Sql::raw('NOT ')->then(
                \Hacklar\Sql::between($column, $low, $high),
            ),
            true,
        );
    }

    // Attaches the ids without detaching the others.
    public function syncWithoutDetaching(
        \Illuminate\Database\Connection $db,
        keyset<T> $ids,
    ): Awaitable<void> {
        return $this->attach($db, $ids);
    }

    public function attach(
        \Illuminate\Database\Connection $db,
        keyset<T> $ids,
    ): Awaitable<void> {
        return $this->change($db, $ids, true, false);
    }
    public function detach(
        \Illuminate\Database\Connection $db,
        keyset<T> $ids,
    ): Awaitable<void> {
        return $this->change($db, $ids, false, false);
    }
    public function sync(
        \Illuminate\Database\Connection $db,
        keyset<T> $ids,
    ): Awaitable<void> {
        return $this->change($db, $ids, true, true);
    }
    public function toggle(
        \Illuminate\Database\Connection $db,
        keyset<T> $ids,
    ): Awaitable<void> {
        return $this->change($db, $ids, true, false, true);
    }
    private async function change(
        \Illuminate\Database\Connection $db,
        keyset<T> $ids,
        bool $attach,
        bool $sync,
        bool $toggle = false,
    ): Awaitable<void> {
        await $db->transaction(
            async $tx ==> {
                $parent = \Hacklar\Sql::raw('SELECT ')
                    ->then(\Hacklar\Sql::identifier($this->ownerKey))
                    ->then(\Hacklar\Sql::raw(' FROM '))
                    ->then(\Hacklar\Sql::identifier($this->parentTable))
                    ->then(\Hacklar\Sql::raw(' WHERE '))
                    ->then(\Hacklar\Sql::compare(
                        $this->ownerKey,
                        \Hacklar\Comparison::EQ,
                        $this->owner,
                    ));
                if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
                    $parent = $parent->then(\Hacklar\Sql::raw(' FOR UPDATE'));
                invariant(
                    !C\is_empty((await $tx->execute($parent))['rows']),
                    'Parent record does not exist',
                );
                $where = \Hacklar\Sql::raw(' WHERE ')->then(
                    \Hacklar\Sql::compare(
                        $this->local,
                        \Hacklar\Comparison::EQ,
                        $this->owner,
                    ),
                );
                $discriminator = $this->discriminator;
                if ($discriminator is nonnull) {
                    list($column, $value) = $discriminator;
                    $where = $where->then(\Hacklar\Sql::raw(' AND '))
                        ->then(\Hacklar\Sql::compare(
                            $column,
                            \Hacklar\Comparison::EQ,
                            $value,
                        ));
                }
                $table = \Hacklar\Sql::identifier($this->table);
                $select = \Hacklar\Sql::raw('SELECT ')
                    ->then(\Hacklar\Sql::identifier($this->foreign))
                    ->then(\Hacklar\Sql::raw(' FROM '))
                    ->then($table)
                    ->then($where);
                if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
                    $select = $select->then(\Hacklar\Sql::raw(' FOR UPDATE'));
                $existing = keyset[];
                foreach ((await $tx->execute($select))['rows'] as $row)
                    $existing[] = ($this->decode)($row[$this->foreign] ?? null);
                $remove = vec[];
                foreach ($existing as $key) {
                    $wanted = C\contains($ids, $key);
                    if (
                        ($sync && !$wanted) ||
                        ((!$attach || $toggle) && $wanted)
                    )
                        $remove[] = $key;
                }
                foreach (\HH\Lib\Vec\chunk($remove, 250) as $group)
                    await $tx->execute(
                        \Hacklar\Sql::raw('DELETE FROM ')->then($table)
                            ->then($where)
                            ->then(\Hacklar\Sql::raw(' AND '))
                            ->then(
                                \Hacklar\Sql::inList($this->foreign, $group),
                            ),
                    );
                if (!$attach) return;
                $rows = vec[];
                foreach ($ids as $key) {
                    if (C\contains($existing, $key)) continue;
                    $row = dict[
                        $this->local => $this->owner,
                        $this->foreign => $key,
                    ];
                    if ($discriminator is nonnull)
                        $row[$discriminator[0]] = $discriminator[1];
                    $rows[] = $row;
                }
                foreach (\HH\Lib\Vec\chunk($rows, 250) as $group)
                    await \Hacklar\Writes::insert($tx, $this->table, $group);
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }
}
