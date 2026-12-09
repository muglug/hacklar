namespace Hacklar\Test\Laravel\Console\Concerns;

use namespace HH\Lib\{C, IO, Vec};
use type HackCompat\Testing\DataProvider;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Console\{Application, Command, OutputStyle};

final class CommandInteractsWithIO extends Command {
    public function __construct() {}

    <<__Override>>
    public function register(Application $_artisan): void {}
}

/**
 * Port of laravel/framework tests/Console/Concerns/InteractsWithIOTest.php.
 *
 * The command writes to a scripted OutputStyle over memory handles, and
 * Symfony's ProgressBar is Hacklar\ConsoleProgress. The callback is async.
 *
 * Left out:
 * - testWithProgressBarInteger: Laravel's withProgressBar() also takes a
 *   number of steps and passes only the bar; Hack has no int|iterable
 *   union, and progress() gives a bar for a number of steps.
 */
final class InteractsWithIOTest extends TestCase {
    public function iterableDataProvider(): vec<(dict<arraykey, string>)> {
        return vec[
            tuple(dict[0 => 'a', 1 => 'b', 2 => 'c']),
            tuple(dict['foo' => 'a', 'bar' => 'b', 'baz' => 'c']),
        ];
    }

    <<DataProvider('iterableDataProvider')>>
    public async function testWithProgressBarIterable(
        dict<arraykey, string> $iterable,
    ): Awaitable<void> {
        $command = new CommandInteractsWithIO();
        $command->setOutput(OutputStyle::scripted(
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            false,
        ));
        $calledTimes = new Ref(0);

        $result = await $command->withProgressBar(
            $iterable,
            async ($value, $bar, $key) ==> {
                self::assertInstanceOf(\Hacklar\ConsoleProgress::class, $bar);
                self::assertSame(vec($iterable)[$calledTimes->value], $value);
                self::assertSame(
                    Vec\keys($iterable)[$calledTimes->value],
                    $key,
                );
                $calledTimes->value++;
            },
        );

        self::assertSame(C\count($iterable), $calledTimes->value);
        self::assertSame($iterable, $result);
    }
}

<<__EntryPoint>>
async function laravel_console_concerns_interacts_with_io_test(
): Awaitable<void> {
    await (new InteractsWithIOTest())->run();
}
