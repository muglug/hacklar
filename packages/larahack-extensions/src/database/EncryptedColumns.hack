namespace Lara;

use namespace HH\Lib\{C, Vec};
abstract final class EncryptedColumns {
  public static function fields(
    dict<arraykey, mixed> $values,
    vec<string> $allowed,
    dict<string, string> $encrypted,
    \Illuminate\Encryption\Encrypter $crypt,
  ): dict<string, \Lara\Scalar> {
    foreach ($encrypted as $column => $kind) {
      $value = $values[$column] ?? null;
      if ($value is null) continue;
      if ($kind === 'string') {
        $plain = $value as string;
      } else {
        $error = null;
        $encoded = \json_encode_with_error($value, inout $error);
        invariant($error is null, 'Cannot encode encrypted column %s', $column);
        $plain = $encoded as string;
      }
      $values[$column] = $crypt->encryptString($plain);
    }
    return \Lara\Writes::fields($values, $allowed);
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
    dict<string, \Lara\Scalar> $keys,
    vec<string> $columns,
  ): Awaitable<bool> {
    invariant(!C\is_empty($keys), 'Rotation requires a primary key');
    $matches = vec[];
    foreach ($keys as $key => $value)
      $matches[] = \Lara\Sql::compare($key, \Lara\Comparison::EQ, $value);
    $where = \Lara\Sql::raw(' WHERE ')->then(\Lara\Sql::allOf($matches));
    return await $db->transaction(
      async $tx ==> {
        $sql = \Lara\Sql::raw('SELECT ')->then(\Lara\Sql::join(
          Vec\map($columns, $column ==> \Lara\Sql::identifier($column)),
          \Lara\Sql::raw(', '),
        ))
          ->then(\Lara\Sql::raw(' FROM '))
          ->then(\Lara\Sql::identifier($table))
          ->then($where);
        if ($tx->dialect() === \Lara\Dialect::MYSQL)
          $sql = $sql->then(\Lara\Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($sql))['rows'][0] ?? null;
        if ($row is null) return false;
        $updates = dict[];
        foreach ($columns as $column) {
          $bytes = $row[$column] ?? null;
          if ($bytes is null) continue;
          $decoded = $crypt->decryptWithKey($bytes as string);
          if ($decoded['previous'])
            $updates[$column] = $crypt->encryptString($decoded['value']);
        }
        if (C\is_empty($updates)) return false;
        await $tx->execute(
          \Lara\Sql::raw('UPDATE ')->then(\Lara\Sql::identifier($table))
            ->then(\Lara\Sql::raw(' SET '))
            ->then(\Lara\Writes::assignments($updates))
            ->then($where),
        );
        return true;
      },
      1,
      $db->dialect() === \Lara\Dialect::SQLITE,
    );
  }
}
