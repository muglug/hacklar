namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\C;
// Serialize changes through the parent row, including the first link.
final class BelongsToMany<T as arraykey> {
    public function __construct(
        private string $parent,
        private string $ownerKey,
        private arraykey $owner,
        private string $table,
        private string $local,
        private string $foreign,
        private (function(mixed): T) $decode,
        private ?(string, string) $discriminator = null,
    ) {}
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
                $parent = \Lara\Sql::raw('SELECT ')
                    ->then(\Lara\Sql::identifier($this->ownerKey))
                    ->then(\Lara\Sql::raw(' FROM '))
                    ->then(\Lara\Sql::identifier($this->parent))
                    ->then(\Lara\Sql::raw(' WHERE '))
                    ->then(\Lara\Sql::compare(
                        $this->ownerKey,
                        \Lara\Comparison::EQ,
                        $this->owner,
                    ));
                if ($tx->dialect() === \Lara\Dialect::MYSQL)
                    $parent = $parent->then(\Lara\Sql::raw(' FOR UPDATE'));
                invariant(
                    !C\is_empty((await $tx->execute($parent))['rows']),
                    'Parent record does not exist',
                );
                $where = \Lara\Sql::raw(' WHERE ')->then(
                    \Lara\Sql::compare(
                        $this->local,
                        \Lara\Comparison::EQ,
                        $this->owner,
                    ),
                );
                $discriminator = $this->discriminator;
                if ($discriminator is nonnull) {
                    list($column, $value) = $discriminator;
                    $where = $where->then(\Lara\Sql::raw(' AND '))
                        ->then(\Lara\Sql::compare(
                            $column,
                            \Lara\Comparison::EQ,
                            $value,
                        ));
                }
                $table = \Lara\Sql::identifier($this->table);
                $select = \Lara\Sql::raw('SELECT ')
                    ->then(\Lara\Sql::identifier($this->foreign))
                    ->then(\Lara\Sql::raw(' FROM '))
                    ->then($table)
                    ->then($where);
                if ($tx->dialect() === \Lara\Dialect::MYSQL)
                    $select = $select->then(\Lara\Sql::raw(' FOR UPDATE'));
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
                        \Lara\Sql::raw('DELETE FROM ')->then($table)
                            ->then($where)
                            ->then(\Lara\Sql::raw(' AND '))
                            ->then(\Lara\Sql::inList($this->foreign, $group)),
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
                    await \Lara\Writes::insert($tx, $this->table, $group);
            },
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
    }
}
