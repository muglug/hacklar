namespace Hacklar\Test\Laravel\Console;

use type Hacklar\OptionType;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Console\{InputArgument, InputOption};
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Console\{Application, Command, CommandInput, OutputStyle};
use type Illuminate\Console\Attributes\{
    Aliases,
    Help,
    Hidden,
    Signature,
    Usage,
};
use type Illuminate\Testing\Console\{FakeBufferedOutput, FakeOutputStyle};

/**
 * Port of laravel/framework tests/Console/CommandTest.php.
 *
 * Hack differences:
 * - Laravel's anonymous command classes are named classes below, and a
 *   command runs through the console application it registered with
 *   (registerSignature()), as there is no Symfony ArrayInput.
 * - Arguments are positional, so argument() takes an index, and argument
 *   and option defaults are parsed but not applied, so the default cases
 *   of testGettingCommandArgumentsAndOptionsByClass are left out.
 * - input() returns the CommandInput; Laravel's input($key, $default)
 *   lookups are the CommandInput's typed accessors, and arguments are
 *   keyed by position, so the colliding "role" argument and option are
 *   checked through arguments and options().
 * - The output setter case reads the written line where Laravel mocks
 *   OutputStyle::writeln with jmac/double.
 *
 * Left out:
 * - testCallingClassCommandResolveCommandViaApplicationResolution: it
 *   mocks the Foundation application's make() and call(); commands are
 *   resolved by name through the console application here.
 * - testChoiceWithMultiselect: choice() returns one string, as a Hack
 *   method has one return type; multiSelect() is OutputStyle's own.
 * Added Hack cases cover run()'s handler and a nested call() carrying
 * the caller's verbosity (context()).
 */
final class CommandTest extends TestCase {
    public async function testGettingCommandArgumentsAndOptionsByClass(
    ): Awaitable<void> {
        $command = new CommandTestParametersCommand();
        $artisan = new Application();
        $command->register($artisan);

        $status = await $artisan->run(
            vec[
                'parameters',
                'test-first-argument',
                'test-second-argument',
                '--option-one=test-first-option',
                '--option-two',
                'test-second-option',
            ],
            self::output(),
        );

        self::assertSame(0, $status);
        self::assertSame('test-first-argument', $command->argument(0));
        self::assertSame('test-second-argument', $command->argument(1));
        self::assertSame('test-first-option', $command->option('option-one'));
        self::assertSame('test-second-option', $command->option('option-two'));
    }

    public async function testGettingCommandInputAsFluentData(
    ): Awaitable<void> {
        $command = new CommandTestFluentCommand();
        $artisan = new Application();
        $command->register($artisan);

        await $artisan->run(
            vec[
                'fluent',
                'foo',
                '2026-06-26',
                'admin',
                '--limit=5',
                '--role=user',
            ],
            self::output(),
        );

        $commandInput = $command->input();

        self::assertInstanceOf(CommandInput::class, $commandInput);
        self::assertSame(
            CommandInputType::Foo,
            $commandInput->enum(0, CommandInputType::class),
        );
        self::assertSame(
            '2026-06-26',
            $commandInput->date(1)?->format('Y-m-d'),
        );
        self::assertSame(5, $commandInput->integer('limit'));
        self::assertSame('admin', $commandInput->string(2)->toString());
        self::assertSame('admin', $commandInput->arguments[2] ?? null);
        self::assertSame('user', $commandInput->option('role'));
    }

    public function testTheInputSetterOverwrite(): void {
        $command = new CommandTestCommand();
        $command->setInput(CommandInput::parse(vec[], dict[], self::output()));

        self::assertFalse($command->hasArgument(0));
    }

    public async function testTheOutputSetterOverwrite(): Awaitable<void> {
        $buffer = new MemoryHandle();
        $command = new CommandTestCommand();
        $command->setOutput(OutputStyle::scripted(
            new MemoryHandle(),
            $buffer,
            new MemoryHandle(),
            false,
        ));

        await $command->info('foo');

        self::assertSame("foo\n", $buffer->getBuffer());
    }

    public function testSetHidden(): void {
        $command = new CommandTestCommand();

        self::assertFalse($command->isHidden());

        $command->setHidden(true);

        self::assertTrue($command->isHidden());
    }

    public function testHiddenProperty(): void {
        $command = new CommandTestHiddenPropertyCommand();

        self::assertTrue($command->isHidden());

        $command->setHidden(false);

        self::assertFalse($command->isHidden());
    }

    public function testAliasesProperty(): void {
        $command = new CommandTestAliasesPropertyCommand();

        self::assertSame(vec['bar:baz', 'baz:qux'], $command->getAliases());
    }

    public async function testChoiceIsSingleSelectByDefault(): Awaitable<void> {
        $command = new CommandTestCommand();
        $command->setOutput(new FakeOutputStyle(
            new FakeBufferedOutput(),
            vec[tuple('Do you need further help?', 'yes')],
        ));

        $answer = await $command->choice(
            'Do you need further help?',
            vec['yes', 'no'],
        );

        self::assertSame('yes', $answer);
    }

    public function testSignatureAttributeCanSetAliases(): void {
        $command = new SignatureWithAliasesCommand();

        self::assertSame('foo:bar', $command->getName());
        self::assertSame(vec['bar:baz', 'baz:qux'], $command->getAliases());
    }

    public function testAliasesAttributeCanSetAliases(): void {
        $command = new AliasesAttributeCommand();

        self::assertSame('foo:bar', $command->getName());
        self::assertSame(vec['bar:baz', 'baz:qux'], $command->getAliases());
    }

    public function testAliasesAttributeOverridesSignatureAliases(): void {
        $command = new AliasesAttributeOverridesSignatureCommand();

        self::assertSame('foo:bar', $command->getName());
        self::assertSame(vec['override:alias'], $command->getAliases());
    }

    public function testHiddenAttributeHidesCommand(): void {
        $command = new HiddenCommand();

        self::assertTrue($command->isHidden());
    }

    public function testHelpAttributeCanSetHelp(): void {
        $command = new HelpCommand();

        self::assertSame('Extended help text.', $command->getHelp());
    }

    public function testUsageAttributeCanSetUsages(): void {
        $command = new UsageCommand();

        self::assertSame(
            vec['foo:bar 1', 'foo:bar 1 --force'],
            $command->getUsages(),
        );
    }

    // Hack-only: run() sets the input and executes the handler.
    public async function testRunExecutesTheHandler(): Awaitable<void> {
        $command = new CommandTestCommand();
        $received = new \HH\Lib\Ref(vec[]);
        $command->setCode(async $input ==> {
            $received->value = $input->arguments;
        });

        $status = await $command->run(
            CommandInput::parse(vec['one'], dict[], self::output()),
            null,
        );

        self::assertSame(0, $status);
        self::assertSame(vec['one'], $received->value);
        self::assertSame('one', $command->argument(0));
    }

    // Hack-only: CommandInput's arguments() and toArray().
    public function testCommandInputArgumentsAndToArray(): void {
        $input = CommandInput::parse(
            vec['one', '--force', 'two'],
            dict['force' => \Hacklar\OptionType::FLAG],
            self::output(),
        );

        self::assertSame(vec['one', 'two'], $input->arguments());
        self::assertEquals(
            dict['force' => '1', 0 => 'one', 1 => 'two'],
            $input->toArray(),
        );
    }

    // Hack-only: a nested call() carries the caller's verbosity, as
    // Laravel's context() passes --verbose along.
    public async function testCallPassesTheContextAlong(): Awaitable<void> {
        $artisan = new Application();
        $nested = new CommandTestVerbosityCommand();
        $nested->register($artisan);
        $outer = new CommandTestCallingCommand();
        $outer->register($artisan);

        await $artisan->run(vec['outer', '-vv'], self::output());

        self::assertSame(2, $nested->seen);
    }

    private static function output(): OutputStyle {
        return OutputStyle::scripted(
            new MemoryHandle(),
            new MemoryHandle(),
            new MemoryHandle(),
            false,
        );
    }
}

enum CommandInputType: string {
    Foo = 'foo';
    Bar = 'bar';
}

final class CommandTestCommand extends Command {
    public function register(Application $artisan): void {}
}

final class CommandTestHiddenPropertyCommand extends Command {
    public function register(Application $artisan): void {}

    public function __construct() {
        $this->hidden = true;
    }
}

final class CommandTestAliasesPropertyCommand extends Command {
    public function register(Application $artisan): void {}

    public function __construct() {
        $this->name = 'foo:bar';
        $this->aliases = vec['bar:baz', 'baz:qux'];
    }
}

final class CommandTestParametersCommand extends Command {
    public function __construct() {
        $this->name = 'parameters';
    }

    public function register(Application $artisan): void {
        $this->registerSignature($artisan, async $_ ==> {});
    }

    <<__Override>>
    protected function getArguments(): vec<InputArgument> {
        return vec[
            new InputArgument(
                'argument-one',
                InputArgument::REQUIRED,
                'first test argument',
            ),
            new InputArgument(
                'argument-two',
                InputArgument::OPTIONAL,
                'a second test argument',
            ),
            new InputArgument(
                'argument-three',
                InputArgument::OPTIONAL,
                'a third test argument',
                'third-argument-default',
            ),
        ];
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'option-one',
                'o',
                InputOption::VALUE_OPTIONAL,
                'first test option',
            ),
            new InputOption(
                'option-two',
                't',
                InputOption::VALUE_REQUIRED,
                'second test option',
            ),
            new InputOption(
                'option-three',
                null,
                InputOption::VALUE_OPTIONAL,
                'a third test option',
                'third-option-default',
            ),
        ];
    }
}

final class CommandTestFluentCommand extends Command {
    public function __construct() {
        $this->signature =
            'fluent {type?} {when?} {role?} {--limit=} {--role=}';
    }

    public function register(Application $artisan): void {
        $this->registerSignature($artisan, async $_ ==> {});
    }
}

final class CommandTestVerbosityCommand extends Command {
    public int $seen = 0;

    public function __construct() {
        $this->signature = 'nested';
    }

    public function register(Application $artisan): void {
        $this->registerSignature($artisan, async $_ ==> {
            $this->seen = $this->getOutput()->verbosity;
        });
    }
}

final class CommandTestCallingCommand extends Command {
    public function __construct() {
        $this->signature = 'outer';
    }

    public function register(Application $artisan): void {
        $this->registerSignature($artisan, async $_ ==> {
            await $this->call('nested');
        });
    }
}

<<Signature('foo:bar', vec['bar:baz', 'baz:qux'])>>
final class SignatureWithAliasesCommand extends Command {
    public function register(Application $artisan): void {}
}

<<Signature('foo:bar'), Aliases('bar:baz', 'baz:qux')>>
final class AliasesAttributeCommand extends Command {
    public function register(Application $artisan): void {}
}

<<Signature('foo:bar', vec['bar:baz']), Aliases('override:alias')>>
final class AliasesAttributeOverridesSignatureCommand extends Command {
    public function register(Application $artisan): void {}
}

<<Signature('foo:bar'), Hidden>>
final class HiddenCommand extends Command {
    public function register(Application $artisan): void {}
}

<<Signature('foo:bar'), Help('Extended help text.')>>
final class HelpCommand extends Command {
    public function register(Application $artisan): void {}
}

<<Signature('foo:bar'), Usage('foo:bar 1', 'foo:bar 1 --force')>>
final class UsageCommand extends Command {
    public function register(Application $artisan): void {}
}

<<__EntryPoint>>
async function laravel_console_command_test(): Awaitable<void> {
    await (new CommandTest())->run();
}
