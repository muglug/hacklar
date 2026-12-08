namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\JobQueue;
use type Illuminate\Queue\QueueManager;
use type Illuminate\Queue\Console\ClearCommand;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueClearCommandTest.php.
 *
 * Laravel's test double counts cleared jobs per queue; here each named
 * queue is a JobQueue over an in-memory SQLite database holding real jobs,
 * and the command clears them through the bus queue resolver. The cleared
 * queues are checked by what remains on them. The command gets a
 * Foundation application for its production check, as upstream's
 * setLaravel() does. A Hack case covers Prohibitable.
 */
final class QueueClearCommandTest extends TestCase {
    public async function testClearingDefaultQueue(): Awaitable<void> {
        list($queues, $output) = await self::clear(
            dict['default' => 2],
            vec['queue:clear', '--force'],
        );

        self::assertStringContainsString(
            'Cleared 2 jobs from the [default] queue',
            $output,
        );
        self::assertSame(dict['default' => 0], await self::sizes($queues));
    }

    public async function testClearingMultipleQueues(): Awaitable<void> {
        list($queues, $output) = await self::clear(
            dict['high' => 1, 'low' => 1, 'emails' => 2, 'default' => 1],
            vec['queue:clear', '--queue=high,low,emails', '--force'],
        );

        self::assertStringContainsString(
            'Cleared 4 jobs from the [high, low, emails] queues',
            $output,
        );
        self::assertSame(
            dict['high' => 0, 'low' => 0, 'emails' => 0, 'default' => 1],
            await self::sizes($queues),
        );
    }

    public async function testClearingMultipleQueuesWithWhitespace(
    ): Awaitable<void> {
        list($_queues, $output) = await self::clear(
            dict['high' => 1, 'low' => 2],
            vec['queue:clear', '--queue= high , low ', '--force'],
        );

        self::assertStringContainsString(
            'Cleared 3 jobs from the [high, low] queues',
            $output,
        );
    }

    public async function testClearingMultipleQueuesWithEmptyValues(
    ): Awaitable<void> {
        list($_queues, $output) = await self::clear(
            dict['high' => 1, 'low' => 2],
            vec['queue:clear', '--queue=high,,low,', '--force'],
        );

        self::assertStringContainsString(
            'Cleared 3 jobs from the [high, low] queues',
            $output,
        );
    }

    public async function testClearingMultipleQueuesWithDuplicates(
    ): Awaitable<void> {
        list($_queues, $output) = await self::clear(
            dict['high' => 1, 'low' => 2],
            vec['queue:clear', '--queue=high,low,high', '--force'],
        );

        self::assertStringContainsString(
            'Cleared 3 jobs from the [high, low] queues',
            $output,
        );
    }

    public async function testProhibitedCommandDoesNotClear(): Awaitable<void> {
        ClearCommand::prohibit();
        try {
            list($queues, $output) = await self::clear(
                dict['default' => 2],
                vec['queue:clear', '--force'],
            );
        } finally {
            ClearCommand::prohibit(false);
        }

        self::assertStringContainsString(
            'This command is prohibited from running in this environment.',
            $output,
        );
        self::assertSame(dict['default' => 2], await self::sizes($queues));
    }

    private static async function clear(
        dict<string, int> $jobs,
        vec<string> $arguments,
    ): Awaitable<(dict<string, JobQueue>, string)> {
        $db = await QueueCommandFixture::database();
        $queues = dict[];
        foreach ($jobs as $name => $count) {
            $queue = QueueCommandFixture::queue($db, $name);
            for ($i = 0; $i < $count; $i++)
                await $queue->push('queue.fails', 'payload');
            $queues[$name] = $queue;
        }
        list($_exitCode, $output) = await QueueCommandFixture::run(
            $artisan ==> {
                $command = new ClearCommand(
                    new QueueManager(),
                    ($_connection, $name) ==> $queues[$name ?? 'default'],
                );
                $command->setLaravel(
                    new \Illuminate\Foundation\Application(__DIR__),
                );
                $command->register($artisan);
            },
            $arguments,
        );
        return tuple($queues, $output);
    }

    private static async function sizes(
        dict<string, JobQueue> $queues,
    ): Awaitable<dict<string, int>> {
        $sizes = dict[];
        foreach ($queues as $name => $queue)
            $sizes[$name] = await $queue->size();
        return $sizes;
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_clear_command_test(): Awaitable<void> {
    await (new QueueClearCommandTest())->run();
}
