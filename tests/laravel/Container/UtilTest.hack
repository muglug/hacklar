namespace Hacklar\Test\Laravel\Container;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Util;

/**
 * Port of laravel/framework tests/Container/UtilTest.php.
 *
 * testUnwrapIfClosure is left out with Util::unwrapIfClosure(), which
 * would need to call a closure of unknown signature. stdClass becomes a
 * small class, and the serialize round trip is dropped.
 */
final class UtilTest extends TestCase {
    public function testArrayWrap(): void {
        $string = 'a';
        $array = vec['a'];
        $object = new UtilValue('a');
        self::assertEquals(vec['a'], Util::arrayWrap($string));
        self::assertEquals($array, Util::arrayWrap($array));
        self::assertEquals(vec[$object], Util::arrayWrap($object));
        self::assertSame(vec[], Util::arrayWrap(null));
        self::assertEquals(vec[null], Util::arrayWrap(vec[null]));
        self::assertEquals(vec[null, null], Util::arrayWrap(vec[null, null]));
        self::assertEquals(vec[''], Util::arrayWrap(''));
        self::assertEquals(vec[''], Util::arrayWrap(vec['']));
        self::assertEquals(vec[false], Util::arrayWrap(false));
        self::assertEquals(vec[false], Util::arrayWrap(vec[false]));
        self::assertEquals(vec[0], Util::arrayWrap(0));

        self::assertSame($object, Util::arrayWrap($object)[0]);
    }

    public function testGetParameterClassName(): void {
        $parameter = new \ReflectionParameter((UtilValue $_foo) ==> {}, 0);
        self::assertSame(
            UtilValue::class,
            Util::getParameterClassName($parameter),
        );

        $parameter = new \ReflectionParameter((string $_foo) ==> {}, 0);
        self::assertNull(Util::getParameterClassName($parameter));
    }
}

final class UtilValue {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Mirrors Laravel's stdClass value. */
        public string $value,
    ) {}
}

<<__EntryPoint>>
async function laravel_container_util_test(): Awaitable<void> {
    await (new UtilTest())->run();
}
