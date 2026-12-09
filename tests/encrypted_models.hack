namespace Hacklar\Test;

use namespace Hacklar;
use namespace App\Models;

<<__EntryPoint>>
async function encrypted_models_test(): Awaitable<void> {
    $connection = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
        ? \App\connect()
        : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    $db = await $connection;
    try {
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE secrets (secret_key VARCHAR(190) PRIMARY KEY, contents TEXT NOT NULL, labels TEXT, metadata TEXT)',
        ));
        $written = await Models\Secrets::insert(
            shape(
                'secret_key' => 'one',
                'contents' => 'private',
                'labels' => vec['a'],
                'metadata' => dict['a' => vec[2]],
            ),
            $db,
        );
        invariant($written === 1, "Expected affected rows");
        $select = Hacklar\Sql::raw(
            'SELECT contents, labels, metadata FROM secrets WHERE secret_key = ',
        )->then(Hacklar\Sql::value('one'));
        $raw = (await $db->execute($select))['rows'][0];
        $ciphertext = $raw['contents'] ?? null;
        invariant(
            $ciphertext is string && $ciphertext !== 'private',
            'Raw storage contains ciphertext',
        );
        $one = (await Models\Secrets::findRow('one', $db)) as nonnull;
        invariant(
            $one['contents'] === 'private' &&
                $one['labels'] === vec['a'] &&
                $one['metadata'] === dict['a' => vec[2]],
            'Typed hydration',
        );
        $written = await Models\Secrets::insertMany(
            vec[
                shape('secret_key' => 'two', 'contents' => 'b'),
                shape('secret_key' => 'three', 'contents' => 'c'),
            ],
            $db,
        );
        invariant($written === 2, "Expected affected rows");
        $written = await Models\Secrets::upsert(
            shape('secret_key' => 'one', 'contents' => 'insert'),
            shape('contents' => 'changed'),
            $db,
        );
        invariant($written >= 1, "Expected affected rows");
        $query = Models\Secrets::query($db)->where(#secret_key, 'one');
        invariant(
            (await (clone $query)->getSecretValue())[0]['contents'] ===
                'changed',
            'Projection after upsert',
        );
        $changed = await (clone $query)->update(
            shape('contents' => 'updated', 'metadata' => null),
        );
        invariant($changed === 1, 'Updated one row');
        invariant(
            (await (clone $query)->pluck(#contents)) === vec['updated'],
            'Encrypted pluck',
        );
        $old = new \Illuminate\Encryption\Encrypter(
            'fedcba9876543210fedcba9876543210',
            Hacklar\Cipher::AES256CBC,
        );
        await $db->execute(
            Hacklar\Sql::raw('UPDATE secrets SET contents = ')
                ->then(Hacklar\Sql::value($old->encryptString('legacy')))
                ->then(Hacklar\Sql::raw(' WHERE secret_key = '))
                ->then(Hacklar\Sql::value('one')),
        );
        invariant(
            await Models\Secrets::rotateEncryption($db, 'one'),
            'Legacy value rotated',
        );
        invariant(
            !(await Models\Secrets::rotateEncryption($db, 'one')),
            'Rotation idempotent',
        );
        $rotated = (await $db->execute($select))['rows'][0];
        invariant(
            ($rotated['labels'] ?? null) === ($raw['labels'] ?? null) &&
                ($rotated['metadata'] ?? null) is null,
            'Rotation preserves current values and NULL',
        );
        $current = new \Illuminate\Encryption\Encrypter(
            '0123456789abcdef0123456789abcdef',
            Hacklar\Cipher::AES256CBC,
        );
        invariant(
            $current->decryptString(
                ($rotated['contents'] ?? null) as string,
            ) ===
                'legacy',
            'Rotated to active key',
        );
        await Models\Secrets::query($db)->chunkById(1, async ($rows, $_) ==> {
            invariant(
                $rows[0]->getAttribute(#contents) !== '',
                'Decrypted chunk',
            );
            return true;
        });
        invariant(
            (await (clone $query)->delete()) === 1,
            'Delete selected secret',
        );
        await Models\Secrets::insert(shape('contents' => 'generated'), $db);
        $keys = await Models\Secrets::query($db)->pluck(#secret_key);
        invariant(
            \HH\Lib\C\any(
                $keys,
                $key ==> \HH\Lib\Regex\matches(
                    $key,
                    re'/^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/D',
                ),
            ),
            'Generated model key',
        );
        invariant(
            \HH\Lib\Regex\matches(
                \Illuminate\Support\Str::uuid(),
                re'/^[0-9a-f-]{14}4[0-9a-f-]{4}[89ab][0-9a-f-]{16}$/D',
            ),
            'UUID4 format',
        );
        invariant(
            \HH\Lib\Str\starts_with(
                \Illuminate\Support\Str::uuid7(new \DateTimeImmutable('@0')),
                '00000000-0000-7',
            ) &&
                \HH\Lib\Str\starts_with(
                    \Illuminate\Support\Str::ulid(
                        \DateTimeImmutable::createFromFormat('U.u', '0.001000')
                            as \DateTimeImmutable,
                    ),
                    '0000000001',
                ) &&
                \HH\Lib\Str\length(\Illuminate\Support\Str::ulid()) === 26,
            'Time-ordered identifiers',
        );
        $attached = await Models\Secrets::create(
            shape(
                'contents' => 'instance secret',
                'labels' => vec['first'],
            ),
            $db,
        );
        invariant(
            $attached->exists &&
                $attached->getAttribute(#contents) === 'instance secret' &&
                $attached->getAttribute(#labels) === vec['first'],
            'Attached models decode encrypted attributes through typed getters',
        );
        $array = $attached->toArray();
        $ordinaryJson = \json_encode($attached);
        invariant(
            ($array['contents'] ?? null) === 'instance secret' &&
                ($array['labels'] ?? null) === vec['first'] &&
                $ordinaryJson === \json_encode($array),
            'Arrays and JSON apply encrypted casts, as Laravel serializes toArray()',
        );
        $previousKeys = \getenv('APP_PREVIOUS_KEYS');
        \putenv('APP_PREVIOUS_KEYS=');
        $attached->setAttribute(#contents, 'instance secret');
        invariant(
            $attached->isClean(vec['contents']),
            'Equivalent encrypted plaintext does not dirty an attribute',
        );
        \putenv(
            'APP_PREVIOUS_KEYS='.($previousKeys is string ? $previousKeys : ''),
        );
        if ($previousKeys is string && $previousKeys !== '') {
            $attached->setAttribute(#contents, 'instance secret');
            invariant(
                $attached->isDirty('contents'),
                'Previous encryption keys make newly encoded values dirty for rotation',
            );
        }
        $attached->setAttribute(#contents, 'changed secret')
            ->setAttribute(#labels, vec['second']);
        invariant(
            await $attached->save(),
            'Encrypted setters save on the instance',
        );
        $key = $attached->getAttribute(#secret_key);
        $reloaded = (await Models\Secrets::find($key, $db)) as nonnull;
        invariant(
            $reloaded->getAttribute(#contents) === 'changed secret' &&
                $reloaded->getAttribute(#labels) === vec['second'] &&
                $reloaded->isClean(),
            'Instance persistence writes encrypted storage and keeps typed values',
        );
        $batch = await Models\Secrets::query($db)->upsert(
            vec[
                shape('secret_key' => 'two', 'contents' => 'replacement'),
                shape('secret_key' => 'four', 'contents' => 'new secret'),
            ],
            vec[Models\SecretsFields::secret_key],
            vec[Models\SecretsFields::contents],
        );
        $contents = await Models\Secrets::query($db)
            ->whereIn(#secret_key, vec['four', 'two'])
            ->orderBy(#secret_key)
            ->pluck(#contents);
        $raw = await $db->execute(
            Hacklar\Sql::raw('SELECT contents FROM secrets WHERE secret_key = ')
                ->then(Hacklar\Sql::value('two')),
        );
        invariant(
            $batch >= 2 &&
                $contents === vec['new secret', 'replacement'] &&
                $current->decryptString(
                    ($raw['rows'][0]['contents'] ?? null) as string,
                ) ===
                    'replacement',
            'Batch conflicts copy the incoming ciphertext and encode inserted values',
        );
    } finally {
        await $db->close();
    }
}
