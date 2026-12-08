namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ListenerMakeCommandTest.php.
 *
 * handle() is async and takes mixed for an untyped listener, as Hack has
 * no object type. A queued listener implements ShouldQueue and carries a
 * JOB name; there is no InteractsWithQueue trait to use.
 */
final class ListenerMakeCommandTest extends TestCase {
    public async function testItCanGenerateListenerFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:listener', vec['FooListener']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Listeners;',
                'final class FooListener',
                'public async function handle(mixed $event): Awaitable<void>',
            ],
            'app/Listeners/FooListener.hack',
        );
        $this->assertFileNotContains(
            vec['implements ShouldQueue'],
            'app/Listeners/FooListener.hack',
        );
    }

    public async function testItCanGenerateListenerFileForEvent(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:listener',
                vec['FooListener', '--event=FooListenerCreated'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Listeners;',
                'use type App\Events\FooListenerCreated;',
                'final class FooListener',
                'public async function handle(FooListenerCreated $event)',
            ],
            'app/Listeners/FooListener.hack',
        );
    }

    public async function testItCanGenerateListenerFileForIlluminateEvent(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:listener',
                vec['FooListener', '--event=Illuminate\Auth\Events\Login'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Listeners;',
                'use type Illuminate\Auth\Events\Login;',
                'final class FooListener',
                'public async function handle(Login $event)',
            ],
            'app/Listeners/FooListener.hack',
        );
    }

    public async function testItCanGenerateQueuedListenerFile(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:listener',
                vec['FooListener', '--queued'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Listeners;',
                'use type Illuminate\Contracts\Queue\ShouldQueue;',
                'final class FooListener implements ShouldQueue',
                'public async function handle(mixed $event)',
            ],
            'app/Listeners/FooListener.hack',
        );
    }

    public async function testItCanGenerateQueuedListenerFileForEvent(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:listener',
                vec['FooListener', '--queued', '--event=FooListenerCreated'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Listeners;',
                'use type App\Events\FooListenerCreated;',
                'use type Illuminate\Contracts\Queue\ShouldQueue;',
                'final class FooListener implements ShouldQueue',
                'public async function handle(FooListenerCreated $event)',
            ],
            'app/Listeners/FooListener.hack',
        );
    }

    public async function testItCanGenerateQueuedListenerFileForIlluminateEvent(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:listener',
                vec[
                    'FooListener',
                    '--queued',
                    '--event=Illuminate\Auth\Events\Login',
                ],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Listeners;',
                'use type Illuminate\Auth\Events\Login;',
                'use type Illuminate\Contracts\Queue\ShouldQueue;',
                'final class FooListener implements ShouldQueue',
                'public async function handle(Login $event)',
            ],
            'app/Listeners/FooListener.hack',
        );
    }

    public async function testItCanGenerateQueuedListenerFileWithTest(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:listener', vec['FooListener', '--test']),
        );

        $this->assertFilenameExists('app/Listeners/FooListener.hack');
        $this->assertFilenameExists(
            'tests/Feature/Listeners/FooListenerTest.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_listener_make_command_test(
): Awaitable<void> {
    await (new ListenerMakeCommandTest())->run();
}
