namespace Hacklar;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Contracts\Encryption\DecryptException;
abstract final class EncryptedColumns {
    public static function fields(
        dict<arraykey, mixed> $values,
        vec<string> $allowed,
        dict<string, string> $encrypted,
        \Illuminate\Encryption\Encrypter $crypt,
    ): dict<string, \HackCompat\Scalar> {
        foreach ($encrypted as $column => $kind) {
            $value = $values[$column] ?? null;
            if ($value is null) continue;
            if ($kind === 'string') {
                $plain = $value as string;
            } else {
                $error = null;
                $encoded = \json_encode_with_error($value, inout $error);
                invariant(
                    $error is null,
                    'Cannot encode encrypted column %s',
                    $column,
                );
                $plain = $encoded as string;
            }
            $values[$column] = $crypt->encryptString($plain);
        }
        return \Hacklar\Writes::fields($values, $allowed);
    }
    public static function json(string $plaintext): mixed {
        return \json_decode($plaintext, true, 512, \JSON_FB_HACK_ARRAYS);
    }

    // Lock the row while examining and replacing old ciphertext. Rotation never
    // rewrites a field already encrypted with the active key.
    public static async function rotate(
        \Illuminate\Database\Connection $db,
        \Illuminate\Encryption\Encrypter $crypt,
        string $table,
        dict<string, \HackCompat\Scalar> $keys,
        vec<string> $columns,
    ): Awaitable<bool> {
        invariant(!C\is_empty($keys), 'Rotation requires a primary key');
        $current = (clone $crypt)->previousKeys(vec[]);
        $matches = vec[];
        foreach ($keys as $key => $value)
            $matches[] =
                \Hacklar\Sql::compare($key, \Hacklar\Comparison::EQ, $value);
        $where =
            \Hacklar\Sql::raw(' WHERE ')->then(\Hacklar\Sql::allOf($matches));
        return await $db->transaction(
            async $tx ==> {
                $sql = \Hacklar\Sql::raw('SELECT ')->then(\Hacklar\Sql::join(
                    Vec\map(
                        $columns,
                        $column ==> \Hacklar\Sql::identifier($column),
                    ),
                    \Hacklar\Sql::raw(', '),
                ))
                    ->then(\Hacklar\Sql::raw(' FROM '))
                    ->then(\Hacklar\Sql::identifier($table))
                    ->then($where);
                if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
                    $sql = $sql->then(\Hacklar\Sql::raw(' FOR UPDATE'));
                $row = (await $tx->execute($sql))['rows'][0] ?? null;
                if ($row is null) return false;
                $updates = dict[];
                foreach ($columns as $column) {
                    $bytes = $row[$column] ?? null;
                    if ($bytes is null) continue;
                    $ciphertext = $bytes as string;
                    try {
                        $current->decryptString($ciphertext);
                    } catch (DecryptException $error) {
                        if (C\is_empty($crypt->getPreviousKeys())) throw $error;
                        $updates[$column] = $crypt->encryptString(
                            $crypt->decryptString($ciphertext),
                        );
                    }
                }
                if (C\is_empty($updates)) return false;
                await $tx->execute(
                    \Hacklar\Sql::raw('UPDATE ')
                        ->then(\Hacklar\Sql::identifier($table))
                        ->then(\Hacklar\Sql::raw(' SET '))
                        ->then(\Hacklar\Writes::assignments($updates))
                        ->then($where),
                );
                return true;
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }
}
