namespace Hacklar\Test\Laravel\Integration\Queue;

use type HH\Lib\Ref;
use type Illuminate\Queue\Console\RestartCommand;
use type Hacklar\Test\Laravel\Queue\QueueCommandFixture;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/QueueRestartCommandTest.php.
 *
 * Laravel stores the restart time in the cache; here the command calls
 * the application's restart callback, which stores a new restart
 * generation for the workers, so the test records the call and its
 * connection and queue.
 *
 * Left out: testFailsWhenRestartingIsDisabled, since there is no
 * Worker::$restartable switch; an application that cannot restart its
 * workers does not register the command.
 */
final class QueueRestartCommandTest extends TestCase {
    public async function testBroadcastsRestartSignal(): Awaitable<void> {
        $signals = new Ref<vec<(?string, ?string)>>(vec[]);
        $restart = new RestartCommand(async ($connection, $queue) ==> {
            $signals->value[] = tuple($connection, $queue);
        });

        list($exitCode, $output) = await QueueCommandFixture::run(
            $artisan ==> $restart->register($artisan),
            vec['queue:restart'],
        );

        self::assertSame(0, $exitCode);
        self::assertStringContainsString(
            'Broadcasting queue restart signal.',
            $output,
        );
        self::assertSame(vec[tuple(null, null)], $signals->value);

        await QueueCommandFixture::run(
            $artisan ==> $restart->register($artisan),
            vec['queue:restart', '--connection=redis', '--queue=emails'],
        );
        self::assertSame(tuple('redis', 'emails'), $signals->value[1]);
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_queue_restart_command_test(
): Awaitable<void> {
    await (new QueueRestartCommandTest())->run();
}
