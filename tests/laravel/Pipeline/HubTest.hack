namespace Hacklar\Test\Laravel\Pipeline;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Pipeline\{Hub, Pipeline};

/**
 * Port of laravel/framework tests/Pipeline/HubTest.php.
 *
 * Pipelines are async, so each named pipeline returns the Awaitable of
 * thenReturn() and pipe() is awaited.
 */
final class HubTest extends TestCase {
    private ?Hub $hub = null;

    <<__Override>>
    protected function setUp(): void {
        $this->hub = new Hub(new Container());
    }

    private function hub(): Hub {
        return $this->hub as nonnull;
    }

    public async function testPipeSendsObjectThroughDefaultPipeline(
    ): Awaitable<void> {
        $this->hub()->defaults(
            (Pipeline<mixed, mixed> $pipeline, mixed $object) ==>
                $pipeline->send($object)->through(vec[])->thenReturn(),
        );

        self::assertSame('foo', await $this->hub()->pipe('foo'));
    }

    public async function testPipeSendsObjectThroughNamedPipeline(
    ): Awaitable<void> {
        $this->hub()->pipeline(
            'named',
            (Pipeline<mixed, mixed> $pipeline, mixed $object) ==>
                $pipeline->send($object)->through(vec[])->thenReturn(),
        );

        self::assertSame('foo', await $this->hub()->pipe('foo', 'named'));
    }

    public async function testPipeThrowsExceptionForUndefinedPipeline(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $this->hub()->pipe('foo', 'missing'),
            'Pipeline [missing] is not defined.',
        );
    }
}

<<__EntryPoint>>
async function laravel_pipeline_hub_test(): Awaitable<void> {
    await (new HubTest())->run();
}
