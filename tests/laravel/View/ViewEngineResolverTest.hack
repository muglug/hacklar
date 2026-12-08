namespace Hacklar\Test\Laravel\View;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\View\Engines\{EngineResolver, FileEngine};

/**
 * Port of laravel/framework tests/View/ViewEngineResolverTest.php.
 *
 * Resolvers return an Engine, so the stdClass the PHP test registers is a
 * FileEngine, and identity is compared with assertSame rather than
 * spl_object_id. Nothing is left out.
 */
final class ViewEngineResolverTest extends TestCase {
    public function testResolversMayBeResolved(): void {
        $resolver = new EngineResolver();
        $resolver->register(
            'foo',
            () ==> new FileEngine(new \Illuminate\Filesystem\Filesystem()),
        );
        $result = $resolver->resolve('foo');

        self::assertSame($result, $resolver->resolve('foo'));
    }

    public function testResolverThrowsExceptionOnUnknownEngine(): void {
        $resolver = new EngineResolver();
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $resolver->resolve('foo'),
        );
    }
}

<<__EntryPoint>>
async function laravel_view_engine_resolver_test(): Awaitable<void> {
    await (new ViewEngineResolverTest())->run();
}
