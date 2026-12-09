namespace Hacklar\Test\Laravel\Console;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Console\SignalRegistry;
use type Illuminate\Console\{Application, Command, Signals};

final class CommandTrapTestRegistry extends SignalRegistry {
    <<__Override>>
    protected function install(int $_signal): void {}
}

// Laravel binds the command's Signals to the fake registry by closure
// binding; here the command reads its registry from signalRegistry().
final class CommandTrapTestCommand extends Command {
    public function __construct(private SignalRegistry $registry) {}

    public function register(Application $_artisan): void {}

    <<__Override>>
    protected function signalRegistry(): SignalRegistry {
        return $this->registry;
    }
}

/**
 * Port of laravel/framework tests/Console/CommandTrapTest.php.
 *
 * Signals are integers, so 'my-signal' is a made-up number, and the
 * FakeSignalsRegistry fixture is a SignalRegistry that installs no pcntl
 * handler. Nothing is left out.
 */
final class CommandTrapTest extends TestCase {
    const int MY_SIGNAL = 1000;

    private CommandTrapTestRegistry $registry;
    private ?string $state = null;

    public function __construct() {
        $this->registry = new CommandTrapTestRegistry();
    }

    <<__Override>>
    protected function setUp(): void {
        Signals::resolveAvailabilityUsing(() ==> true);

        $this->registry = new CommandTrapTestRegistry();
        $this->state = null;
    }

    <<__Override>>
    protected function tearDown(): void {
        Signals::resolveAvailabilityUsing(null);
    }

    public function testTrapWhenAvailable(): void {
        $command = $this->createCommand();

        $command->trap(
            vec[self::MY_SIGNAL],
            $_ ==> {
                $this->state = 'taylorotwell';
            },
        );

        $this->registry->handle(self::MY_SIGNAL);

        self::assertSame('taylorotwell', $this->state);
    }

    public function testTrapWhenNotAvailable(): void {
        Signals::resolveAvailabilityUsing(() ==> false);

        $command = $this->createCommand();

        $command->trap(
            vec[self::MY_SIGNAL],
            $_ ==> {
                $this->state = 'taylorotwell';
            },
        );

        $this->registry->handle(self::MY_SIGNAL);

        self::assertNull($this->state);
    }

    public function testUntrap(): void {
        $command = $this->createCommand();

        $command->trap(
            vec[self::MY_SIGNAL],
            $_ ==> {
                $this->state = 'taylorotwell';
            },
        );

        $command->untrap();

        $this->registry->handle(self::MY_SIGNAL);

        self::assertNull($this->state);
    }

    private function append(string $digit): void {
        $this->state = ($this->state ?? '').$digit;
    }

    public function testNestedTraps(): void {
        $a = $this->createCommand();
        $a->trap(vec[self::MY_SIGNAL], $_ ==> $this->append('1'));

        $b = $this->createCommand();
        $b->trap(vec[self::MY_SIGNAL], $_ ==> $this->append('2'));

        $c = $this->createCommand();
        $c->trap(vec[self::MY_SIGNAL], $_ ==> $this->append('3'));

        $this->state = '';
        $this->registry->handle(self::MY_SIGNAL);
        self::assertSame('321', $this->state);

        $c->untrap();
        $this->state = '';
        $this->registry->handle(self::MY_SIGNAL);
        self::assertSame('21', $this->state);

        $d = $this->createCommand();
        $d->trap(vec[self::MY_SIGNAL], $_ ==> $this->append('3'));

        $this->state = '';
        $this->registry->handle(self::MY_SIGNAL);
        self::assertSame('321', $this->state);

        $d->untrap();
        $this->state = '';
        $this->registry->handle(self::MY_SIGNAL);
        self::assertSame('21', $this->state);

        $b->untrap();
        $this->state = '';
        $this->registry->handle(self::MY_SIGNAL);
        self::assertSame('1', $this->state);

        $a->untrap();
        $this->state = '';
        $this->registry->handle(self::MY_SIGNAL);
        self::assertSame('', $this->state);
    }

    private function createCommand(): CommandTrapTestCommand {
        return new CommandTrapTestCommand($this->registry);
    }
}

<<__EntryPoint>>
async function laravel_console_command_trap_test(): Awaitable<void> {
    await (new CommandTrapTest())->run();
}
