namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/FactoryMakeCommandTest.php.
 *
 * The factory extends the typed Factory<TModel>, so it names its model in
 * the class declaration and a modelName() method as well as definition(),
 * which returns a dict. With app/Models present and no Foo model, the
 * model is App\Models\Model, as in Laravel.
 */
final class FactoryMakeCommandTest extends TestCase {
    public async function testItCanGenerateFactoryFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:factory', vec['FooFactory']),
        );

        $this->assertFileContains(
            vec[
                'namespace Database\Factories;',
                'use type App\Models\Model;',
                'final class FooFactory',
                'extends \Illuminate\Database\Eloquent\Factories\Factory<Model>',
                'public function definition(): dict<string, mixed>',
                'public function modelName(): class<Model>',
            ],
            'database/factories/FooFactory.hack',
        );
    }

    // Added: --model names the factory's model.
    public async function testItCanGenerateFactoryFileForAModel(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:factory',
                vec['PostFactory', '--model=Post'],
            ),
        );

        $this->assertFileContains(
            vec[
                'use type App\Models\Post;',
                'final class PostFactory',
                'Factory<Post>',
                'return Post::class;',
            ],
            'database/factories/PostFactory.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_factory_make_command_test(
): Awaitable<void> {
    await (new FactoryMakeCommandTest())->run();
}
