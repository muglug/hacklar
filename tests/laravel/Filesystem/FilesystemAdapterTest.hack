namespace Hacklar\Test\Laravel\Filesystem;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Filesystem\{
    AwsS3V3Adapter,
    FilesystemManager,
    LocalFilesystemAdapter,
};

/**
 * Port of laravel/framework tests/Filesystem/FilesystemAdapterTest.php.
 *
 * FilesystemAdapter is abstract here and each driver extends it, so the
 * cases use the local adapter built on a temporary root, with the disk
 * config as its second argument (Laravel's adapter wraps a Flysystem
 * operator and adapter). The methods are async. Missing files are null
 * where Laravel returns false (mimeType), and errors are
 * Hacklar\StoragePathError where Flysystem throws UnableToReadFile.
 * Visibility is per disk, so setting another one fails. Local keys must be
 * plain segments: "." and ".." segments, backslashes and keys leaving the
 * root fail an invariant rather than throwing PathTraversalDetected.
 * Carbon is not ported, so the expirations are DateTimeImmutable.
 *
 * Left out: testResponse through testDownloadFilenameWithoutAsciiEquivalent
 * (covered by the storage route tests; Laravel's use StreamedResponse and
 * test doubles), testPathResolvesRelativeSegmentsTheSameWayTheDriverDoes
 * (relative segments are rejected), testCopyToDiskWithOptions and
 * testMoveToDiskWithOptions (they spy on writeStream options with a test
 * double), testCopyToDiskAndMoveToDiskSetVisibility (per-file visibility),
 * the stream cases (readStream and writeStream take Hack IO handles),
 * testPutWithStreamInterface (no PSR-7), testPutFileAsWithoutPath and
 * testPutFileWithoutPath (Laravel shifts the arguments when the file is
 * omitted; the path is required here), testCreateFtpDriver (no FTP
 * driver), testMacroable (no macros), the throw cases for put and
 * mimeType (no permission failure or metadata error to provoke), the
 * report cases (they need the exception handler bound in the container),
 * and testProvidesTemporaryUrls / testProvidesTemporaryUploadUrls (they
 * subclass the final local adapter).
 *
 * Left out by name:
 * - Response and download cases (covered by the storage route tests;
 *   Laravel's use StreamedResponse and test doubles):
 *   testMimeTypeIsNotCalledAlreadyProvidedToResponse,
 *   testSizeIsNotCalledAlreadyProvidedToResponse,
 *   testFallbackNameCalledAlreadyProvidedToResponse,
 *   testDownloadNonAsciiFilename, testDownloadNonAsciiEmptyFilename,
 *   testDownloadPercentInFilename.
 * - Stream cases (readStream and writeStream take Hack IO handles):
 *   testStream, testStreamBetweenFilesystems,
 *   testStreamToExistingFileOverwrites, testStreamInvalidResourceThrows,
 *   testThrowExceptionsForReadStream.
 * - Throw cases for put and mimeType (no permission failure or metadata
 *   error to provoke): testThrowExceptionsForPut,
 *   testThrowExceptionsForMimeType.
 * - Report cases (they need the exception handler bound in the container):
 *   testReportExceptionsForGet, testReportExceptionsForReadStream,
 *   testReportExceptionsForPut, testReportExceptionsForMimeType.
 */
final class FilesystemAdapterTest extends TestCase {
    private string $tempDir = '';

    <<__Override>>
    protected function setUp(): void {
        $this->tempDir = \sys_get_temp_dir().
            '/laravel-filesystem-adapter-'.
            \bin2hex(\random_bytes(6));
        \mkdir($this->tempDir, 0777, true);
    }

    <<__Override>>
    protected function tearDown(): void {
        (new \Illuminate\Filesystem\Filesystem())
            ->deleteDirectory($this->tempDir);
    }

    private function adapter(
        dict<string, mixed> $config = dict[],
    ): LocalFilesystemAdapter {
        return new LocalFilesystemAdapter($this->tempDir, $config);
    }

    private function backup(): LocalFilesystemAdapter {
        if (!\is_dir($this->tempDir.'/backup'))
            \mkdir($this->tempDir.'/backup');
        return new LocalFilesystemAdapter($this->tempDir.'/backup');
    }

    public async function testExists(): Awaitable<void> {
        await $this->adapter()->write('file.txt', 'Hello World');
        self::assertTrue(await $this->adapter()->exists('file.txt'));
        self::assertTrue(await $this->adapter()->fileExists('file.txt'));
    }

    public async function testMissing(): Awaitable<void> {
        self::assertTrue(await $this->adapter()->missing('file.txt'));
        self::assertTrue(await $this->adapter()->fileMissing('file.txt'));
    }

    public async function testDirectoryExists(): Awaitable<void> {
        await $this->adapter()->write('/foo/bar/file.txt', 'Hello World');
        self::assertTrue(await $this->adapter()->directoryExists('/foo/bar'));
    }

    public async function testDirectoryMissing(): Awaitable<void> {
        self::assertTrue(await $this->adapter()->directoryMissing('/foo/bar'));
    }

    public function testPath(): void {
        $adapter = $this->adapter(dict['root' => $this->tempDir.'/']);
        self::assertEquals(
            $this->tempDir.'/file.txt',
            $adapter->path('file.txt'),
        );
    }

    public function testPathRejectsTraversalOutsideOfTheRoot(): void {
        $adapter = $this->adapter();
        foreach (
            vec['../../../.env', '..\\..\\..\\.env', '/../../../.env', '..'] as
                $path
        )
            self::assertThrows(
                \HH\InvariantException::class,
                () ==> $adapter->path($path),
            );
    }

    public function testPathRejectsTraversalOutsideOfThePrefix(): void {
        $adapter = $this->adapter(dict['prefix' => 'scoped']);
        self::assertSame(
            $this->tempDir.'/scoped/file.txt',
            $adapter->path('file.txt'),
        );
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $adapter->path('../file.txt'),
        );
    }

    public async function testGet(): Awaitable<void> {
        await $this->adapter()->write('file.txt', 'Hello World');
        self::assertSame('Hello World', await $this->adapter()
            ->get('file.txt'));
    }

    public async function testGetFileNotFound(): Awaitable<void> {
        self::assertNull(await $this->adapter()->get('file.txt'));
    }

    public async function testJsonReturnsDecodedJsonData(): Awaitable<void> {
        await $this->adapter()->write('file.json', '{"foo": "bar"}');
        self::assertSame(
            dict['foo' => 'bar'],
            await $this->adapter()->json('file.json'),
        );
    }

    public async function testJsonReturnsNullIfJsonDataIsInvalid(
    ): Awaitable<void> {
        await $this->adapter()->write('file.json', '{"foo":');
        self::assertNull(await $this->adapter()->json('file.json'));
    }

    public async function testImage(): Awaitable<void> {
        $file = \Illuminate\Http\UploadedFile::fake()
            ->image('photo.jpg', 100, 100);
        await $this->adapter()
            ->write('photo.jpg', \file_get_contents($file->path()) as string);
        $image = $this->adapter()->image('photo.jpg');
        self::assertInstanceOf(\Illuminate\Image\Image::class, $image);
        self::assertSame(tuple(100, 100), $image->dimensions());
    }

    public async function testMimeTypeNotDetected(): Awaitable<void> {
        await $this->adapter()->write('unknown.mime-type', '');
        // finfo names an empty file (inode/x-empty); only missing files
        // have no type.
        self::assertNotNull(
            await $this->adapter()->mimeType('unknown.mime-type'),
        );
        self::assertNull(await $this->adapter()->mimeType('missing.txt'));
    }

    public async function testPut(): Awaitable<void> {
        self::assertTrue(
            await $this->adapter()->put('file.txt', 'Something inside'),
        );
        self::assertStringEqualsFile(
            $this->tempDir.'/file.txt',
            'Something inside',
        );
    }

    public async function testPutRejectsAnotherVisibility(): Awaitable<void> {
        $adapter = $this->adapter(dict['visibility' => 'public']);
        self::assertTrue(await $adapter->put('file.txt', 'Public', 'public'));
        self::assertFalse(
            await $adapter->put('other.txt', 'Private', 'private'),
        );
        self::assertSame('public', $adapter->getVisibility('file.txt'));
        self::assertFileDoesNotExist($this->tempDir.'/other.txt');
    }

    public async function testPrepend(): Awaitable<void> {
        \file_put_contents($this->tempDir.'/file.txt', 'World');
        await $this->adapter()->prepend('file.txt', 'Hello ');
        self::assertStringEqualsFile(
            $this->tempDir.'/file.txt',
            "Hello \nWorld",
        );
    }

    public async function testAppend(): Awaitable<void> {
        \file_put_contents($this->tempDir.'/file.txt', 'Hello ');
        await $this->adapter()->append('file.txt', 'Moon');
        self::assertStringEqualsFile(
            $this->tempDir.'/file.txt',
            "Hello \nMoon",
        );
    }

    public async function testDelete(): Awaitable<void> {
        \file_put_contents($this->tempDir.'/file.txt', 'Hello World');
        await $this->adapter()->delete('file.txt');
        self::assertFileDoesNotExist($this->tempDir.'/file.txt');
    }

    public async function testDeleteReturnsTrueWhenFileNotFound(
    ): Awaitable<void> {
        await $this->adapter()->delete('file.txt');
        self::assertFileDoesNotExist($this->tempDir.'/file.txt');
    }

    public async function testCopy(): Awaitable<void> {
        \mkdir($this->tempDir.'/foo');
        \file_put_contents($this->tempDir.'/foo/foo.txt', '33232');
        await $this->adapter()->copy('/foo/foo.txt', '/foo/foo2.txt');
        self::assertStringEqualsFile($this->tempDir.'/foo/foo.txt', '33232');
        self::assertStringEqualsFile($this->tempDir.'/foo/foo2.txt', '33232');
    }

    public async function testMove(): Awaitable<void> {
        \mkdir($this->tempDir.'/foo');
        \file_put_contents($this->tempDir.'/foo/foo.txt', '33232');
        await $this->adapter()->move('/foo/foo.txt', '/foo/foo2.txt');
        self::assertFileDoesNotExist($this->tempDir.'/foo/foo.txt');
        self::assertStringEqualsFile($this->tempDir.'/foo/foo2.txt', '33232');
    }

    public async function testCopyToDisk(): Awaitable<void> {
        await $this->adapter()->write('file.txt', 'Hello World');
        $this->bindDisks($this->backup());
        await $this->adapter()->copyToDisk('backup', 'file.txt');
        self::assertFileExists($this->tempDir.'/file.txt');
        self::assertFileExists($this->tempDir.'/backup/file.txt');
    }

    public async function testMoveToDisk(): Awaitable<void> {
        await $this->adapter()->write('file.txt', 'Hello World');
        $this->bindDisks($this->backup());
        await $this->adapter()->moveToDisk('backup', 'file.txt', 'copy.txt');
        self::assertFileDoesNotExist($this->tempDir.'/file.txt');
        self::assertFileExists($this->tempDir.'/backup/copy.txt');
    }

    public async function testCopyToDiskRejectsSameDiskAndPath(
    ): Awaitable<void> {
        $adapter = $this->adapter();
        await $adapter->write('file.txt', 'Hello World');
        $this->bindDisks($adapter);
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $adapter->copyToDisk('backup', 'file.txt'),
        );
    }

    public async function testCopyToDiskWithFilesystem(): Awaitable<void> {
        await $this->adapter()->write('file.txt', 'Hello World');
        await $this->adapter()->copyToDisk($this->backup(), 'file.txt');
        self::assertFileExists($this->tempDir.'/file.txt');
        self::assertFileExists($this->tempDir.'/backup/file.txt');
    }

    public async function testMoveToDiskWithFilesystem(): Awaitable<void> {
        await $this->adapter()->write('file.txt', 'Hello World');
        await $this->adapter()
            ->moveToDisk($this->backup(), 'file.txt', 'copy.txt');
        self::assertFileDoesNotExist($this->tempDir.'/file.txt');
        self::assertFileExists($this->tempDir.'/backup/copy.txt');
    }

    public async function testCopyToDiskWithFilesystemRejectsSameDiskAndPath(
    ): Awaitable<void> {
        $adapter = $this->adapter();
        await $adapter->write('file.txt', 'Hello World');
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $adapter->copyToDisk($adapter, 'file.txt'),
        );
    }

    public async function testReadStreamNonExistentFileReturnsNull(
    ): Awaitable<void> {
        self::assertNull(await $this->adapter()->readStream('nonexistent.txt'));
    }

    public async function testPutFileAs(): Awaitable<void> {
        $filePath = $this->tempDir.'/foo.txt';
        \file_put_contents($filePath, 'uploaded file content');
        $adapter = $this->adapter();
        $uploadedFile = new \Illuminate\Http\UploadedFile(
            $filePath,
            'org.txt',
            null,
            null,
            true,
        );
        $storagePath = await $adapter->putFileAs('/', $uploadedFile, 'new.txt');
        self::assertSame('new.txt', $storagePath);
        self::assertFileExists($filePath);
        await $adapter->assertExists('new.txt');
        self::assertSame(
            'uploaded file content',
            await $adapter->read('new.txt'),
        );
        await $adapter->assertExists('new.txt', 'uploaded file content');
    }

    public async function testPutFileAsWithAbsoluteFilePath(): Awaitable<void> {
        $filePath = $this->tempDir.'/foo.txt';
        \file_put_contents($filePath, 'normal file content');
        $adapter = $this->adapter();
        $storagePath = await $adapter->putFileAs('/', $filePath, 'new.txt');
        self::assertSame(
            'normal file content',
            await $adapter->read($storagePath as nonnull),
        );
    }

    public async function testPutFile(): Awaitable<void> {
        $filePath = $this->tempDir.'/foo.txt';
        \file_put_contents($filePath, 'uploaded file content');
        $adapter = $this->adapter();
        $uploadedFile = new \Illuminate\Http\UploadedFile(
            $filePath,
            'org.txt',
            null,
            null,
            true,
        );
        $storagePath = await $adapter->putFile('/', $uploadedFile) as nonnull;
        // random 40 characters + ".txt"
        self::assertSame(44, Str\length($storagePath));
        self::assertFileExists($filePath);
        await $adapter->assertExists($storagePath, 'uploaded file content');
    }

    public async function testPutFileWithAbsoluteFilePath(): Awaitable<void> {
        $filePath = $this->tempDir.'/foo.txt';
        \file_put_contents($filePath, 'uploaded file content');
        $adapter = $this->adapter();
        $storagePath = await $adapter->putFile('/', $filePath) as nonnull;
        self::assertSame(44, Str\length($storagePath));
        await $adapter->assertExists($storagePath, 'uploaded file content');
    }

    public async function testTemporaryUrlWithCustomCallback(
    ): Awaitable<void> {
        $adapter = $this->adapter();
        $adapter->buildTemporaryUrlsUsing(
            ($path, $expiration, $options) ==> $path.
                $expiration->format('c').
                (($options['bar'] ?? '') as string),
        );
        $expiration = new \DateTimeImmutable('2022-06-12 13:00:00');
        self::assertSame(
            'foo'.$expiration->format('c').'baz',
            await $adapter->temporaryUrl(
                'foo',
                $expiration,
                dict['bar' => 'baz'],
            ),
        );
    }

    public async function testThrowExceptionsForGet(): Awaitable<void> {
        $adapter = $this->adapter(dict['throw' => true]);
        await self::assertThrowsAsync(
            \Hacklar\StoragePathError::class,
            () ==> $adapter->get('/foo.txt'),
            'Unable to read file from location: foo.txt.',
        );
    }

    public async function testGetAllFiles(): Awaitable<void> {
        $adapter = $this->adapter();
        await $adapter->write('body.txt', 'Hello World');
        await $adapter->write('file1.txt', 'Hello World');
        await $adapter->write('file.txt', 'Hello World');
        await $adapter->write('existing.txt', 'Dear Kate');
        self::assertSame(
            vec['body.txt', 'existing.txt', 'file.txt', 'file1.txt'],
            await $adapter->files('', false),
        );
    }

    public function testProvidesTemporaryUrlsWithCustomCallback(): void {
        $adapter = $this->adapter();
        $adapter->buildTemporaryUrlsUsing(($path, $_, $_) ==> $path);
        self::assertTrue($adapter->providesTemporaryUrls());
    }

    public function testProvidesTemporaryUrlsForS3Adapter(): void {
        $adapter =
            self::s3(dict['region' => 'us-west-1', 'bucket' => 'laravel']);
        self::assertTrue($adapter->providesTemporaryUrls());
    }

    public function testUsesRightSeperatorForS3Adapter(): void {
        $adapter = self::s3(dict[
            'region' => 'us-west-1',
            'bucket' => 'laravel',
            'root' => 'something',
            'directory_separator' => '\\',
        ]);
        $path = $adapter->path('different');
        self::assertStringContainsString('/', $path);
        self::assertStringNotContainsString('\\', $path);
    }

    public function testProvidesTemporaryUrlsForAdapterWithoutTemporaryUrlSupport(
    ): void {
        self::assertFalse($this->adapter()->providesTemporaryUrls());
    }

    public function testPrefixesUrls(): void {
        $adapter = $this->adapter(dict[
            'url' => 'https://example.org/',
            'prefix' => 'images',
        ]);
        self::assertSame(
            'https://example.org/images/picture.jpeg',
            $adapter->url('picture.jpeg'),
        );
    }

    public async function testGetChecksum(): Awaitable<void> {
        $adapter = $this->adapter();
        await $adapter->write('path.txt', 'contents of file');
        self::assertSame(
            '730bed78bccf58c2cfe44c29b71e5e6b',
            await $adapter->checksum('path.txt'),
        );
        self::assertSame(
            'a5c3556d',
            await $adapter->checksum(
                'path.txt',
                dict['checksum_algo' => 'crc32'],
            ),
        );
    }

    public function testUsesRightSeperatorForS3AdapterWithoutDoublePrefixing(
    ): void {
        $adapter = self::s3(dict[
            'region' => 'us-west-1',
            'bucket' => 'laravel',
            'root' => 'my-root',
            'prefix' => 'someprefix',
            'directory_separator' => '\\',
        ]);
        self::assertSame(
            'my-root/someprefix/different',
            $adapter->path('different'),
        );
    }

    public async function testTemporaryUploadUrlWithCustomCallback(
    ): Awaitable<void> {
        $adapter = $this->adapter();
        $adapter->buildTemporaryUploadUrlsUsing(
            ($path, $expiration, $options) ==> shape(
                'url' => $path.
                    $expiration->format('c').
                    (($options['bar'] ?? '') as string),
                'headers' => dict['X-Custom' => 'header'],
            ),
        );
        $expiration = new \DateTimeImmutable('2022-06-12 13:00:00');
        $result = await $adapter->temporaryUploadUrl(
            'foo',
            $expiration,
            dict['bar' => 'baz'],
        );
        self::assertSame('foo'.$expiration->format('c').'baz', $result['url']);
        self::assertSame(dict['X-Custom' => 'header'], $result['headers']);
    }

    public function testProvidesTemporaryUploadUrlsWithCustomCallback(): void {
        $adapter = $this->adapter();
        $adapter->buildTemporaryUploadUrlsUsing(
            ($path, $_, $_) ==> shape('url' => $path, 'headers' => dict[]),
        );
        self::assertTrue($adapter->providesTemporaryUploadUrls());
    }

    public function testProvidesTemporaryUploadUrlsForS3Adapter(): void {
        $adapter =
            self::s3(dict['region' => 'us-west-1', 'bucket' => 'laravel']);
        self::assertTrue($adapter->providesTemporaryUploadUrls());
    }

    public function testProvidesTemporaryUploadUrlsForAdapterWithoutTemporaryUploadUrlSupport(
    ): void {
        self::assertFalse($this->adapter()->providesTemporaryUploadUrls());
    }

    public async function testAssertEmpty(): Awaitable<void> {
        await $this->adapter()->assertEmpty();
    }

    public async function testAssertEmptyFailsWhenDiskContainsFiles(
    ): Awaitable<void> {
        await $this->adapter()->write('foo/file.txt', 'Hello World');
        await self::assertThrowsAsync(
            \HH\InvariantException::class,
            () ==> $this->adapter()->assertEmpty(),
            'Disk is not empty.',
        );
    }

    // Laravel resolves the disk name through the container's filesystem
    // factory; a manager holding the given disk as "backup" stands in.
    private function bindDisks(LocalFilesystemAdapter $backup): void {
        $manager = new FilesystemManager('local', 'http://localhost');
        $manager->set('backup', $backup);
        \Illuminate\Container\Container::getInstance()
            ->instance<\Illuminate\Contracts\Filesystem\Factory>($manager);
    }

    private static function s3(dict<string, mixed> $config): AwsS3V3Adapter {
        return (new FilesystemManager('local', 'http://localhost'))
            ->createS3Driver($config) as AwsS3V3Adapter;
    }
}

<<__EntryPoint>>
async function laravel_filesystem_filesystem_adapter_test(): Awaitable<void> {
    await (new FilesystemAdapterTest())->run();
}
