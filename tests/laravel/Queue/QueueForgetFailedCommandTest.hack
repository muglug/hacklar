namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\JobQueue;
use type Illuminate\Queue\Console\ForgetFailedCommand;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueForgetFailedCommandTest.php.
 *
 * The failed job provider is the queue's own failed-job store over an
 * in-memory SQLite database, with jobs failed by working them, rather
 * than a mocked failer; job IDs are the queue's generated IDs, and a
 * missing ID is "missing".
 */
final class QueueForgetFailedCommandTest extends TestCase {
    public async function testItForgetsASingleJob(): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());
        $id = await QueueCommandFixture::fail($jobs);

        list($exitCode, $output) =
            await self::forget($jobs, vec['queue:forget', $id]);

        self::assertSame(0, $exitCode);
        self::assertStringContainsString(
            'Failed job ['.$id.'] deleted successfully.',
            $output,
        );
        self::assertSame(0, await $jobs->failedJobs()->count());
    }

    public async function testItForgetsMultipleJobs(): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());
        $first = await QueueCommandFixture::fail($jobs);
        $second = await QueueCommandFixture::fail($jobs);

        list($exitCode, $output) =
            await self::forget($jobs, vec['queue:forget', $first, $second]);

        self::assertSame(0, $exitCode);
        self::assertStringContainsString(
            'Failed job ['.$first.'] deleted successfully.',
            $output,
        );
        self::assertStringContainsString(
            'Failed job ['.$second.'] deleted successfully.',
            $output,
        );
    }

    public async function testItFailsWhenAJobCannotBeFound(): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());

        list($exitCode, $output) =
            await self::forget($jobs, vec['queue:forget', 'missing']);

        self::assertSame(1, $exitCode);
        self::assertStringContainsString(
            'No failed job matches the ID [missing].',
            $output,
        );
    }

    public async function testItForgetsTheRemainingJobsWhenOneCannotBeFound(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());
        $first = await QueueCommandFixture::fail($jobs);
        $last = await QueueCommandFixture::fail($jobs);

        list($exitCode, $output) = await self::forget(
            $jobs,
            vec['queue:forget', $first, 'missing', $last],
        );

        self::assertSame(1, $exitCode);
        self::assertStringContainsString(
            'Failed job ['.$first.'] deleted successfully.',
            $output,
        );
        self::assertStringContainsString(
            'No failed job matches the ID [missing].',
            $output,
        );
        self::assertStringContainsString(
            'Failed job ['.$last.'] deleted successfully.',
            $output,
        );
        self::assertSame(0, await $jobs->failedJobs()->count());
    }

    private static function forget(
        JobQueue $jobs,
        vec<string> $arguments,
    ): Awaitable<(int, string)> {
        return QueueCommandFixture::run(
            $artisan ==> (
                new ForgetFailedCommand(($_c, $_q) ==> $jobs->failedJobs())
            )->register($artisan),
            $arguments,
        );
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_forget_failed_command_test(
): Awaitable<void> {
    await (new QueueForgetFailedCommandTest())->run();
}
