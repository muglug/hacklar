namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\ClassMorphViolationException;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentStrictMorphsTest.php.
 *
 * The model is the generated DbtOfRole fixture and the custom pivot the
 * generated DbtOfRoleUser pivot model.
 *
 * Left out:
 * - testMapIgnoreGenericPivotClass: Pivot is the abstract base of the
 *   generated pivot models, so there is no generic pivot instance.
 * - testMorphToLazyLoadingThrowsWhenTypeNotInMorphMapAndRequireMorphMapIsOn:
 *   generated morphTo relations resolve their declared targets, not class
 *   names from the type column.
 */
final class DatabaseEloquentStrictMorphsTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Relation::requireMorphMap();
    }

    <<__Override>>
    protected function tearDown(): void {
        Relation::morphMap(dict[], false);
        Relation::requireMorphMap(false);
    }

    public async function testStrictModeThrowsAnExceptionOnClassMap(
    ): Awaitable<void> {
        $model = new Models\DbtOfRole(await belongs_to_many_database());

        self::assertThrows(
            ClassMorphViolationException::class,
            () ==> $model->getMorphClass(),
        );
    }

    public async function testStrictModeDoesNotThrowExceptionWhenMorphMap(
    ): Awaitable<void> {
        $model = new Models\DbtOfRole(await belongs_to_many_database());
        Relation::morphMap(dict['test' => Models\DbtOfRole::class]);

        self::assertSame('test', $model->getMorphClass());
    }

    public async function testMapsCanBeEnforcedInOneMethod(): Awaitable<void> {
        $model = new Models\DbtOfRole(await belongs_to_many_database());
        Relation::requireMorphMap(false);
        Relation::enforceMorphMap(dict['test' => Models\DbtOfRole::class]);

        self::assertSame('test', $model->getMorphClass());
    }

    public async function testMapCanBeEnforcedToCustomPivotClass(
    ): Awaitable<void> {
        $pivot = new Models\DbtOfRoleUser(await belongs_to_many_database());

        self::assertThrows(
            ClassMorphViolationException::class,
            () ==> $pivot->getMorphClass(),
        );
    }

    public function testGetActualClassNameForMorphReturnsMappedClassWhenRequireMorphMapIsOn(
    ): void {
        Relation::morphMap(dict['test' => Models\DbtOfRole::class]);

        self::assertSame(
            Models\DbtOfRole::class,
            Model::getActualClassNameForMorph('test'),
        );
    }

    public function testGetActualClassNameForMorphThrowsWhenTypeNotInMorphMapAndRequireMorphMapIsOn(
    ): void {
        self::assertThrows(
            ClassMorphViolationException::class,
            () ==> Model::getActualClassNameForMorph('not-in-morph-map'),
        );
    }

    public function testGetActualClassNameForMorphFallsBackToRawStringWhenRequireMorphMapIsOff(
    ): void {
        Relation::requireMorphMap(false);

        self::assertSame(
            Models\DbtOfRole::class,
            Model::getActualClassNameForMorph(nameof Models\DbtOfRole),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_strict_morphs_test(): Awaitable<void> {
    await (new DatabaseEloquentStrictMorphsTest())->run();
}
