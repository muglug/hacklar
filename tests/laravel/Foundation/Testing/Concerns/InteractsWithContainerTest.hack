namespace Hacklar\Test\Laravel\Foundation\Testing\Concerns;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;

/**
 * Port of laravel/framework
 * tests/Foundation/Testing/Concerns/InteractsWithContainerTest.php.
 *
 * The container takes typed keys, so forgetMock() and instance() name the
 * binding by type argument. The stub's default binding is registered by
 * the test, as the container cannot build classes by reflection.
 *
 * Left out:
 * - The withoutVite/withVite, withoutMix/withMix and withoutDefer/withDefer
 *   cases: those fakes replace bindings this port does not make.
 *
 * Left out by name:
 * - withoutVite/withVite, withoutMix/withMix and withoutDefer fakes replace
 *   bindings this port does not make:
 *   testWithoutViteBindsEmptyHandlerAndReturnsInstance,
 *   testWithoutViteHandlesReactRefresh, testWithoutViteHandlesAsset,
 *   testWithViteRestoresOriginalHandlerAndReturnsInstance,
 *   testWithoutViteReturnsEmptyArrayForPreloadedAssets,
 *   testWithoutMixBindsEmptyHandlerAndReturnsInstance,
 *   testWithMixRestoresOriginalHandlerAndReturnsInstance, testWithoutDefer.
 */
final class InteractsWithContainerTest extends ApplicationTestCase {
    public function testForgetMock(): void {
        $this->app->bind<InstanceStub>($_ ==> new InstanceStub());
        $this->app->instance<InstanceStub>(new BarInstanceStub());
        self::assertSame('bar', $this->app->get<InstanceStub>()->execute());
        $this->forgetMock<InstanceStub>();
        self::assertSame('foo', $this->app->get<InstanceStub>()->execute());
    }

    public function testInstanceAndSwapReturnTheInstance(): void {
        $stub = new BarInstanceStub();
        self::assertSame($stub, $this->instance<InstanceStub>($stub));
        self::assertSame($stub, $this->app->get<InstanceStub>());
        $other = new InstanceStub();
        self::assertSame($other, $this->swap<InstanceStub>($other));
        self::assertSame($other, $this->app->get<InstanceStub>());
    }
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] The test overrides it. */
class InstanceStub {
    public function execute(): string {
        return 'foo';
    }
}

final class BarInstanceStub extends InstanceStub {
    <<__Override>>
    public function execute(): string {
        return 'bar';
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_interacts_with_container_test(
): Awaitable<void> {
    await (new InteractsWithContainerTest())->run();
}
