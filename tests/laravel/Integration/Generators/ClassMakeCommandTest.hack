namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ClassMakeCommandTest.php.
 *
 * Classes are final. An invokable class gets handle() in place of
 * __invoke(), as Hack has no invokable objects.
 */
final class ClassMakeCommandTest extends TestCase {
    public async function testItCanGenerateClassFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:class', vec['Reverb']));

        $this->assertFileContains(
            vec[
                'namespace App;',
                'final class Reverb',
                'public function __construct()',
            ],
            'app/Reverb.hack',
        );
    }

    public async function testItCanGenerateInvokableClassFile(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:class',
                vec['Notification', '--invokable'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App;',
                'final class Notification',
                'public function __construct()',
                'public function handle(): void',
            ],
            'app/Notification.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_class_make_command_test(
): Awaitable<void> {
    await (new ClassMakeCommandTest())->run();
}
