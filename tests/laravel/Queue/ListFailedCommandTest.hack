namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\{JobQueue, Sql};
use type Illuminate\Database\Connection;
use type Illuminate\Queue\Console\ListFailedCommand;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/ListFailedCommandTest.php.
 *
 * Failed jobs are real failures on queues over an in-memory SQLite
 * database instead of a mocked failer's rows, so the IDs are generated
 * and the failure time is set on the stored row. The class column is the
 * job name, since Hack jobs are named handlers rather than serialized
 * commands. --queue selects the queue's own failed-job store, which is
 * how the queue filter applies.
 */
final class ListFailedCommandTest extends TestCase {
    public async function testItDisplaysEmptyFailedJobsAsJson(
    ): Awaitable<void> {
        $db = await QueueCommandFixture::database();
        $queues = dict['default' => QueueCommandFixture::queue($db)];

        $output = await self::list($queues, vec['queue:failed', '--json']);

        self::assertSame('[]', \HH\Lib\Str\trim($output));
    }

    public async function testItDisplaysFailedJobsAsJson(): Awaitable<void> {
        $db = await QueueCommandFixture::database();
        $queues = dict['default' => QueueCommandFixture::queue($db)];
        $id = await QueueCommandFixture::fail($queues['default']);
        await self::failedAt($db, $id, '2026-05-18 12:00:00');

        $output = await self::list($queues, vec['queue:failed', '--json']);

        self::assertEquals(
            dict[
                0 => dict[
                    'id' => $id,
                    'connection' => 'database',
                    'queue' => 'default',
                    'class' => 'queue.fails',
                    'failed_at' => '2026-05-18 12:00:00',
                ],
            ],
            \json_decode($output, true),
        );
    }

    public async function testItFiltersFailedJobsByQueue(): Awaitable<void> {
        $db = await QueueCommandFixture::database();
        $queues = dict[
            'default' => QueueCommandFixture::queue($db),
            'emails' => QueueCommandFixture::queue($db, 'emails'),
        ];
        $default = await QueueCommandFixture::fail($queues['default']);
        await self::failedAt($db, $default, '2026-05-18 12:00:00');
        $emails = await QueueCommandFixture::fail($queues['emails']);
        await self::failedAt($db, $emails, '2026-05-18 12:05:00');

        $output = await self::list(
            $queues,
            vec['queue:failed', '--json', '--queue=emails'],
        );

        self::assertEquals(
            dict[
                0 => dict[
                    'id' => $emails,
                    'connection' => 'database',
                    'queue' => 'emails',
                    'class' => 'queue.fails',
                    'failed_at' => '2026-05-18 12:05:00',
                ],
            ],
            \json_decode($output, true),
        );
    }

    public async function testItDisplaysFailedJobsInTheConsole(
    ): Awaitable<void> {
        $db = await QueueCommandFixture::database();
        $queues = dict['default' => QueueCommandFixture::queue($db)];

        self::assertStringContainsString(
            'No failed jobs found.',
            await self::list($queues, vec['queue:failed']),
        );

        $id = await QueueCommandFixture::fail($queues['default']);
        $output = await self::list($queues, vec['queue:failed']);
        self::assertStringContainsString($id, $output);
        self::assertStringContainsString('queue.fails', $output);
    }

    private static async function list(
        dict<string, JobQueue> $queues,
        vec<string> $arguments,
    ): Awaitable<string> {
        list($_exitCode, $output) = await QueueCommandFixture::run(
            $artisan ==> (
                new ListFailedCommand(
                    ($_connection, $queue) ==>
                        $queues[$queue ?? 'default']->failedJobs(),
                )
            )->register($artisan),
            $arguments,
        );
        return $output;
    }

    private static async function failedAt(
        Connection $db,
        string $id,
        string $at,
    ): Awaitable<void> {
        await $db->execute(
            Sql::raw('UPDATE lara_jobs SET failed_at = ')
                ->then(Sql::value(
                    (new \DateTimeImmutable($at.' UTC'))->getTimestamp(),
                ))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($id)),
        );
    }
}

<<__EntryPoint>>
async function laravel_queue_list_failed_command_test(): Awaitable<void> {
    await (new ListFailedCommandTest())->run();
}
