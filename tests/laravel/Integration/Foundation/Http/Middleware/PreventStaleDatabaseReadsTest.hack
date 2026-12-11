namespace Hacklar\Test\Laravel\Integration\Foundation\Http\Middleware;

use namespace HH\Lib\Vec;
use type Hacklar\{ReadWriteConnection, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Middleware;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Database\DatabaseManager;
use type Illuminate\Foundation\Http\Middleware\PreventStaleDatabaseReads;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Session\{ArraySessionHandler, Store};

/**
 * Port of laravel/framework
 * tests/Integration/Foundation/Http/Middleware/PreventStaleDatabaseReadsTest.php.
 *
 * The routes become direct calls of the middleware: each request carries
 * the same array session (StartSession's job), and the "read" and "write"
 * routes run select 1 or a select 1 statement on the default connection, a
 * read/write pair of SQLite files. The frozen clock is a Hacklar\Clock
 * given to the middleware (Laravel's freezeTime() and travel()), and the
 * read/write type is read from the writer's and reader's query logs, as
 * each side keeps its own. for(10) takes the manager and the clock.
 */
final class PreventStaleDatabaseReadsTest extends TestCase {
    const int NOW = 1700000000;

    private ?DatabaseManager $manager = null;
    private ?ReadWriteConnection $connection = null;
    private \Hacklar\Clock $clock;
    private Store $session;
    private string $readPath = '';
    private string $writePath = '';

    public function __construct() {
        $this->clock = new \Hacklar\Clock('UTC', self::NOW);
        $this->session =
            new Store('laravel_session', new ArraySessionHandler(120));
    }

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        try {
            await $this->setUpConnection();
            await $test();
        } finally {
            if (\is_file($this->readPath)) \unlink($this->readPath);
            if (\is_file($this->writePath)) \unlink($this->writePath);
        }
    }

    private async function setUpConnection(): Awaitable<void> {
        $dir = \sys_get_temp_dir().'/stale-reads-'.\getmypid();
        $this->readPath = $dir.'-read.sqlite';
        $this->writePath = $dir.'-write.sqlite';
        \touch($this->readPath);
        \touch($this->writePath);
        $config = dict[
            'driver' => 'sqlite',
            'read' => dict['database' => $this->readPath],
            'write' => dict['database' => $this->writePath],
        ];
        $container = new Container();
        $container->instance<Repository>(new Repository(dict[
            'database' => dict[
                'default' => 'testing',
                'connections' => dict['testing' => $config],
            ],
        ]));
        $manager = new DatabaseManager($container);
        $this->connection = await $manager->connectUsing('testing', $config);
        $this->manager = $manager;
        $this->clock = new \Hacklar\Clock('UTC', self::NOW);
        $this->session =
            new Store('laravel_session', new ArraySessionHandler(120));
    }
    public async function testReadsUseTheReadConnectionWithoutARecentWrite(
    ): Awaitable<void> {
        $this->enableQueryLog();
        await $this->read();
        self::assertSame('read', $this->lastReadWriteType());
    }

    public async function testReadsUseTheWriteConnectionAfterAWrite(
    ): Awaitable<void> {
        await $this->write();
        $this->writer()->forgetRecordModificationState();
        $this->enableQueryLog();
        $this->travel(2);
        await $this->read();
        self::assertSame('write', $this->lastReadWriteType());
    }

    public async function testReadsUseTheReadConnectionOnceTheDelayHasPassed(
    ): Awaitable<void> {
        await $this->write();
        $this->writer()->forgetRecordModificationState();
        $this->enableQueryLog();
        $this->travel(3);
        await $this->read();
        self::assertSame('read', $this->lastReadWriteType());
    }

    public async function testTheDelayCanBeCustomized(): Awaitable<void> {
        await $this->write();
        $this->writer()->forgetRecordModificationState();
        $this->enableQueryLog();
        $this->travel(10);
        await $this->read(
            PreventStaleDatabaseReads::for(
                $this->manager as nonnull,
                10,
                $this->clock,
            ),
        );
        self::assertSame('write', $this->lastReadWriteType());
    }

    public async function testTheConnectionStopsBeingStickyOnceTheDelayHasPassed(
    ): Awaitable<void> {
        await $this->write();
        $this->writer()->forgetRecordModificationState();
        await $this->read();
        $this->enableQueryLog();
        $this->travel(3);
        await $this->read();
        self::assertSame('read', $this->lastReadWriteType());
    }

    private function middleware(): Middleware {
        $middleware = new PreventStaleDatabaseReads(
            $this->manager as nonnull,
            $this->clock,
        );
        return ($request, $next) ==> $middleware->handle($request, $next);
    }

    private async function read(
        ?Middleware $middleware = null,
    ): Awaitable<void> {
        $response = await $this->send(
            $middleware ?? $this->middleware(),
            async () ==> {
                await ($this->connection as nonnull)->select(
                    Sql::raw('select 1'),
                );
            },
        );
        self::assertSame(200, $response->status());
    }

    private async function write(): Awaitable<void> {
        $request = Request::create('/write', 'POST');
        $request->setSession($this->session);
        $response = await ($this->middleware())(
            $request,
            async $_ ==> {
                await $this->writer()->statement(Sql::raw('select 1'));
                return new Response('');
            },
        );
        self::assertSame(200, $response->status());
    }

    private async function send(
        Middleware $middleware,
        (function(): Awaitable<void>) $route,
    ): Awaitable<Response> {
        $request = Request::create('/read');
        $request->setSession($this->session);
        return await $middleware($request, async $_ ==> {
            await $route();
            return new Response('');
        });
    }

    private function writer(): \Illuminate\Database\Connection {
        return ($this->connection as nonnull)->writer();
    }

    private function enableQueryLog(): void {
        $connection = $this->connection as nonnull;
        $connection->writer()->flushQueryLog();
        $connection->writer()->enableQueryLog();
        ($connection->reader() as nonnull)->flushQueryLog();
        ($connection->reader() as nonnull)->enableQueryLog();
    }

    // The type of the one query logged since enableQueryLog().
    private function lastReadWriteType(): ?string {
        $connection = $this->connection as nonnull;
        $entries = Vec\concat(
            $connection->writer()->getQueryLog(),
            ($connection->reader() as nonnull)->getQueryLog(),
        );
        self::assertCount(1, $entries);
        return $entries[0]['readWriteType'];
    }

    private function travel(int $seconds): void {
        $this->clock->setTestNow(
            (new \DateTimeImmutable('@'.(string)(self::NOW + $seconds))),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_http_middleware_prevent_stale_database_reads_test(
): Awaitable<void> {
    await (new PreventStaleDatabaseReadsTest())->run();
}
