namespace Hacklar\Test\Laravel\Testing\Console;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Contracts\Config\Repository;

/**
 * Port of laravel/framework tests/Testing/Console/ConfigShowCommandTest.php.
 *
 * Hack differences: the configuration is the Illuminate\Config\Repository
 * bound for the contract (config()->set() in Laravel), and the command
 * runs by its name through artisan(). The class value is a small Hack
 * class in place of stdClass; its name is wider than the 64-column
 * terminal, so the case checks the line contains it.
 */
final class ConfigShowCommandTest extends ApplicationTestCase {
    <<__Override>>
    protected function setUp(): void {
        \putenv('COLUMNS=64');
    }

    <<__Override>>
    protected function tearDown(): void {
        \putenv('COLUMNS');
    }

    private function config(): Config {
        $config = new Config();
        $this->app()->instance<Repository>($config);
        return $config;
    }

    public async function testDisplayConfig(): Awaitable<void> {
        $this->config()->set('test', dict[
            'string' => 'Test',
            'int' => 1,
            'float' => 1.2,
            'boolean' => true,
            'null' => null,
            'array' => vec[
                'Illuminate\\Foundation\\Console\\ConfigShowCommand',
            ],
            'empty_array' => vec[],
            'assoc_array' => dict['foo' => 'bar'],
            'class' => new ConfigShowCommandTestValue(),
        ]);

        await $this->artisan('config:show', vec['test'])
            ->assertSuccessful()
            ->expectsOutput(
                '  test .......................................................  ',
            )
            ->expectsOutput(
                '  string ................................................ Test  ',
            )
            ->expectsOutput(
                '  int ...................................................... 1  ',
            )
            ->expectsOutput(
                '  float .................................................. 1.2  ',
            )
            ->expectsOutput(
                '  boolean ............................................... true  ',
            )
            ->expectsOutput(
                '  null .................................................. null  ',
            )
            ->expectsOutput(
                '  array ⇁ 0 .. Illuminate\\Foundation\\Console\\ConfigShowCommand  ',
            )
            ->expectsOutput(
                '  empty_array ............................................. []  ',
            )
            ->expectsOutput(
                '  assoc_array ⇁ foo ...................................... bar  ',
            )
            ->expectsOutputToContain(nameof ConfigShowCommandTestValue)
            ->run();
    }

    public async function testDisplayNestedConfigItems(): Awaitable<void> {
        $this->config()->set('test', dict['nested' => dict['foo' => 'bar']]);

        await $this->artisan('config:show', vec['test.nested'])
            ->assertSuccessful()
            ->expectsOutput(
                '  test.nested ................................................  ',
            )
            ->expectsOutput(
                '  foo .................................................... bar  ',
            )
            ->run();
    }

    public async function testDisplaySingleValue(): Awaitable<void> {
        $this->config()->set('foo', 'bar');

        await $this->artisan('config:show', vec['foo'])
            ->assertSuccessful()
            ->expectsOutput(
                '  foo .................................................... bar  ',
            )
            ->run();
    }

    public async function testDisplayErrorIfConfigDoesNotExist(
    ): Awaitable<void> {
        $this->config();

        await $this->artisan('config:show', vec['invalid'])
            ->assertFailed()
            ->run();
    }
}

final class ConfigShowCommandTestValue {}

<<__EntryPoint>>
async function laravel_testing_console_config_show_command_test(
): Awaitable<void> {
    await (new ConfigShowCommandTest())->run();
}
