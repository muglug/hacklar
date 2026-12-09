namespace Hacklar\Test\Laravel\Integration\Queue;

use type HackCompat\Queue\Codable;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\Dispatcher as BusDispatcher;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Queue\{ShouldBeEncrypted, ShouldQueue};
use type Illuminate\Database\Connection;
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Support\Facades\{Bus, Facade};

/**
 * Port of laravel/framework tests/Integration/Queue/JobEncryptionTest.php.
 *
 * Hack differences: the jobs are Codable classes whose queued command is
 * the typed JSON from their generated codec (bin/job-codecs), so the
 * unencrypted case reads that JSON where Laravel unserializes the job. The
 * database queue is a Hacklar\JobQueue over an in-memory SQLite database
 * (its lara_jobs table), Bus dispatches the codec's bus command to it, and
 * Queue::pop()->fire() is the queue's workOne() running the handler
 * registered with manageTyped(). decrypt() is the codec's sealed-command
 * check: an encrypted job's command is an opaque string that decodes back
 * to the job, and a plain command is rejected for an encrypted job.
 */
final class JobEncryptionTest extends TestCase {
    private ?Connection $db = null;
    private ?\Hacklar\JobQueue $jobs = null;
    private static bool $encryptedRan = false;
    private static bool $nonEncryptedRan = false;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        await $this->setUpDatabaseQueue();
        try {
            await $test();
        } finally {
            await $this->tearDownDatabaseQueue();
        }
    }

    private async function setUpDatabaseQueue(): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $this->db = $db;
        $container = new Container();
        Container::setInstance($container);
        $container->instance<Encrypter>(
            new Encrypter(
                Encrypter::generateKey(\Hacklar\Cipher::AES256CBC),
                \Hacklar\Cipher::AES256CBC,
            ),
        );
        $jobs = new \Hacklar\JobQueue($db);
        $jobs->manageTyped(
            JobEncryptionTestEncryptedJob::jobCodec(),
            async ($_attempt, $_job) ==> {
                self::$encryptedRan = true;
            },
        );
        $jobs->manageTyped(
            JobEncryptionTestNonEncryptedJob::jobCodec(),
            async ($_attempt, $_job) ==> {
                self::$nonEncryptedRan = true;
            },
        );
        $this->jobs = $jobs;
        Bus::swap(new BusDispatcher(($_connection, $_queue) ==> $jobs));
    }

    private async function tearDownDatabaseQueue(): Awaitable<void> {
        self::$encryptedRan = false;
        self::$nonEncryptedRan = false;
        Facade::clearResolvedInstances();
        Container::setInstance(new Container());
        await ($this->db as nonnull)->close();
    }

    public async function testEncryptedJobPayloadIsStoredEncrypted(
    ): Awaitable<void> {
        $codec = JobEncryptionTestEncryptedJob::jobCodec();
        await Bus::dispatch(
            $codec->command(new JobEncryptionTestEncryptedJob()),
        );

        $payload = await $this->storedPayload();
        $command = self::command($payload);
        self::assertTrue($command is string && $command !== '');
        self::assertFalse(\HH\Lib\Str\contains($payload, 'classified'));
        self::assertSame(
            'classified',
            (await $codec->decode($this->db as nonnull, $payload))->secret,
        );
    }

    public async function testNonEncryptedJobPayloadIsStoredRaw(
    ): Awaitable<void> {
        await Bus::dispatch(
            JobEncryptionTestNonEncryptedJob::jobCodec()
                ->command(new JobEncryptionTestNonEncryptedJob()),
        );

        $payload = await $this->storedPayload();
        self::assertSame(dict['secret' => 'public'], self::command($payload));
        await self::assertThrowsAsync(
            \Illuminate\Queue\InvalidPayloadException::class,
            () ==> JobEncryptionTestEncryptedJob::jobCodec()->decode(
                $this->db as nonnull,
                \HH\Lib\Str\replace(
                    $payload,
                    \json_encode(nameof JobEncryptionTestNonEncryptedJob)
                        as string,
                    \json_encode(nameof JobEncryptionTestEncryptedJob)
                        as string,
                ),
            ),
        );
    }

    public async function testQueueCanProcessEncryptedJob(): Awaitable<void> {
        await Bus::dispatch(
            JobEncryptionTestEncryptedJob::jobCodec()
                ->command(new JobEncryptionTestEncryptedJob()),
        );

        self::assertTrue(await ($this->jobs as nonnull)->workOne());
        self::assertTrue(self::$encryptedRan);
    }

    public async function testQueueCanProcessUnEncryptedJob(): Awaitable<void> {
        await Bus::dispatch(
            JobEncryptionTestNonEncryptedJob::jobCodec()
                ->command(new JobEncryptionTestNonEncryptedJob()),
        );

        self::assertTrue(await ($this->jobs as nonnull)->workOne());
        self::assertTrue(self::$nonEncryptedRan);
    }

    private async function storedPayload(): Awaitable<string> {
        $rows = (
            await ($this->db as nonnull)->execute(
                \Hacklar\Sql::raw('SELECT payload FROM lara_jobs'),
            )
        )['rows'];
        self::assertCount(1, $rows);
        return (string)($rows[0]['payload'] ?? '');
    }

    // The queued command inside the stored payload.
    private static function command(string $payload): mixed {
        $fields = \Hacklar\QueuedCommand::decodeJson($payload);
        return $fields is dict<_, _> ? $fields['command'] ?? null : null;
    }
}

final class JobEncryptionTestEncryptedJob
    implements ShouldQueue, ShouldBeEncrypted, Codable {
    use \Illuminate\Bus\Queueable;
    use \TestJobCodecs\Hacklar\Test\Laravel\Integration\Queue\JobEncryptionTestEncryptedJobCodec;

    public function __construct(public string $secret = 'classified') {}
}

final class JobEncryptionTestNonEncryptedJob implements ShouldQueue, Codable {
    use \Illuminate\Bus\Queueable;
    use \TestJobCodecs\Hacklar\Test\Laravel\Integration\Queue\JobEncryptionTestNonEncryptedJobCodec;

    public function __construct(public string $secret = 'public') {}
}

<<__EntryPoint>>
async function laravel_integration_queue_job_encryption_test(
): Awaitable<void> {
    await (new JobEncryptionTest())->run();
}
