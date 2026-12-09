namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Encryption\Encrypter;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelEncryptedCastingTest.php.
 *
 * EncryptedCast becomes the generated DbtEncCast over in-memory SQLite.
 * Its encrypted columns and their codecs come from the schema
 * (tests/fixtures/relations/dbt_enc_casts.json): secret is an encrypted
 * string, secret_array, secret_json and secret_object encrypted objects
 * (dicts) and secret_collection an encrypted list (a vec).
 *
 * Hack-forced differences:
 * - Laravel swaps the Crypt facade for a test double that expects each
 *   encrypt() and decrypt() call and returns canned ciphertext. Here
 *   Model::encryptUsing() sets a real Encrypter, and each test checks
 *   that the stored column is ciphertext whose decrypted payload is the
 *   one Laravel's double expects ('{"key1":"value1"}' for the JSON casts).
 * - Encrypted objects decode to dicts, not stdClass, and the encrypted
 *   collection column holds a list, so testCollectionIsCastable stores
 *   vec['value1'] where Laravel stores a keyed Collection.
 *
 * Left out:
 * - testJsonAttributeIsCastable, testAsEncryptedArrayObjectJsonAttributeIsCastable
 *   and testAsEncryptedCollectionJsonAttributeIsCastable: fill() with a
 *   'column->key' JSON path is not ported; fills take the typed shape.
 * - testAsEncryptedCollection, testAsEncryptedCollectionMap and
 *   testAsEncryptedArrayObject: AsEncryptedCollection and
 *   AsEncryptedArrayObject are cast classes merged in at runtime, while a
 *   column's encryption codec is fixed by its schema here.
 */
final class EloquentModelEncryptedCastingTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Model::encryptUsing(self::encrypter('a'));
    }

    <<__Override>>
    protected function tearDown(): void {
        Model::encryptUsing(null);
    }

    public async function testStringsAreCastable(): Awaitable<void> {
        $db = await self::db();
        $subject = await Models\DbtEncCast::create(
            $db,
            shape('secret' => 'this is a secret string'),
        );

        self::assertSame(
            'this is a secret string',
            $subject->getAttribute(#secret),
        );
        self::assertSame(
            'this is a secret string',
            await self::stored($db, $subject->id, 'secret'),
        );
    }

    public async function testArraysAreCastable(): Awaitable<void> {
        $db = await self::db();
        $subject = await Models\DbtEncCast::create(
            $db,
            shape('secret_array' => dict['key1' => 'value1']),
        );

        self::assertSame(
            dict['key1' => 'value1'],
            $subject->getAttribute(#secret_array),
        );
        self::assertSame(
            '{"key1":"value1"}',
            await self::stored($db, $subject->id, 'secret_array'),
        );
    }

    public async function testJsonIsCastable(): Awaitable<void> {
        $db = await self::db();
        $subject = await Models\DbtEncCast::create(
            $db,
            shape('secret_json' => dict['key1' => 'value1']),
        );

        self::assertSame(
            dict['key1' => 'value1'],
            $subject->getAttribute(#secret_json),
        );
        self::assertSame(
            '{"key1":"value1"}',
            await self::stored($db, $subject->id, 'secret_json'),
        );
    }

    public async function testObjectIsCastable(): Awaitable<void> {
        $db = await self::db();
        $object = await Models\DbtEncCast::create(
            $db,
            shape('secret_object' => dict['key1' => 'value1']),
        );

        $value = $object->getAttribute(#secret_object);
        self::assertSame('value1', $value['key1'] ?? null);
        self::assertSame(
            '{"key1":"value1"}',
            await self::stored($db, $object->id, 'secret_object'),
        );
    }

    public async function testCollectionIsCastable(): Awaitable<void> {
        $db = await self::db();
        $subject = await Models\DbtEncCast::create(
            $db,
            shape('secret_collection' => vec['value1']),
        );

        self::assertSame(
            vec['value1'],
            $subject->getAttribute(#secret_collection),
        );
        self::assertSame(
            '["value1"]',
            await self::stored($db, $subject->id, 'secret_collection'),
        );
    }

    public async function testCustomEncrypterCanBeSpecified(): Awaitable<void> {
        $db = await self::db();
        $customEncrypter = self::encrypter('c');

        Model::encryptUsing($customEncrypter);

        self::assertSame($customEncrypter, Model::currentEncrypter());

        $subject = await Models\DbtEncCast::create(
            $db,
            shape('secret' => 'this is a secret string'),
        );

        self::assertSame(
            'this is a secret string',
            $subject->getAttribute(#secret),
        );
        $ciphertext = await self::ciphertext($db, $subject->id, 'secret');
        self::assertSame(
            'this is a secret string',
            $customEncrypter->decryptString($ciphertext),
        );
        self::assertThrows(
            \Illuminate\Contracts\Encryption\DecryptException::class,
            () ==> self::encrypter('a')->decryptString($ciphertext),
        );
    }

    private static function encrypter(string $fill): Encrypter {
        return new Encrypter(Str\repeat($fill, 32), 'aes-256-cbc');
    }

    // The stored ciphertext, decrypted with the model's encrypter.
    private static async function stored(
        Connection $db,
        int $id,
        string $column,
    ): Awaitable<string> {
        $ciphertext = await self::ciphertext($db, $id, $column);
        self::assertNotSame('', $ciphertext);
        return Model::currentEncrypter()->decryptString($ciphertext);
    }

    private static async function ciphertext(
        Connection $db,
        int $id,
        string $column,
    ): Awaitable<string> {
        $row = await $db->selectOne(
            Sql::raw('SELECT * FROM dbt_enc_casts WHERE id = ')
                ->then(Sql::value($id)),
        );
        return (string)($row[$column] ?? '');
    }

    private static async function db(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_enc_casts (id INTEGER PRIMARY KEY AUTOINCREMENT, secret VARCHAR(1000) NULL, secret_array TEXT NULL, secret_json TEXT NULL, secret_object TEXT NULL, secret_collection TEXT NULL, secret_array_object TEXT NULL)',
        ));
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_encrypted_casting_test(
): Awaitable<void> {
    await (new EloquentModelEncryptedCastingTest())->run();
}
