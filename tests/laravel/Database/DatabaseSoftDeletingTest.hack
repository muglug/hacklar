namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseSoftDeletingTest.php.
 *
 * SoftDeletingModel becomes the soft-deleting fixture DbtUpdate4, whose
 * DATETIME deleted_at column casts to datetime. The anonymous subclasses
 * that override the cast become named subclasses overriding casts(); the
 * cast value is read from attributesToArray(), as typed models keep the
 * stored string in the property. deleted_at is not fillable on the
 * fixture, so it is set with setAttribute().
 *
 * Left out:
 * - testDeletedAtIsCastToCarbonInstance: there is no Carbon; the datetime
 *   cast exports an ISO timestamp, checked instead.
 * - testExistingMutatorOverridesAddedDateCast: get<Name>Attribute()
 *   mutators are PHP magic; accessors are attributeAccessors() here.
 */
final class DatabaseSoftDeletingTest extends TestCase {
    public async function testDeletedAtIsAddedToCastsAsDefaultType(
    ): Awaitable<void> {
        $model = new Models\DbtUpdate4(await integration_database());

        self::assertArrayHasKey('deleted_at', $model->getCasts());
        self::assertSame('datetime', $model->getCasts()['deleted_at'] ?? null);
    }

    public async function testDeletedAtIsCastToADate(): Awaitable<void> {
        $model = new Models\DbtUpdate4(await integration_database());
        $model->setAttribute(#deleted_at, '2018-12-29 13:59:39');

        self::assertStringStartsWith(
            '2018-12-29T13:59:39',
            (string)($model->attributesToArray()['deleted_at'] ?? ''),
        );
    }

    public async function testExistingCastOverridesAddedDateCast(
    ): Awaitable<void> {
        $model = new DbtBoolDeletedAt(await integration_database());
        $model->setAttribute(#deleted_at, '2018-12-29 13:59:39');

        self::assertTrue($model->attributesToArray()['deleted_at'] ?? null);
    }

    public async function testCastingToStringOverridesAutomaticDateCastingToRetainPreviousBehaviour(
    ): Awaitable<void> {
        $model = new DbtStringDeletedAt(await integration_database());
        $model->setAttribute(#deleted_at, '2018-12-29 13:59:39');

        self::assertSame(
            '2018-12-29 13:59:39',
            $model->attributesToArray()['deleted_at'] ?? null,
        );
    }
}

final class DbtBoolDeletedAt extends Models\DbtUpdate4 {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict['deleted_at' => 'bool'];
    }
}

final class DbtStringDeletedAt extends Models\DbtUpdate4 {
    <<__Override>>
    protected function casts(): dict<string, string> {
        return dict['deleted_at' => 'string'];
    }
}

<<__EntryPoint>>
async function laravel_database_soft_deleting_test(): Awaitable<void> {
    await (new DatabaseSoftDeletingTest())->run();
}
