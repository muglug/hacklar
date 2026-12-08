namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ExceptionMakeCommandTest.php.
 *
 * Exceptions extend \Exception directly, as Hack needs no use statement
 * for a global class, and report() returns void.
 */
final class ExceptionMakeCommandTest extends TestCase {
    public async function testItCanGenerateExceptionFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:exception', vec['FooException']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Exceptions;',
                'final class FooException extends \Exception',
            ],
            'app/Exceptions/FooException.hack',
        );
        $this->assertFileNotContains(
            vec[
                'public function report()',
                'public function render(',
            ],
            'app/Exceptions/FooException.hack',
        );
    }

    public async function testItCanGenerateExceptionFileWithReportOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:exception',
                vec['FooException', '--report'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Exceptions;',
                'final class FooException extends \Exception',
                'public function report(): void',
            ],
            'app/Exceptions/FooException.hack',
        );
        $this->assertFileNotContains(
            vec['public function render('],
            'app/Exceptions/FooException.hack',
        );
    }

    public async function testItCanGenerateExceptionFileWithRenderOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:exception',
                vec['FooException', '--render'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Exceptions;',
                'final class FooException extends \Exception',
                'public function render(Request $request): Response',
            ],
            'app/Exceptions/FooException.hack',
        );
        $this->assertFileNotContains(
            vec['public function report()'],
            'app/Exceptions/FooException.hack',
        );
    }

    public async function testItCanGenerateExceptionFileWithReportAndRenderOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:exception',
                vec['FooException', '--report', '--render'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Exceptions;',
                'final class FooException extends \Exception',
                'public function render(Request $request): Response',
                'public function report(): void',
            ],
            'app/Exceptions/FooException.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_exception_make_command_test(
): Awaitable<void> {
    await (new ExceptionMakeCommandTest())->run();
}
