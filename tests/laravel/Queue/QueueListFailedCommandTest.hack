namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\{QueuedCommand, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Queue\Console\ListFailedCommand;

/**
 * Port of laravel/framework tests/Queue/QueueListFailedCommandTest.php.
 *
 * The failed jobs are real failures on a queue over an in-memory SQLite
 * database whose stored name and payload are then set to the case's row,
 * instead of a mocked failer's rows. A Hack job has no serialized command
 * class: the class column is the job name, and a batched or chained job is
 * stored as the bus envelope (QueuedCommand::JOB) whose payload names the
 * job. So Laravel's wrapper cases become the envelope: the queued
 * listener case checks that the wrapped job's name is shown, not the
 * envelope's, and the malformed payload case stores an envelope whose
 * payload is not a serialized command.
 *
 * Left out: testLegacyPayloadWithoutDisplayNameFallsBackToRegex and
 * testEncryptedJobShowsUnderlyingClass (pre-5.6 rows without displayName
 * and encrypted command payloads; neither payload format exists here).
 */
final class QueueListFailedCommandTest extends TestCase {
    public async function testQueuedListenerShowsUnderlyingListenerClassNotWrapper(
    ): Awaitable<void> {
        $command = new QueuedCommand(shape(
            'name' => 'App\\Listeners\\HandleStripeWebhookHandled',
            'payload' => '',
        ));
        $output =
            await self::listWith(QueuedCommand::JOB, $command->serialize());

        self::assertStringContainsString(
            'App\\Listeners\\HandleStripeWebhookHandled',
            $output,
        );
        self::assertStringNotContainsString(QueuedCommand::JOB, $output);
    }

    public async function testRegularQueuedJobStillShowsJobClass(
    ): Awaitable<void> {
        $output = await self::listWith('App\\Jobs\\ProcessPodcast', '');

        self::assertStringContainsString('App\\Jobs\\ProcessPodcast', $output);
    }

    public async function testMalformedPayloadDoesNotThrow(): Awaitable<void> {
        $output = await self::listWith(QueuedCommand::JOB, 'not-json-at-all');

        self::assertStringContainsString('database@default', $output);
    }

    // Lists the failed jobs after one failure stored as the given row.
    private static async function listWith(
        string $name,
        string $payload,
    ): Awaitable<string> {
        $db = await QueueCommandFixture::database();
        $queue = QueueCommandFixture::queue($db);
        $id = await QueueCommandFixture::fail($queue);
        await self::storeAs($db, $id, $name, $payload);
        list($_exitCode, $output) = await QueueCommandFixture::run(
            $artisan ==> (
                new ListFailedCommand(
                    ($_connection, $_queue) ==> $queue->failedJobs(),
                )
            )->register($artisan),
            vec['queue:failed'],
        );
        await $db->close();
        return $output;
    }

    private static async function storeAs(
        Connection $db,
        string $id,
        string $name,
        string $payload,
    ): Awaitable<void> {
        await $db->execute(
            Sql::raw('UPDATE lara_jobs SET name = ')
                ->then(Sql::value($name))
                ->then(Sql::raw(', payload = '))
                ->then(Sql::value($payload))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($id)),
        );
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_list_failed_command_test(): Awaitable<void> {
    await (new QueueListFailedCommandTest())->run();
}
