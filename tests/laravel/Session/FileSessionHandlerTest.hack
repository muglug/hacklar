namespace Hacklar\Test\Laravel\Session;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Filesystem\{Filesystem, FilesystemPaths};
use type Illuminate\Session\FileSessionHandler;
use function Illuminate\Filesystem\join_paths;

/**
 * Port of laravel/framework tests/Session/FileSessionHandlerTest.php.
 *
 * The test double for the Filesystem is FileSessionTestFilesystem, which
 * answers isFile, lastModified and sharedGet from fixtures, records
 * put and delete calls, and fails on calls the test did not expect.
 * Carbon::setTestNow becomes a frozen Hacklar\Clock given to the handler.
 * The handler's read, write, destroy and gc are async, and gc's fixture
 * directory is a fresh temporary directory rather than one beside the test.
 */
final class FileSessionHandlerTest extends TestCase {
    <<__LateInit>> private FileSessionTestFilesystem $files;
    <<__LateInit>> private FileSessionHandler $sessionHandler;

    <<__Override>>
    protected function setUp(): void {
        $this->files = new FileSessionTestFilesystem();
        $this->sessionHandler =
            new FileSessionHandler($this->files, '/path/to/sessions', 30);
    }

    public function test_open(): void {
        self::assertTrue(
            $this->sessionHandler->open('/path/to/sessions', 'session_name'),
        );
    }

    public function test_close(): void {
        self::assertTrue($this->sessionHandler->close());
    }

    public function test_it_creates_session_ids(): void {
        $sessionId = $this->sessionHandler->create_sid();

        self::assertNotEmpty($sessionId);
    }

    public function test_validate_id_checks_file_exists(): void {
        $sessionId = 'session_id';
        $path = '/path/to/sessions/'.$sessionId;

        $this->files->isFile[$path] = true;

        self::assertTrue($this->sessionHandler->validateId($sessionId));
    }

    public async function test_read_returns_data_when_file_exists_and_is_valid(
    ): Awaitable<void> {
        $sessionId = 'session_id';
        $path = '/path/to/sessions/'.$sessionId;
        $clock = new Clock('UTC', self::timestamp('2025-02-02 01:30:00'));
        $sessionHandler = new FileSessionHandler(
            $this->files,
            '/path/to/sessions',
            30,
            $clock,
        );
        // Set up expectations
        $this->files->isFile[$path] = true;

        $minutesAgo30 = self::timestamp('2025-02-02 01:00:00');
        $this->files->lastModified[$path] = $minutesAgo30;
        $this->files->sharedGet[$path] = 'session_data';

        $result = await $sessionHandler->read($sessionId);

        self::assertSame('session_data', $result);
    }

    public async function test_read_returns_data_when_file_exists_but_expired(
    ): Awaitable<void> {
        $sessionId = 'session_id';
        $path = '/path/to/sessions/'.$sessionId;
        $clock = new Clock('UTC', self::timestamp('2025-02-02 01:30:01'));
        $sessionHandler = new FileSessionHandler(
            $this->files,
            '/path/to/sessions',
            30,
            $clock,
        );
        // Set up expectations; sharedGet has no fixture, so a call fails.
        $this->files->isFile[$path] = true;

        $minutesAgo30 = self::timestamp('2025-02-02 01:00:00');
        $this->files->lastModified[$path] = $minutesAgo30;

        $result = await $sessionHandler->read($sessionId);

        self::assertSame('', $result);
    }

    public async function test_read_returns_empty_string_when_file_does_not_exist(
    ): Awaitable<void> {
        $sessionId = 'non_existing_session_id';
        $path = '/path/to/sessions/'.$sessionId;

        // Set up expectations
        $this->files->isFile[$path] = false;

        $result = await $this->sessionHandler->read($sessionId);

        self::assertSame('', $result);
    }

    public async function test_write_stores_data(): Awaitable<void> {
        $sessionId = 'session_id';
        $data = 'session_data';

        $result = await $this->sessionHandler->write($sessionId, $data);

        self::assertSame(
            vec[tuple('/path/to/sessions/'.$sessionId, $data, true)],
            $this->files->puts,
        );
        self::assertTrue($result);
    }

    public async function test_destroy_deletes_session_file(): Awaitable<void> {
        $sessionId = 'session_id';

        $result = await $this->sessionHandler->destroy($sessionId);

        self::assertSame(
            vec['/path/to/sessions/'.$sessionId],
            $this->files->deletes,
        );
        self::assertTrue($result);
    }

    public async function test_gc_deletes_old_session_files(): Awaitable<void> {
        $directory = \realpath(\HH\Lib\OS\mkdtemp(
            \sys_get_temp_dir().'/larahack-file-session.XXXXXX',
        )) as string;
        $session = new FileSessionHandler($this->files, $directory, 30);
        // Set up expectations for Filesystem
        $this->files->deleteResults[join_paths($directory, 'a2')] = false;
        $this->files->deleteResults[join_paths($directory, 'a3')] = true;
        $this->files->listsFiles = true;

        try {
            \touch($directory.'/a1', \time() - 3); // last modified: 3 sec ago
            \touch($directory.'/a2', \time() - 5); // last modified: 5 sec ago
            \touch($directory.'/a3', \time() - 7); // last modified: 7 sec ago

            // act:
            $count = await $session->gc(5);

            self::assertEquals(2, $count);
            self::assertSame(
                vec[join_paths($directory, 'a2'), join_paths($directory, 'a3')],
                $this->files->deletes,
            );
        } finally {
            \unlink($directory.'/a1');
            \unlink($directory.'/a2');
            \unlink($directory.'/a3');

            \rmdir($directory);
        }
    }

    private static function timestamp(string $time): int {
        return (new \DateTimeImmutable($time, new \DateTimeZone('UTC')))
            ->getTimestamp();
    }
}

// Laravel's test mocks Filesystem; this subclass answers from fixtures and
// records the writes and deletes.
final class FileSessionTestFilesystem extends Filesystem {
    public dict<string, bool> $isFile = dict[];
    public dict<string, int> $lastModified = dict[];
    public dict<string, string> $sharedGet = dict[];
    public dict<string, bool> $deleteResults = dict[];
    public bool $listsFiles = false;
    public vec<(string, string, bool)> $puts = vec[];
    public vec<string> $deletes = vec[];

    <<__Override>>
    public function isFile(string $file): bool {
        invariant(
            \HH\Lib\C\contains_key($this->isFile, $file),
            'Unexpected isFile(%s)',
            $file,
        );
        return $this->isFile[$file];
    }

    <<__Override>>
    public function lastModified(string $path): ?int {
        invariant(
            \HH\Lib\C\contains_key($this->lastModified, $path),
            'Unexpected lastModified(%s)',
            $path,
        );
        return $this->lastModified[$path];
    }

    <<__Override>>
    public function sharedGet(string $path): string {
        invariant(
            \HH\Lib\C\contains_key($this->sharedGet, $path),
            'Unexpected sharedGet(%s)',
            $path,
        );
        return $this->sharedGet[$path];
    }

    <<__Override>>
    public function put(
        string $path,
        string $contents,
        bool $lock = false,
    ): ?int {
        $this->puts[] = tuple($path, $contents, $lock);
        return null;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Overrides Filesystem::delete. */
    <<__Override>>
    public function delete(FilesystemPaths $paths, string ...$morePaths): bool {
        invariant(
            $paths is string && \HH\Lib\C\is_empty($morePaths),
            'Unexpected delete arguments',
        );
        $this->deletes[] = $paths;
        return $this->deleteResults[$paths] ?? true;
    }

    <<__Override>>
    public function files(
        string $directory,
        bool $hidden = false,
        \Illuminate\Filesystem\FilesystemDepth $depth = 0,
    ): vec<\SplFileInfo> {
        invariant($this->listsFiles, 'Unexpected files(%s)', $directory);
        return parent::files($directory, $hidden, $depth);
    }
}

<<__EntryPoint>>
async function laravel_session_file_session_handler_test(): Awaitable<void> {
    await (new FileSessionHandlerTest())->run();
}
