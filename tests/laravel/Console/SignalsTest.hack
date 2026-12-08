namespace Hacklar\Test\Laravel\Console;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Console\SignalRegistry;
use type Illuminate\Console\Signals;

/**
 * Port of laravel/framework tests/Console/SignalsTest.php.
 *
 * Signals are integers (PHP's pcntl signal numbers), so 'my-signal'
 * becomes a made-up number. FakeSignalsRegistry is a SignalRegistry that
 * does not install a pcntl handler. Nothing is left out.
 */
final class SignalsTest extends TestCase {
    const int MY_SIGNAL = 1000;

    private FakeSignalsRegistry $registry;
    private Signals $signals;
    private ?string $state = null;

    public function __construct() {
        $this->registry = new FakeSignalsRegistry();
        $this->signals = new Signals($this->registry);
    }

    <<__Override>>
    protected function setUp(): void {
        $this->registry = new FakeSignalsRegistry();
        $this->signals = new Signals($this->registry);
    }

    <<__Override>>
    protected function tearDown(): void {
        $this->state = null;
    }

    public function testRegister(): void {
        $this->signals->register(self::MY_SIGNAL, $_ ==> {
            $this->state = ($this->state ?? '').'otwell';
        });
        $this->signals->register(self::MY_SIGNAL, $_ ==> {
            $this->state = 'taylor';
        });

        $this->registry->handle(self::MY_SIGNAL);

        self::assertSame('taylorotwell', $this->state);
    }

    public function testUnregister(): void {
        $this->signals->register(self::MY_SIGNAL, $_ ==> {
            $this->state = ($this->state ?? '').'otwell';
        });
        $this->signals->register(self::MY_SIGNAL, $_ ==> {
            $this->state = 'taylor';
        });

        $this->signals->unregister();

        $this->registry->handle(self::MY_SIGNAL);

        self::assertNull($this->state);
    }
}

final class FakeSignalsRegistry extends SignalRegistry {
    <<__Override>>
    protected function install(int $_signal): void {}
}

<<__EntryPoint>>
async function laravel_console_signals_test(): Awaitable<void> {
    await (new SignalsTest())->run();
}
