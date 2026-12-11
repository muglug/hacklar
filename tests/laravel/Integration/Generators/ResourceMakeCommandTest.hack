namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/ResourceMakeCommandTest.php.
 *
 * Left out: the --json-api case, as JsonApiResource is not ported.
 *
 * Left out by name:
 * - The --json-api case (JsonApiResource is not ported):
 *   testItCanGenerateJsonApiResourceFile.
 */
final class ResourceMakeCommandTest extends TestCase {
    public async function testItCanGenerateResourceFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:resource', vec['FooResource']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Resources;',
                'use type Illuminate\Http\Resources\Json\JsonResource;',
                'final class FooResource extends JsonResource',
            ],
            'app/Http/Resources/FooResource.hack',
        );
    }

    public async function testItCanGenerateResourceCollectionFile(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:resource',
                vec['FooResourceCollection', '--collection'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Http\Resources;',
                'use type Illuminate\Http\Resources\Json\ResourceCollection;',
                'final class FooResourceCollection extends ResourceCollection',
            ],
            'app/Http/Resources/FooResourceCollection.hack',
        );
    }

    // Laravel infers a collection from a name ending in "Collection".
    public async function testItInfersResourceCollectionFromName(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:resource', vec['FooCollection']),
        );

        $this->assertFileContains(
            vec['final class FooCollection extends ResourceCollection'],
            'app/Http/Resources/FooCollection.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_resource_make_command_test(
): Awaitable<void> {
    await (new ResourceMakeCommandTest())->run();
}
