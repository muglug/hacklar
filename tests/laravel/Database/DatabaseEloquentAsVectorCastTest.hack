namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Casts\AsVector;
use type Illuminate\Support\Collection;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentAsVectorCastTest.php.
 *
 * MariaDB's binary vectors and PostgreSQL are not supported drivers, so
 * the vector is stored as JSON text, as Laravel does for PostgreSQL. The
 * caster is exercised directly; a null column reads as an empty vec.
 *
 * Left out: the MariaDB binary and vec_fromtext cases
 * (testGetDecodesBinaryVector*, testSetOnMariaDbWrapsVectorInVecFromText,
 * testVectorCanBeReadBackBeforeSavingOnMariaDb), and
 * testSetRejectsNonArrayValues, which the vec<float> type enforces.
 */
final class DatabaseEloquentAsVectorCastTest extends TestCase {
    public function testGetDecodesTextVector(): void {
        self::assertSame(
            vec[0.5, -1.25, 3.0],
            AsVector::castUsing(vec[])->get('[0.5,-1.25,3]'),
        );
    }

    public function testGetReturnsNullForNullValue(): void {
        self::assertSame(vec[], AsVector::castUsing(vec[])->get(null));
    }

    public function testSetOnPostgresStoresJson(): void {
        self::assertSame(
            '[0.5,-1.25,3.75]',
            AsVector::castUsing(vec[])->set(vec[0.5, -1.25, 3.75]),
        );
    }

    public function testSetAcceptsArrayable(): void {
        $values = new Collection(vec[1.0, 2.5]);
        self::assertSame(
            '[1.0,2.5]',
            AsVector::castUsing(vec[])->set(vec($values->all())),
        );
    }

    public function testVectorCanBeReadBackBeforeSavingOnPostgres(): void {
        $cast = AsVector::castUsing(vec[]);
        self::assertSame(
            vec[0.5, -1.25, 3.75],
            $cast->get($cast->set(vec[0.5, -1.25, 3.75])),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_as_vector_cast_test(
): Awaitable<void> {
    await (new DatabaseEloquentAsVectorCastTest())->run();
}
