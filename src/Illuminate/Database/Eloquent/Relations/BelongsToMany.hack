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
