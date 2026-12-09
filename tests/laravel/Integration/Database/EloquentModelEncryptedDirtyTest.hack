namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Encryption\Encrypter;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelEncryptedDirtyTest.php.
 *
 * EncryptedDirtyAttributeCast becomes the generated DbtEncCast, whose
 * encrypted columns come from the schema: secret is an encrypted string,
 * secret_object an encrypted object, and secret_collection and
 * secret_array_object (Laravel's AsEncryptedArrayObject) encrypted lists.
 * config('app.key') and config('app.previous_keys') with
 * Model::$encrypter = null become Model::encryptUsing() with an
 * Encrypter built from those keys.
 */
final class EloquentModelEncryptedDirtyTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Model::encryptUsing(null);
    }

    public async function testDirtyAttributeBehaviorWithNoPreviousKeys(
    ): Awaitable<void> {
        Model::encryptUsing(new Encrypter(Str\repeat('a', 32), 'aes-256-cbc'));
        $model = await self::model(shape(
            'secret' => 'some-secret',
            'secret_array_object' => vec[1, 2, 3],
        ));
        $model->syncOriginal();

        self::assertFalse($model->isDirty('secret'));
        self::assertFalse($model->isDirty('secret_array_object'));

        $model->setAttribute(#secret, 'some-secret');
        $model->setAttribute(#secret_array_object, vec[1, 2, 3]);

        self::assertFalse($model->isDirty('secret'));
        self::assertFalse($model->isDirty('secret_array_object'));

        $model->setAttribute(#secret, 'some-other-secret');
        $model->setAttribute(#secret_array_object, vec[4, 5, 6]);

        self::assertTrue($model->isDirty('secret'));
        self::assertTrue($model->isDirty('secret_array_object'));
    }

    public async function testEncryptedObjectAndCollectionAttributesAreNotDirtyWhenSetToTheSameValue(
    ): Awaitable<void> {
        Model::encryptUsing(new Encrypter(Str\repeat('a', 32), 'aes-256-cbc'));
        $model = await self::model(shape(
            'secret_object' => dict['name' => 'Taylor'],
            'secret_collection' => vec[1, 2, 3],
        ));
        $model->syncOriginal();

        $model->setAttribute(#secret_object, dict['name' => 'Taylor']);
        $model->setAttribute(#secret_collection, vec[1, 2, 3]);

        self::assertFalse($model->isDirty('secret_object'));
        self::assertFalse($model->isDirty('secret_collection'));

        $model->setAttribute(#secret_object, dict['name' => 'Otwell']);
        $model->setAttribute(#secret_collection, vec[4, 5, 6]);

        self::assertTrue($model->isDirty('secret_object'));
        self::assertTrue($model->isDirty('secret_collection'));

        $model = await self::model(shape(
            'secret_object' => null,
            'secret_collection' => null,
        ));
        $model->syncOriginal();

        $model->setAttribute(#secret_object, dict['name' => 'Taylor']);
        $model->setAttribute(#secret_collection, vec[1, 2, 3]);

        self::assertTrue($model->isDirty('secret_object'));
        self::assertTrue($model->isDirty('secret_collection'));
    }

    public async function testDirtyAttributeBehaviorWithPreviousKeys(
    ): Awaitable<void> {
        Model::encryptUsing(
            (new Encrypter(Str\repeat('a', 32), 'aes-256-cbc'))
                ->previousKeys(vec[Str\repeat('b', 32)]),
        );
        $model = await self::model(shape(
            'secret' => 'some-secret',
            'secret_array_object' => vec[1, 2, 3],
        ));
        $model->syncOriginal();

        self::assertFalse($model->isDirty('secret'));
        self::assertFalse($model->isDirty('secret_array_object'));

        $model->setAttribute(#secret, 'some-secret');
        $model->setAttribute(#secret_array_object, vec[1, 2, 3]);

        // Encrypted attributes should always be considered dirty if updated
        // in any way because of rotatable encryption keys...
        self::assertTrue($model->isDirty('secret'));
        self::assertTrue($model->isDirty('secret_array_object'));

        $model->setAttribute(#secret, 'some-other-secret');
        $model->setAttribute(#secret_array_object, vec[4, 5, 6]);

        self::assertTrue($model->isDirty('secret'));
        self::assertTrue($model->isDirty('secret_array_object'));
    }

    private static async function model(
        Models\DbtEncCastInsert $attributes,
    ): Awaitable<Models\DbtEncCast> {
        return new Models\DbtEncCast(
            await SQLiteConnector::open(':memory:'),
            $attributes,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_encrypted_dirty_test(
): Awaitable<void> {
    await (new EloquentModelEncryptedDirtyTest())->run();
}
