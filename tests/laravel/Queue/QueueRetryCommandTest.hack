namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\JobQueue;
use type Illuminate\Queue\Console\RetryCommand;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueRetryCommandTest.php.
 *
 * Failed jobs are real failures on queues over an in-memory SQLite
 * database, and the queue's retry puts the stored delivery back with its
 * attempts reset, where Laravel's command decodes the payload and pushes
 * it again; the retried job is checked by the queue's size and attempt
 * count rather than a mocked queue's push.
 *
 * testRetriesJobsWithinTheGivenIdRange checks IDs that are not found: job
 * IDs are hex, so a numeric --range (a comma-separated list here) names
 * IDs no store holds.
 *
 * Left out:
 * - testRetriesSingleJobByPushingItsRawPayloadWithOptions,
 *   testPassesQueueableOptionsToTheQueueWhenRetryingASingleJob,
 *   testRefreshesTheRetryUntilTimestampWhenTheJobDefinesRetryUntil and
 *   testRefreshesTheRetryUntilTimestampWhenTheJobDefinesRetryForAttribute:
 *   the stored delivery keeps its own options and its policy computes the
 *   retry window when it runs.
 * - The collection, lazy collection and missing-model cases
 *   (testRetriesCollectionOfJobs,
 *   testRetriesALazyCollectionOfJobsAndDoesNotResolveThemAllEagerly,
 *   testItResetsAttemptsCountWhenRetryingACollectionOfJobs,
 *   testRefreshesTheRetryUntilTimestampWhenRetryingACollectionOfJobs,
 *   testDisplaysErrorWhenTheGivenIdResolvesToAnEmptyCollection,
 *   testDisplaysErrorWhenTheGivenIdResolvesToAnEmptyLazyCollection,
 *   testContinuesRetryingRemainingJobsAfterAnIdResolvesToAnEmptyCollection,
 *   testRetriesAMixtureOfSingleJobsAndCollectionsOfJobs,
 *   testForgetsJobsUsingTheCollectionKeyRatherThanTheJobId,
 *   testForgetsJobsUsingTheCollectionKeyWhenTheCollectionIsNotKeyed,
 *   testDispatchesRetryRequestedEventForEveryJobInACollection,
 *   testStopsRetryingWhenAJobInACollectionFailsToBePushed,
 *   testRetriesRemainingJobsWhenAJobsModelNoLongerExists,
 *   testRetriesJobWithoutQueueableOptionsWhenItsModelNoLongerExists,
 *   testOutputsAnEntryForEveryJobInACollection,
 *   testRetriesCollectionsOfJobsWhenRetryingAllFailedJobs and
 *   testRetriesTheSameJobTwiceWhenItAppearsInTwoCollections): a failed
 *   job ID names one stored delivery; a provider never returns a
 *   collection of jobs, and a payload carries no serialized model.
 * - testDispatchesRetryRequestedEventWhenRetryingASingleJob and
 *   testDispatchesTheEventBeforePushingAndForgetsTheJobAfterwards:
 *   JobRetryRequested goes to the queue's delivery events, which
 *   tests/failed_job_provider.hack covers.
 */
final class QueueRetryCommandTest extends TestCase {
    public async function testRetriesSingleJobByPushingItsRawPayload(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());
        $id = await QueueCommandFixture::fail($jobs);

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', $id]);

        self::assertStringContainsString($id, $output);
        self::assertStringContainsString('DONE', $output);
        self::assertSame(1, await $jobs->size());
        self::assertSame(0, await $jobs->failedJobs()->count());
    }

    public async function testDisplaysErrorWhenJobIsNotFound(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', '123']);

        self::assertStringContainsString(
            'Unable to find failed job with ID [123].',
            $output,
        );
    }

    public async function testRetriesAllFailedJobsUsingTheProvidersIds(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());
        await QueueCommandFixture::fail($jobs);
        await QueueCommandFixture::fail($jobs);

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', 'all']);

        self::assertStringContainsString(
            'Pushing failed queue jobs back onto the queue.',
            $output,
        );
        self::assertStringContainsString('DONE', $output);
        self::assertSame(2, await $jobs->size());
    }

    public async function testRetriesJobsOnTheSpecifiedQueue(
    ): Awaitable<void> {
        $jobs = QueueCommandFixture::queue(
            await QueueCommandFixture::database(),
            'emails',
        );
        await QueueCommandFixture::fail($jobs);

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', '--queue=emails']);

        self::assertStringContainsString('DONE', $output);
        self::assertSame(1, await $jobs->size());
    }

    public async function testDisplaysErrorWhenTheSpecifiedQueueHasNoFailedJobs(
    ): Awaitable<void> {
        $jobs = QueueCommandFixture::queue(
            await QueueCommandFixture::database(),
            'emails',
        );

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', '--queue=emails']);

        self::assertStringContainsString(
            'Unable to find failed jobs for queue [emails].',
            $output,
        );
        self::assertStringContainsString('No retryable jobs found.', $output);
    }

    public async function testRetriesJobsWithinTheGivenIdRange(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', '--range=1-3,x-y']);

        foreach (vec['1', '2', '3'] as $id)
            self::assertStringContainsString(
                'Unable to find failed job with ID ['.$id.'].',
                $output,
            );
        self::assertStringNotContainsString('[x', $output);
    }

    public async function testDisplaysInfoWhenThereAreNoJobsToRetry(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', 'all']);

        self::assertStringContainsString('No retryable jobs found.', $output);
    }

    public async function testItResetsAttemptsCountWhenRetryingAJob(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());
        $id = await QueueCommandFixture::fail($jobs);
        self::assertSame(1, (await $jobs->failedJobs()->find($id))?->attempts);

        await self::retry($jobs, vec['queue:retry', $id]);
        try {
            await $jobs->workOne();
        } catch (\DomainException $_) {
        }

        self::assertSame(1, (await $jobs->failedJobs()->find($id))?->attempts);
    }

    public async function testContinuesRetryingRemainingJobsAfterAJobIsNotFound(
    ): Awaitable<void> {
        $jobs =
            QueueCommandFixture::queue(await QueueCommandFixture::database());
        $id = await QueueCommandFixture::fail($jobs);

        list($_exitCode, $output) =
            await self::retry($jobs, vec['queue:retry', '1', $id]);

        self::assertStringContainsString(
            'Unable to find failed job with ID [1].',
            $output,
        );
        self::assertStringContainsString('DONE', $output);
        self::assertSame(1, await $jobs->size());
    }

    private static function retry(
        JobQueue $jobs,
        vec<string> $arguments,
    ): Awaitable<(int, string)> {
        return QueueCommandFixture::run(
            $artisan ==> (
                new RetryCommand(($_c, $_q) ==> $jobs->failedJobs())
            )->register($artisan),
            $arguments,
        );
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_retry_command_test(): Awaitable<void> {
    await (new QueueRetryCommandTest())->run();
}
