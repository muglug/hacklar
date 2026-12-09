namespace Hacklar\Test\Laravel\Integration\Foundation\Console;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\Facades\Artisan;

/**
 * Port of laravel/framework tests/Integration/Foundation/Console/ClosureCommandTest.php.
 *
 * The closure gets the command where Laravel binds it as $this, and the
 * command is registered once the application is created (Testbench's
 * defineEnvironment()).
 */
final class ClosureCommandTest extends ApplicationTestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        Artisan::setFacadeApplication($app);
        Artisan::command('inspire', async ($command, $_) ==> {
            await $command->comment('We must ship. - Taylor Otwell');
        })->purpose('Display an inspiring quote');
        return $app;
    }

    public async function testItCanRunClosureCommand(): Awaitable<void> {
        await $this->artisan('inspire')
            ->expectsOutput('We must ship. - Taylor Otwell')
            ->run();
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_console_closure_command_test(
): Awaitable<void> {
    await (new ClosureCommandTest())->run();
}
