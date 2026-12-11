namespace Hacklar\Test\Laravel\Integration\Console;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Console\ViewClearCommand;
use type Illuminate\Support\Facades\Artisan;

/**
 * Port of laravel/framework tests/Integration/Console/CallCommandsTest.php.
 *
 * The closures get the command where Laravel binds it as $this, and the
 * commands are registered once the application is created. A command
 * called by class name runs the command that class registered.
 *
 * Left out:
 * - The test:c case: call() takes a command name or class name; Hack's
 *   call() takes a string, not a Command instance.
 */
final class CallCommandsTest extends ApplicationTestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        Artisan::setFacadeApplication($app);
        Artisan::command('test:a', async ($command, $_) ==> {
            await $command->call('view:clear');
        });
        Artisan::command('test:b', async ($command, $_) ==> {
            await $command->call(nameof ViewClearCommand);
        });
        return $app;
    }

    public async function testItCanCallCommandsByName(): Awaitable<void> {
        await $this->artisan('test:a')->assertSuccessful()->run();
    }

    public async function testItCanCallCommandsByClass(): Awaitable<void> {
        await $this->artisan('test:b')->assertSuccessful()->run();
    }
}

<<__EntryPoint>>
async function laravel_integration_console_call_commands_test(
): Awaitable<void> {
    await (new CallCommandsTest())->run();
}
