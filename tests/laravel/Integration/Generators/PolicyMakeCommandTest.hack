namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/PolicyMakeCommandTest.php.
 *
 * The gate's user is the identity string it resolves, so policy methods
 * take string $user in place of an Illuminate\Foundation\Auth\User. A
 * model policy implements HackCompat\Auth\Policy<TModel>, whose abilities
 * all take the model, so viewAny() and create() are left out of the stub.
 */
final class PolicyMakeCommandTest extends TestCase {
    public async function testItCanGeneratePolicyFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:policy', vec['FooPolicy']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Policies;',
                'final class FooPolicy',
            ],
            'app/Policies/FooPolicy.hack',
        );
    }

    public async function testItCanGeneratePolicyFileWithModelOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan(
                'make:policy',
                vec['FooPolicy', '--model=Post'],
            ),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Policies;',
                'use type App\Models\Post;',
                'final class FooPolicy implements Policy<Post>',
                'public function view(string $user, Post $post): bool',
                'public function update(string $user, Post $post): bool',
                'public function delete(string $user, Post $post): bool',
                'public function restore(string $user, Post $post): bool',
                'Post $post,',
            ],
            'app/Policies/FooPolicy.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_policy_make_command_test(
): Awaitable<void> {
    await (new PolicyMakeCommandTest())->run();
}
