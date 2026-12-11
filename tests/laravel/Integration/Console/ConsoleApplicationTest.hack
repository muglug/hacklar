namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Console\{Application as Artisan, Command, CommandInput};
use type Illuminate\Console\Attributes\Signature;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Console\{Kernel, QueuedCommand};
use type Illuminate\Contracts\Bus\QueueingDispatcher;
use type Illuminate\Support\Testing\Fakes\BusFake;

/**
 * Port of laravel/framework tests/Integration/Console/ConsoleApplicationTest.php.
 *
 * The stubs are added to the console application once the application is
 * created, and arguments are command-line tokens. A command class name is
 * resolved to the name its added command registered, as Laravel's call()
 * resolves a class through the container. Symfony's AsCommand attribute is
 * the Signature attribute with its aliases. testArtisanQueue fakes the bus
 * (a BusFake bound as the queueing dispatcher), as the queued command is dispatched through the queueing
 * dispatcher, and finds the command line in the dispatched queue entry.
 *
 * Left out:
 * - testArtisanInstantiateScheduleWhenNeed: Hack commands get no
 *   container-injected handle() parameters, so running a command never
 *   resolves the Schedule.
 */
final class ConsoleApplicationTest extends ApplicationTestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->extend<Artisan>(($console, $_) ==> {
            $console->resolveCommands(
                vec[new FooCommandStub(), new ZondaCommandStub()],
            );
            return $console;
        });
        return $app;
    }

    public async function testArtisanCallUsingCommandName(): Awaitable<void> {
        await $this->artisan('foo:bar', vec['1'])->assertExitCode(0)->run();
    }

    public async function testArtisanCallUsingCommandNameAliases(
    ): Awaitable<void> {
        await $this->artisan('app:foobar', vec['1'])->assertExitCode(0)->run();
    }

    public async function testArtisanCallUsingCommandClass(): Awaitable<void> {
        await $this->artisan(nameof FooCommandStub, vec['1'])
            ->assertExitCode(0)
            ->run();
    }

    public async function testArtisanCallUsingCommandNameUsingAsCommandAttribute(
    ): Awaitable<void> {
        await $this->artisan('zonda', vec['1'])->assertExitCode(0)->run();
    }

    public async function testArtisanCallUsingCommandNameAliasesUsingAsCommandAttribute(
    ): Awaitable<void> {
        await $this->artisan('app:zonda', vec['1'])->assertExitCode(0)->run();
    }

    public async function testArtisanCallNow(): Awaitable<void> {
        $exitCode = await $this->artisan('foo:bar', vec['1'])->run();
        self::assertSame(0, $exitCode);
    }

    public async function testArtisanWithMockCallAfterCallNow(
    ): Awaitable<void> {
        $exitCode = await $this->artisan('foo:bar', vec['1'])->run();
        $mock = $this->artisan('foo:bar', vec['1']);
        self::assertSame(0, $exitCode);
        await $mock->assertExitCode(0)->run();
    }

    public async function testArtisanQueue(): Awaitable<void> {
        $fake = new BusFake(null);
        $this->app()->instance<QueueingDispatcher>($fake);
        await $this->app()->make<Kernel>()->queue('foo:bar', vec['1']);
        $fake->assertDispatched(
            QueuedCommand::JOB,
            $job ==> Str\contains(
                ($job as \Hacklar\QueuedCommand)->entry['payload'],
                '"foo:bar"',
            ),
        );
    }
}

final class FooCommandStub extends Command {
    public function __construct() {
        $this->signature = 'foo:bar {id}';
        $this->aliases = vec['app:foobar'];
    }

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {});
    }
}

<<Signature('zonda {id}', vec['app:zonda'])>>
final class ZondaCommandStub extends Command {
    public function __construct() {}

    <<__Override>>
    public function register(Artisan $artisan): void {
        $this->registerSignature($artisan, async (CommandInput $_) ==> {});
    }
}

<<__EntryPoint>>
async function laravel_integration_console_console_application_test(
): Awaitable<void> {
    await (new ConsoleApplicationTest())->run();
}
