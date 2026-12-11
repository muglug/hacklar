namespace Hacklar\Test\Laravel\Console;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\{Application, Command, CommandInput};
use type Illuminate\Container\Container;

/**
 * Port of cases from laravel/framework tests/Console/ConsoleApplicationTest.php.
 *
 * Hack differences:
 * - Commands register their handlers with the application through
 *   register(); add() and addCommand() call it and return the command.
 * - resolve() takes the command class as a reified type argument and
 *   builds it with the global container, where the test binds it.
 * - call() takes the parameters as command-line tokens.
 *
 * Left out: the Symfony command and container command loader cases
 * (get(), setContainerCommandLoader()), the prompt cases (covered by
 * PromptsForMissingInputTest), the Command-class call() case and the
 * load() test-file case, as commands are not discovered from files.
 *
 * Left out by name:
 * - Symfony command and container command loader cases (get(),
 *   setContainerCommandLoader(), AsCommand aliases read by reflection):
 *   testAddSetsLaravelInstance, testLaravelNotSetOnSymfonyCommands,
 *   testResolvingCommandsWithAliasViaAttribute,
 *   testResolvingCommandsWithNoAliasViaAttribute,
 *   testResolvingCommandsWithNoAliasViaProperty.
 * - Prompt cases (covered by PromptsForMissingInputTest):
 *   testCommandInputPromptsWhenRequiredArgumentIsMissing,
 *   testCommandInputDoesntPromptWhenRequiredArgumentIsPassed,
 *   testCommandInputPromptsWhenRequiredArgumentsAreMissing,
 *   testCommandInputDoesntPromptWhenRequiredArgumentsArePassed.
 * - Command-object call() and load() of test files (commands are not
 *   discovered from files):
 *   testCallMethodCanCallArtisanCommandUsingCommandClassObject,
 *   testLoadIgnoresTestFiles.
 */
final class ConsoleApplicationTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Application::forgetBootstrappers();
    }

    public function testAddRegistersTheCommand(): void {
        $artisan = new Application();
        $command = new ConsoleApplicationTestCommand();

        $result = $artisan->add($command);

        self::assertSame($command, $result);
        self::assertSame($artisan, $command->getApplication());
        self::assertTrue($artisan->has('command-name'));
    }

    public function testResolveAddsCommandViaApplicationResolution(): void {
        $previous = Container::getInstance();
        $container = new Container();
        $container->bind<ConsoleApplicationTestCommand>(
            $_ ==> new ConsoleApplicationTestCommand(),
        );
        Container::setInstance($container);
        try {
            $artisan = new Application();
            $result = $artisan->resolve<ConsoleApplicationTestCommand>();

            self::assertTrue($result is ConsoleApplicationTestCommand);
            self::assertTrue($artisan->has('command-name'));
        } finally {
            Container::setInstance($previous);
        }
    }

    public function testResolvingCommandsWithAliasViaProperty(): void {
        $artisan = new Application();
        $artisan->resolveCommands(vec[new ConsoleApplicationTestCommand()]);

        self::assertArrayHasKey('command-name', $artisan->all());
        self::assertArrayHasKey('command-alias', $artisan->all());
    }

    public async function testCallFullyStringCommandLine(): Awaitable<void> {
        $artisan = new Application();
        $artisan->add(new ConsoleApplicationTestCommand());

        $codeOfCallingArrayInput =
            await $artisan->call('command-name', vec['Taylor', '--loud']);
        $outputOfCallingArrayInput = $artisan->output();

        $codeOfCallingStringInput =
            await $artisan->call('command-name "Taylor" --loud');
        $outputOfCallingStringInput = $artisan->output();

        self::assertSame(0, $codeOfCallingArrayInput);
        self::assertSame($codeOfCallingArrayInput, $codeOfCallingStringInput);
        self::assertSame("TAYLOR\n", $outputOfCallingArrayInput);
        self::assertSame(
            $outputOfCallingArrayInput,
            $outputOfCallingStringInput,
        );
    }

    public async function testCallThrowsForUnknownCommands(): Awaitable<void> {
        await self::assertThrowsAsync(
            \Hacklar\CommandFailed::class,
            () ==> (new Application())->call('missing'),
        );
    }

    public function testStartingBootstrappersRunForEachApplication(): void {
        $booted = new \HH\Lib\Ref(0);
        Application::starting($_ ==> {
            $booted->value++;
        });

        new Application();
        new Application();
        Application::forgetBootstrappers();
        new Application();

        self::assertSame(2, $booted->value);
    }
}

final class ConsoleApplicationTestCommand extends Command {
    public function __construct() {
        $this->signature = 'command-name {name} {--loud}';
        $this->aliases = vec['command-alias'];
    }

    <<__Override>>
    public function register(Application $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $input) ==> {
            $name = $input->arguments[0] ?? '';
            await $this->info(
                $input->flag('loud') ? \HH\Lib\Str\uppercase($name) : $name,
            );
        });
    }
}

<<__EntryPoint>>
async function laravel_console_application_test(): Awaitable<void> {
    await (new ConsoleApplicationTest())->run();
}
