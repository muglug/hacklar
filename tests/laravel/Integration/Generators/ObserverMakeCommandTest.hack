namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ObserverMakeCommandTest.php.
 *
 * An observer for a model implements ModelObserverProvider, and its
 * handlers are static, as the model event registry calls them without
 * constructing the observer.
 */
final class ObserverMakeCommandTest extends TestCase {
    public async function testItCanGenerateObserverFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:observer', vec['FooObserver']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Observers;',
                'final class FooObserver',
            ],
            'app/Observers/FooObserver.hack',
        );
    }

    public async function testItCanGenerateObserverFileWithModel(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:observer',
                vec['FooObserver', '--model=Foo'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Observers;',
                'use type App\Models\Foo;',
                'final class FooObserver implements ModelObserverProvider',
                'public static function created(Foo $foo): void',
                'public static function updated(Foo $foo): void',
                'public static function deleted(Foo $foo): void',
                'public static function restored(Foo $foo): void',
                'public static function forceDeleted(Foo $foo): void',
            ],
            'app/Observers/FooObserver.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_observer_make_command_test(
): Awaitable<void> {
    await (new ObserverMakeCommandTest())->run();
}
