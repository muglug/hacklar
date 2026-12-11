namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Console\{Application as Artisan, Command, CommandInput};
use type Illuminate\Console\Events\CommandStarting;
use type Illuminate\Contracts\Console\Kernel;
use type Illuminate\Foundation\Application;

/**
 * Port of laravel/framework tests/Integration/Console/CommandEventsTest.php.
 *
 * Hack differences:
 * - CommandStarting and CommandFinished carry the command line tokens
 *   after the command name, where Laravel's carry the parsed Symfony
 *   input; Hack's CommandInput keeps positional arguments without names,
 *   so getArgument('firstname') is the first token. The listeners record
 *   what they get in a vec instead of appending to a log file.
 * - The array and string forms of the foreground case are the token list
 *   and the command line string, as artisan() takes them.
 *
 * Left out:
 * - testCommandEventsReceiveParsedInputFromBackground: Testbench::create()
 *   and rerouteSymfonyCommandEvents() have no counterpart; the console
 *   application dispatches its own events.
 */
final class CommandEventsTest extends ApplicationTestCase {
    private vec<string> $logged = vec[];

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->extend<Artisan>(($console, $_) ==> {
            $console->addCommand(new CommandEventsTestCommand());
            $console->events()->listen(async $event ==> {
                if ($event is CommandStarting) {
                    $this->log('CommandStarting', $event->input);
                } else {
                    $this->log('CommandFinished', $event->input);
                }
            });
            return $console;
        });
        return $app;
    }

    private function log(string $event, vec<string> $input): void {
        $tokens = Vec\drop($input, 1);
        $this->logged = Vec\concat($this->logged, vec[$event], $tokens);
    }

    public async function testCommandEventsReceiveParsedInputFromArray(
    ): Awaitable<void> {
        $this->logged = vec[];
        await $this->artisan(
            nameof CommandEventsTestCommand,
            vec['taylor', 'otwell', '--occupation=coding'],
        )
            ->run();
        $this->assertLogged();
    }

    public async function testCommandEventsReceiveParsedInputFromString(
    ): Awaitable<void> {
        $this->logged = vec[];
        await $this->artisan(
            'command-events-test-command taylor otwell --occupation=coding',
        )
            ->run();
        $this->assertLogged();
    }

    public async function testKernelCallUsingCommandClass(): Awaitable<void> {
        $this->logged = vec[];
        await $this->app()
            ->get<Kernel>()
            ->call(
                nameof CommandEventsTestCommand,
                vec['taylor', 'otwell', '--occupation=coding'],
            );
        $this->assertLogged();
    }

    private function assertLogged(): void {
        self::assertEquals(
            vec[
                'CommandStarting',
                'taylor',
                'otwell',
                '--occupation=coding',
                'CommandFinished',
                'taylor',
                'otwell',
                '--occupation=coding',
            ],
            $this->logged,
        );
    }
}

final class CommandEventsTestCommand extends Command {
    public function __construct() {
        $this->signature =
            'command-events-test-command {firstname} {lastname} {--occupation=cook}';
    }

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {});
    }
}

<<__EntryPoint>>
async function laravel_integration_console_command_events_test(
): Awaitable<void> {
    await (new CommandEventsTest())->run();
}
