namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/CastMakeCommandTest.php.
 *
 * Casts implement the typed CastsAttributes<TGet, TSet> contract, whose
 * get() and set() take the value only. --inbound writes a cast whose get()
 * passes the value through, as Hack has no CastsInboundAttributes.
 */
final class CastMakeCommandTest extends TestCase {
    public async function testItCanGenerateCastFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:cast', vec['Foo']));

        $this->assertFileContains(
            vec[
                'namespace App\Casts;',
                'use type Illuminate\Contracts\Database\Eloquent\CastsAttributes;',
                'final class Foo implements CastsAttributes<string, string>',
                'public function get(string $value): string',
                'public function set(string $value)[]: string',
            ],
            'app/Casts/Foo.hack',
        );
    }

    public async function testItCanGenerateInboundCastFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:cast', vec['Foo', '--inbound']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Casts;',
                'final class Foo implements CastsAttributes<string, string>',
                'public function set(string $value)[]: string',
            ],
            'app/Casts/Foo.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_cast_make_command_test(
): Awaitable<void> {
    await (new CastMakeCommandTest())->run();
}
