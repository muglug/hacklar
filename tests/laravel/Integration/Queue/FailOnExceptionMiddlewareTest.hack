namespace Hacklar\Test\Laravel\Integration\Queue;

use type Illuminate\Queue\InteractsWithQueue;
use type Illuminate\Queue\Jobs\{FakeJob, Job};
use type Illuminate\Queue\Middleware\FailOnException;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/FailOnExceptionMiddlewareTest.php.
 *
 * The middleware runs around a handler that throws (see
 * QueueMiddlewareFixture) over a FakeJob that an InteractsWithQueue
 * object holds, whose assertFailed()/assertNotFailed() check the result.
 * Laravel's data provider rows are separate cases. FailOnException takes
 * exception classes through forExceptions(); the job-property case reads
 * the value from the job object the closure closes over, since the
 * closure receives the queue job rather than the command.
 */
final class FailOnExceptionMiddlewareTest extends TestCase {
    public async function test_middleware_fails_when_exception_is_in_list(
    ): Awaitable<void> {
        $job = await self::runJob(
            FailOnException::forExceptions(
                vec[\InvalidArgumentException::class],
            ),
            new \InvalidArgumentException(),
        );
        $job->assertFailed();
    }

    public async function test_middleware_does_not_fail_when_exception_is_not_in_list(
    ): Awaitable<void> {
        $job = await self::runJob(
            FailOnException::forExceptions(
                vec[\InvalidArgumentException::class],
            ),
            new \LogicException(),
        );
        $job->assertNotFailed();
    }

    public async function test_can_test_against_job_properties(
    ): Awaitable<void> {
        foreach (dict['abc' => true, 'tots' => false] as $value => $fails) {
            $command = new FailOnExceptionMiddlewareTestJob((string)$value);
            $job = await self::runJob(
                new FailOnException(
                    ($_e, Job $_job) ==> $command->value === 'abc',
                ),
                new \InvalidArgumentException(),
                $command,
            );
            $fails ? $job->assertFailed() : $job->assertNotFailed();
        }
    }

    private static async function runJob(
        FailOnException $middleware,
        \Throwable $thrown,
        ?FailOnExceptionMiddlewareTestJob $command = null,
    ): Awaitable<FailOnExceptionMiddlewareTestJob> {
        $command ??= new FailOnExceptionMiddlewareTestJob();
        $command->withFakeQueueInteractions();
        try {
            await QueueMiddlewareFixture::call(
                $command->job as FakeJob,
                vec[$middleware],
                $thrown,
            );
            self::fail('Did not throw exception');
        } catch (\Throwable $e) {
            self::assertSame($thrown, $e);
        }
        return $command;
    }
}

final class FailOnExceptionMiddlewareTestJob {
    use InteractsWithQueue;

    public function __construct(public ?string $value = null) {}
}

<<__EntryPoint>>
async function laravel_integration_queue_fail_on_exception_middleware_test(
): Awaitable<void> {
    await (new FailOnExceptionMiddlewareTest())->run();
}
