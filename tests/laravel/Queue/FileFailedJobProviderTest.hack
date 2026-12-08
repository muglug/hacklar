namespace Hacklar\Test\Laravel\Queue;

use type Hacklar\{Clock, FailedJob};
use type Illuminate\Queue\Failed\FileFailedJobProvider;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/FileFailedJobProviderTest.php.
 *
 * Records are Hacklar\FailedJob objects rather than the decoded stdClass
 * rows, so the assertEquals comparisons check each field; the failed_at
 * string stays in the file and the record carries its timestamp.
 * Carbon::setTestNow becomes a frozen Hacklar\Clock the provider reads.
 * Provider methods are async.
 */
final class FileFailedJobProviderTest extends TestCase {
    private string $path = '';
    private Clock $clock;
    private FileFailedJobProvider $provider;

    public function __construct() {
        $this->clock = new Clock('UTC', 1714305600);
        $this->provider = new FileFailedJobProvider('');
    }

    <<__Override>>
    protected function setUp(): void {
        $this->path = \tempnam(
            \sys_get_temp_dir() as string,
            'file_failed_job_provider_test',
        ) as string;
        $this->clock = new Clock('UTC', 1714305600);
        $this->provider =
            new FileFailedJobProvider($this->path, 100, null, $this->clock);
    }

    <<__Override>>
    protected function tearDown(): void {
        if (\file_exists($this->path)) \unlink($this->path);
    }

    public async function testCanLogFailedJobs(): Awaitable<void> {
        list($uuid, $exception) = await $this->logFailedJob();

        $failedJobs = await $this->provider->all();

        self::assertCount(1, $failedJobs);
        $this->assertLogged(
            $uuid,
            'connection',
            'queue',
            $exception,
            $failedJobs[0],
        );
    }

    public async function testCanRetrieveAllFailedJobs(): Awaitable<void> {
        list($uuidOne, $exceptionOne) = await $this->logFailedJob();
        list($uuidTwo, $exceptionTwo) = await $this->logFailedJob();

        $failedJobs = await $this->provider->all();

        self::assertCount(2, $failedJobs);
        $this->assertLogged(
            $uuidTwo,
            'connection',
            'queue',
            $exceptionTwo,
            $failedJobs[0],
        );
        $this->assertLogged(
            $uuidOne,
            'connection',
            'queue',
            $exceptionOne,
            $failedJobs[1],
        );
    }

    public async function testCanFindFailedJobs(): Awaitable<void> {
        list($uuid, $exception) = await $this->logFailedJob();

        $failedJob = await $this->provider->find($uuid);

        self::assertNotNull($failedJob);
        $this->assertLogged(
            $uuid,
            'connection',
            'queue',
            $exception,
            $failedJob as nonnull,
        );
    }

    public async function testNullIsReturnedIfJobNotFound(): Awaitable<void> {
        $uuid = (\bin2hex(\random_bytes(16)) as string);

        $failedJob = await $this->provider->find($uuid);

        self::assertNull($failedJob);
    }

    public async function testCanForgetFailedJobs(): Awaitable<void> {
        list($uuid, $_exception) = await $this->logFailedJob();

        await $this->provider->forget($uuid);

        $failedJob = await $this->provider->find($uuid);

        self::assertNull($failedJob);
    }

    public async function testCanFlushFailedJobs(): Awaitable<void> {
        await $this->logFailedJob();
        await $this->logFailedJob();

        await $this->provider->flush();

        $failedJobs = await $this->provider->all();

        self::assertEmpty($failedJobs);
    }

    public async function testCanFlushFailedJobsForASingleQueue(
    ): Awaitable<void> {
        await $this->logFailedJob('connection', 'emails');
        await $this->logFailedJob('connection', 'emails');
        await $this->logFailedJob('connection', 'default');

        await $this->provider->flush(null, 'emails');

        $failedJobs = await $this->provider->all();
        self::assertCount(1, $failedJobs);
        self::assertSame('default', $failedJobs[0]->queue);
    }

    public async function testCanFlushFailedJobsForASingleQueueByHours(
    ): Awaitable<void> {
        await $this->logFailedJob('connection', 'emails');
        await $this->logFailedJob('connection', 'default');

        $this->clock->advance(10 * 3600);
        await $this->logFailedJob('connection', 'emails');

        await $this->provider->flush(5, 'emails');

        self::assertCount(2, await $this->provider->all());
        self::assertSame(1, await $this->provider->count(null, 'emails'));
        self::assertSame(1, await $this->provider->count(null, 'default'));
    }

    public async function testCanPruneFailedJobs(): Awaitable<void> {
        await $this->logFailedJob();
        await $this->logFailedJob();

        await $this->provider->prune($this->clock->now()->modify('+1 day'));
        $failedJobs = await $this->provider->all();
        self::assertEmpty($failedJobs);

        await $this->logFailedJob();
        await $this->logFailedJob();

        await $this->provider->prune($this->clock->now()->modify('-1 day'));
        $failedJobs = await $this->provider->all();
        self::assertCount(2, $failedJobs);
    }

    public async function testCanPruneFailedJobsWithRelativeHours(
    ): Awaitable<void> {
        await $this->logFailedJob();
        await $this->logFailedJob();

        await $this->provider->prune($this->clock->now()->modify('+1 hour'));
        $failedJobs = await $this->provider->all();
        self::assertEmpty($failedJobs);

        await $this->logFailedJob();
        await $this->logFailedJob();

        await $this->provider->prune($this->clock->now()->modify('-1 hour'));
        $failedJobs = await $this->provider->all();
        self::assertCount(2, $failedJobs);
    }

    public async function testEmptyFailedJobsByDefault(): Awaitable<void> {
        $failedJobs = await $this->provider->all();

        self::assertEmpty($failedJobs);
    }

    public async function testJobsCanBeCounted(): Awaitable<void> {
        self::assertSame(0, await $this->provider->count());

        await $this->logFailedJob('database', 'default');
        self::assertSame(1, await $this->provider->count());

        await $this->logFailedJob('database', 'default');
        await $this->logFailedJob('another-connection', 'another-queue');
        self::assertSame(3, await $this->provider->count());
    }

    public async function testJobsCanBeCountedByConnection(): Awaitable<void> {
        await $this->logFailedJob('connection-1', 'default');
        await $this->logFailedJob('connection-2', 'default');
        self::assertSame(1, await $this->provider->count('connection-1'));
        self::assertSame(1, await $this->provider->count('connection-2'));

        await $this->logFailedJob('connection-1', 'default');
        self::assertSame(2, await $this->provider->count('connection-1'));
        self::assertSame(1, await $this->provider->count('connection-2'));
    }

    public async function testJobsCanBeCountedByQueue(): Awaitable<void> {
        await $this->logFailedJob('database', 'queue-1');
        await $this->logFailedJob('database', 'queue-2');
        self::assertSame(1, await $this->provider->count(null, 'queue-1'));
        self::assertSame(1, await $this->provider->count(null, 'queue-2'));

        await $this->logFailedJob('database', 'queue-1');
        self::assertSame(2, await $this->provider->count(null, 'queue-1'));
        self::assertSame(1, await $this->provider->count(null, 'queue-2'));
    }

    public async function testJobsCanBeCountedByQueueAndConnection(
    ): Awaitable<void> {
        await $this->logFailedJob('connection-1', 'queue-99');
        await $this->logFailedJob('connection-1', 'queue-99');
        await $this->logFailedJob('connection-2', 'queue-99');
        await $this->logFailedJob('connection-1', 'queue-1');
        await $this->logFailedJob('connection-2', 'queue-1');
        await $this->logFailedJob('connection-2', 'queue-1');

        self::assertSame(
            2,
            await $this->provider->count('connection-1', 'queue-99'),
        );
        self::assertSame(
            1,
            await $this->provider->count('connection-2', 'queue-99'),
        );
        self::assertSame(
            1,
            await $this->provider->count('connection-1', 'queue-1'),
        );
        self::assertSame(
            2,
            await $this->provider->count('connection-2', 'queue-1'),
        );
    }

    private async function logFailedJob(
        string $connection = 'connection',
        string $queue = 'queue',
    ): Awaitable<(string, \Exception)> {
        $uuid = (\bin2hex(\random_bytes(16)) as string);
        $exception = new \Exception('Something went wrong at job ['.$uuid.'].');
        await $this->provider->log(
            $connection,
            $queue,
            (\json_encode(dict['uuid' => $uuid]) as string),
            $exception,
        );
        return tuple($uuid, $exception);
    }

    private function assertLogged(
        string $uuid,
        string $connection,
        string $queue,
        \Exception $exception,
        FailedJob $job,
    ): void {
        self::assertSame($uuid, $job->id);
        self::assertSame($connection, $job->connection);
        self::assertSame($queue, $job->queue);
        self::assertSame(
            (\json_encode(dict['uuid' => $uuid]) as string),
            $job->payload,
        );
        self::assertSame(
            (string)\mb_convert_encoding($exception->__toString(), 'UTF-8'),
            $job->exception,
        );
        self::assertSame($this->clock->timestamp(), $job->failedAt);
    }
}

<<__EntryPoint>>
async function laravel_queue_file_failed_job_provider_test(): Awaitable<void> {
    await (new FileFailedJobProviderTest())->run();
}
