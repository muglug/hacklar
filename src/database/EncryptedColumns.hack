namespace Lara;

use namespace HH\Lib\{C, Vec};

abstract final class EncryptedColumns {
  public static function fields(
    dict<arraykey, mixed> $values,
    vec<string> $allowed,
    dict<string, string> $encrypted,
    Encrypter $crypt,
  ): dict<string, Scalar> {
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
      $values[$column] = $crypt->encrypt($plain);
    }
    return Writes::fields($values, $allowed);
  }
  public static function json(string $plaintext): mixed {
    return \json_decode($plaintext, true, 512, \JSON_FB_HACK_ARRAYS);
  }

  // Lock the row while examining and replacing old ciphertext. Rotation never
  // rewrites a field already encrypted with the active key.
  public static async function rotate(
    Database $db,
    Encrypter $crypt,
    string $table,
    dict<string, Scalar> $keys,
    vec<string> $columns,
  ): Awaitable<bool> {
    invariant(!C\is_empty($keys), 'Rotation requires a primary key');
    $matches = vec[];
    foreach ($keys as $key => $value)
      $matches[] = Sql::compare($key, Comparison::EQ, $value);
    $where = Sql::raw(' WHERE ')->then(Sql::allOf($matches));
    return await $db->transaction(
      async $tx ==> {
        $sql = Sql::raw('SELECT ')->then(Sql::join(
          Vec\map($columns, $column ==> Sql::identifier($column)),
          Sql::raw(', '),
        ))
          ->then(Sql::raw(' FROM '))
          ->then(Sql::identifier($table))
          ->then($where);
        if ($tx->dialect() === Dialect::MYSQL)
          $sql = $sql->then(Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($sql))['rows'][0] ?? null;
        if ($row is null) return false;
        $updates = dict[];
        foreach ($columns as $column) {
          $bytes = $row[$column] ?? null;
          if ($bytes is null) continue;
          $decoded = $crypt->decryptWithKey($bytes as string);
          if ($decoded['previous'])
            $updates[$column] = $crypt->encrypt($decoded['value']);
        }
        if (C\is_empty($updates)) return false;
        await $tx->execute(
          Sql::raw('UPDATE ')->then(Sql::identifier($table))
            ->then(Sql::raw(' SET '))
            ->then(Writes::assignments($updates))
            ->then($where),
        );
        return true;
      },
      $db->dialect() === Dialect::SQLITE,
    );
  }
}
