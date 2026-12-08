namespace Hacklar\Test\Laravel\Foundation\Console;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Console\{CommandInput, OutputStyle};
use type Illuminate\Container\Container;
use type Illuminate\Foundation\{Application, DevCommandArray, DevCommands};
use type Illuminate\Foundation\Console\DevCommand;

/**
 * Port of laravel/framework tests/Foundation/Console/DevCommandTest.php.
 *
 * Hack differences:
 * - setUp() resets the registry with DevCommands::flushState() where
 *   Laravel sets each static property through reflection, which HHVM
 *   forbids.
 * - The application name is APP_NAME (DevCommand reads it in place of
 *   app.name), so the Acme case sets the environment variable; setUp()
 *   clears it and tearDown() restores it.
 * - The command is given its input with CommandInput::parse() over
 *   command-line tokens (long options only), where Laravel builds an
 *   ArrayInput against the definition; the anonymous subclass is the
 *   named TestingDevCommand.
 * - Dev command arrays carry the priority DevCommandArray requires.
 * - RequiresOperatingSystem('Linux|Darwin') is dropped: HHVM runs only
 *   there.
 */
final class DevCommandTest extends TestCase {
    private ?string $appName = null;

    <<__Override>>
    protected function setUp(): void {
        DevCommands::flushState();

        $name = \getenv('APP_NAME');
        $this->appName = $name is string ? $name : null;
        \putenv('APP_NAME');

        new Application('/var/www/my-app');
    }

    <<__Override>>
    protected function tearDown(): void {
        $name = $this->appName;
        \putenv($name is null ? 'APP_NAME' : 'APP_NAME='.$name);
        DevCommands::flushState();
        Container::setInstance(null);
    }

    public function testMultiplexCommandDefaultsToTabs(): void {
        self::assertSame(
            "@laravel/multiplex --title 'artisan dev · my-app' ".
            "'server@#93c5fd,php artisan serve' 'vite@#fcd34d,npm run dev'",
            $this->command()
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
    }

    public function testMultiplexCommandUsesAppNameInTitleWhenSet(): void {
        \putenv('APP_NAME=Acme');

        self::assertStringContainsString(
            "--title 'artisan dev · Acme'",
            $this->command()
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
    }

    public function testMultiplexCommandKeepsColonsInLabels(): void {
        $command = $this->command()->buildMultiplexCommandForTesting(vec[
            shape(
                'name' => 'queue:work',
                'command' => 'php artisan queue:work',
                'source' => dict[],
                'color' => '#c4b5fd',
                'priority' =>
                    \Illuminate\Foundation\DevCommand::PRIORITY_USERLAND,
            ),
        ]);

        self::assertStringContainsString(
            "'queue:work@#c4b5fd,php artisan queue:work'",
            $command,
        );
    }

    public function testMultiplexCommandModeFlags(): void {
        self::assertStringContainsString(
            '--stream',
            $this->command(vec['--stream'])
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
        self::assertStringContainsString(
            '--inline',
            $this->command(vec['--inline'])
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
        self::assertStringNotContainsString(
            '--tabs',
            $this->command(vec['--tabs'])
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
    }

    public function testMultiplexCommandUsesConfiguredModeWhenNoFlagGiven(
    ): void {
        DevCommands::stream();

        self::assertStringContainsString(
            '--stream',
            $this->command()
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
    }

    public function testMultiplexCommandModeFlagOverridesConfiguredMode(
    ): void {
        DevCommands::stream();

        $command = $this->command(vec['--tabs'])
            ->buildMultiplexCommandForTesting(self::devCommands());

        self::assertStringNotContainsString('--stream', $command);
        self::assertStringNotContainsString('--inline', $command);
    }

    public function testMultiplexCommandTimestampsFromFlagOrConfiguration(
    ): void {
        self::assertStringContainsString(
            '--timestamps',
            $this->command(vec['--timestamps'])
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );

        DevCommands::withTimestamps();

        self::assertStringContainsString(
            '--timestamps',
            $this->command()
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
    }

    public function testMultiplexCommandNoRestartFromFlagOrConfiguration(
    ): void {
        self::assertStringNotContainsString(
            '--no-restart',
            $this->command()
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
        self::assertStringContainsString(
            '--no-restart',
            $this->command(vec['--no-restart'])
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );

        DevCommands::disableAutoRestart();

        self::assertStringContainsString(
            '--no-restart',
            $this->command()
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
    }

    public function testMultiplexCommandJsonFlag(): void {
        self::assertStringContainsString(
            '--json',
            $this->command(vec['--json'])
                ->buildMultiplexCommandForTesting(self::devCommands()),
        );
    }

    public function testMultiplexCommandBufferSizes(): void {
        DevCommands::bufferSize(1000);
        DevCommands::streamBufferSize(2000);

        $command = $this->command()
            ->buildMultiplexCommandForTesting(self::devCommands());

        self::assertStringContainsString("--buffer-size='1000'", $command);
        self::assertStringContainsString(
            "--stream-buffer-size='2000'",
            $command,
        );

        $command = $this->command(vec[
            '--buffer-size=50',
            '--stream-buffer-size=60',
        ])
            ->buildMultiplexCommandForTesting(self::devCommands());

        self::assertStringContainsString("--buffer-size='50'", $command);
        self::assertStringContainsString("--stream-buffer-size='60'", $command);
    }

    public function testConcurrentlyCommandRestartsByDefault(): void {
        self::assertSame(
            'concurrently -c "#93c5fd,#fcd34d" "php artisan serve" "npm run dev" --names=server,vite'.
            ' --restart-tries=5 --restart-after=1000',
            $this->command()
                ->buildConcurrentlyCommandForTesting(self::devCommands()),
        );
    }

    public function testConcurrentlyCommandNoRestartFromFlagOrConfiguration(
    ): void {
        self::assertStringContainsString(
            '--kill-others-on-fail',
            $this->command(vec['--no-restart'])
                ->buildConcurrentlyCommandForTesting(self::devCommands()),
        );

        DevCommands::disableAutoRestart();

        self::assertStringContainsString(
            '--kill-others-on-fail',
            $this->command()
                ->buildConcurrentlyCommandForTesting(self::devCommands()),
        );
    }

    public function testConcurrentlyCommandTimestampsFromFlagOrConfiguration(
    ): void {
        self::assertStringNotContainsString(
            '--timestamp-format',
            $this->command()
                ->buildConcurrentlyCommandForTesting(self::devCommands()),
        );

        // concurrently only renders a timestamp when "{time}" is in the
        // prefix, so the format flag has to travel with one.
        self::assertStringContainsString(
            '--timestamp-format="HH:mm:ss" -p "{time} [{name}]"',
            $this->command(vec['--timestamps'])
                ->buildConcurrentlyCommandForTesting(self::devCommands()),
        );

        DevCommands::withTimestamps();

        self::assertStringContainsString(
            '--timestamp-format="HH:mm:ss" -p "{time} [{name}]"',
            $this->command()
                ->buildConcurrentlyCommandForTesting(self::devCommands()),
        );
    }

    private function command(vec<string> $options = vec[]): TestingDevCommand {
        $command =
            new TestingDevCommand(Container::getInstance()->get<Application>());

        $command->setInput(CommandInput::parse(
            $options,
            DevCommand::optionSpec(),
            OutputStyle::scripted(
                new MemoryHandle(),
                new MemoryHandle(),
                new MemoryHandle(),
                false,
            ),
        ));

        return $command;
    }

    private static function devCommands(): vec<DevCommandArray> {
        return vec[
            shape(
                'name' => 'server',
                'command' => 'php artisan serve',
                'source' => dict[],
                'color' => '#93c5fd',
                'priority' =>
                    \Illuminate\Foundation\DevCommand::PRIORITY_USERLAND,
            ),
            shape(
                'name' => 'vite',
                'command' => 'npm run dev',
                'source' => dict[],
                'color' => '#fcd34d',
                'priority' =>
                    \Illuminate\Foundation\DevCommand::PRIORITY_USERLAND,
            ),
        ];
    }
}

// Exposes DevCommand's protected command builders.
final class TestingDevCommand extends DevCommand {
    public function buildMultiplexCommandForTesting(
        vec<DevCommandArray> $devCommands,
    ): string {
        return $this->buildMultiplexCommand($devCommands);
    }

    public function buildConcurrentlyCommandForTesting(
        vec<DevCommandArray> $devCommands,
    ): string {
        return $this->buildConcurrentlyCommand($devCommands);
    }
}

<<__EntryPoint>>
async function laravel_foundation_console_dev_command_test(): Awaitable<void> {
    await (new DevCommandTest())->run();
}
