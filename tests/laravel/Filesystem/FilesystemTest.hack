namespace Hacklar\Test\Laravel\Filesystem;

use namespace HH\Lib\{Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Filesystem\{
    FileNotFoundException,
    LockTimeoutException,
};
use type Illuminate\Filesystem\{Filesystem, LockableFile};
use type Illuminate\Support\LazyCollection;

/**
 * Port of laravel/framework tests/Filesystem/FilesystemTest.php.
 *
 * Left out:
 * - testFilesInsideTheRunningPharCanBeRead: builds and runs a phar with
 *   the PHP binary; HHVM runs no phar.
 * - testMacro: Macroable is not ported (no runtime magic).
 * - testGetRequireReturnsProperly, testGetRequireThrowsExceptionNonExistingFile,
 *   testRequireOnceRequiresFileProperly and
 *   testRequireOnceThrowsExceptionNonexisitingFile: getRequire and
 *   requireOnce are not ported (PHP require).
 * - testSharedGet: forks with pcntl and exits through Orchestra Testbench;
 *   testSharedGetReadsTheFile covers get($path, true) instead.
 *
 * Within ported tests: upstream's class-wide temp directory is a fresh
 * directory per test, made in setUp and removed in tearDown; lines()
 * rows are compared as a vec;
 * testMoveDirectoryReturnsFalseWhileOverwritingAndUnableToDeleteDestinationDirectory's
 * Double is FilesystemWithFailingDeleteDirectory; DIRECTORY_SEPARATOR is
 * '/'; Windows branches are dropped; assertIsInt is an `is int` check;
 * expectExceptionObject is assertThrows with the message.
 *
 * The tests after testDirectoryOperationsWithSubdirectories are Hack-only:
 * Finder's sorting, hidden-file, VCS and depth behaviour, relativeLink, and
 * LockableFile, which has no upstream test.
 */
final class FilesystemTest extends TestCase {
    private string $tempDir = '';

    <<__Override>>
    protected function setUp(): void {
        $this->tempDir = \sys_get_temp_dir().
            '/laravel-filesystem-test-'.
            \bin2hex(\random_bytes(8));
        \mkdir($this->tempDir);
    }

    <<__Override>>
    protected function tearDown(): void {
        $files = new Filesystem();
        $files->deleteDirectory($this->tempDir);
    }

    public function testGetRetrievesFiles(): void {
        \file_put_contents($this->tempDir.'/file.txt', 'Hello World');
        $files = new Filesystem();
        self::assertSame(
            'Hello World',
            $files->get($this->tempDir.'/file.txt'),
        );
    }

    public function testPutStoresFiles(): void {
        $files = new Filesystem();
        $files->put($this->tempDir.'/file.txt', 'Hello World');
        self::assertStringEqualsFile($this->tempDir.'/file.txt', 'Hello World');
    }

    public function testLines(): void {
        $path = $this->tempDir.'/file.txt';

        $contents =
            " \n spaces around \n\nLine 2\n1 trailing empty line ->\n\n";
        \file_put_contents($path, $contents);

        $files = new Filesystem();
        self::assertInstanceOf(LazyCollection::class, $files->lines($path));

        self::assertSame(
            vec[
                ' ',
                ' spaces around ',
                '',
                'Line 2',
                '1 trailing empty line ->',
                '',
                '',
            ],
            vec($files->lines($path)->all()),
        );

        // an empty file:
        \file_put_contents($path, '');
        self::assertSame(vec[''], vec($files->lines($path)->all()));
    }

    public function testLinesThrowsExceptionNonexisitingFile(): void {
        self::assertThrows(
            FileNotFoundException::class,
            () ==> (new Filesystem())->lines(__DIR__.'/unknown-file.txt'),
            'File does not exist at path '.__DIR__.'/unknown-file.txt.',
        );
    }

    public function testReplaceCreatesFile(): void {
        $tempFile = $this->tempDir.'/file.txt';

        $filesystem = new Filesystem();

        $filesystem->replace($tempFile, 'Hello World');
        self::assertStringEqualsFile($tempFile, 'Hello World');
    }

    public function testReplaceInFileCorrectlyReplaces(): void {
        $tempFile = $this->tempDir.'/file.txt';

        $filesystem = new Filesystem();

        $filesystem->put($tempFile, 'Hello World');
        $filesystem->replaceInFile('Hello World', 'Hello Taylor', $tempFile);
        self::assertStringEqualsFile($tempFile, 'Hello Taylor');
    }

    public function testReplaceWhenUnixSymlinkExists(): void {
        $tempFile = $this->tempDir.'/file.txt';
        $symlinkDir = $this->tempDir.'/symlink_dir';
        $symlink = $symlinkDir.'/symlink.txt';

        \mkdir($symlinkDir);
        \symlink($tempFile, $symlink);

        // Prevent changes to symlink_dir
        \chmod($symlinkDir, 0555);

        // Test with a weird non-standard umask.
        $umask = 0131;
        $originalUmask = \umask($umask);

        try {
            $filesystem = new Filesystem();

            // Test replacing non-existent file.
            $filesystem->replace($tempFile, 'Hello World');
            self::assertStringEqualsFile($tempFile, 'Hello World');
            self::assertEquals(
                $umask,
                0777 - self::getFilePermissions($tempFile),
            );

            // Test replacing existing file.
            $filesystem->replace($tempFile, 'Something Else');
            self::assertStringEqualsFile($tempFile, 'Something Else');
            self::assertEquals(
                $umask,
                0777 - self::getFilePermissions($tempFile),
            );

            // Test replacing symlinked file.
            $filesystem->replace($symlink, 'Yet Something Else Again');
            self::assertStringEqualsFile($tempFile, 'Yet Something Else Again');
            self::assertEquals(
                $umask,
                0777 - self::getFilePermissions($tempFile),
            );
        } finally {
            \umask($originalUmask);

            // Reset changes to symlink_dir
            \chmod($symlinkDir, 0777 - $originalUmask);
        }
    }

    public function testSetChmod(): void {
        \file_put_contents($this->tempDir.'/file.txt', 'Hello World');
        $files = new Filesystem();
        $files->chmod($this->tempDir.'/file.txt', 0755);
        $filePermission = Str\slice(
            Str\format('%o', \fileperms($this->tempDir.'/file.txt') as int),
            -4,
        );
        self::assertEquals('0755', $filePermission);
    }

    public function testGetChmod(): void {
        \file_put_contents($this->tempDir.'/file.txt', 'Hello World');
        \chmod($this->tempDir.'/file.txt', 0755);

        $files = new Filesystem();
        $filePermission = $files->chmod($this->tempDir.'/file.txt');
        self::assertEquals('0755', $filePermission);
    }

    public function testDeleteRemovesFiles(): void {
        \file_put_contents($this->tempDir.'/file1.txt', 'Hello World');
        \file_put_contents($this->tempDir.'/file2.txt', 'Hello World');
        \file_put_contents($this->tempDir.'/file3.txt', 'Hello World');

        $files = new Filesystem();
        $files->delete($this->tempDir.'/file1.txt');
        self::assertFileDoesNotExist($this->tempDir.'/file1.txt');

        $files->delete(
            vec[$this->tempDir.'/file2.txt', $this->tempDir.'/file3.txt'],
        );
        self::assertFileDoesNotExist($this->tempDir.'/file2.txt');
        self::assertFileDoesNotExist($this->tempDir.'/file3.txt');
    }

    public function testPrependExistingFiles(): void {
        $files = new Filesystem();
        $files->put($this->tempDir.'/file.txt', 'World');
        $files->prepend($this->tempDir.'/file.txt', 'Hello ');
        self::assertStringEqualsFile($this->tempDir.'/file.txt', 'Hello World');
    }

    public function testPrependNewFiles(): void {
        $files = new Filesystem();
        $files->prepend($this->tempDir.'/file.txt', 'Hello World');
        self::assertStringEqualsFile($this->tempDir.'/file.txt', 'Hello World');
    }

    public function testMissingFile(): void {
        $files = new Filesystem();
        self::assertTrue($files->missing($this->tempDir.'/file.txt'));
    }

    public function testExistsReturnsFalseForPharUri(): void {
        $files = new Filesystem();
        self::assertFalse($files->exists('phar:///some/archive.phar/entry'));
        self::assertFalse($files->exists('PHAR:///some/archive.phar/entry'));
    }

    public function testIsFileReturnsFalseForPharUri(): void {
        $files = new Filesystem();
        self::assertFalse($files->isFile('phar:///some/archive.phar/entry'));
        self::assertFalse($files->isFile('PHAR:///some/archive.phar/entry'));
    }

    public function testGetThrowsExceptionForPharUri(): void {
        $files = new Filesystem();
        self::assertThrows(
            FileNotFoundException::class,
            () ==> $files->get('phar:///some/archive.phar/entry'),
        );
    }

    public function testDeleteDirectory(): void {
        \mkdir($this->tempDir.'/foo');
        \file_put_contents($this->tempDir.'/foo/file.txt', 'Hello World');
        $files = new Filesystem();
        $files->deleteDirectory($this->tempDir.'/foo');
        self::assertDirectoryDoesNotExist($this->tempDir.'/foo');
        self::assertFileDoesNotExist($this->tempDir.'/foo/file.txt');
    }

    public function testDeleteDirectoryReturnFalseWhenNotADirectory(): void {
        \mkdir($this->tempDir.'/bar');
        \file_put_contents($this->tempDir.'/bar/file.txt', 'Hello World');
        $files = new Filesystem();
        self::assertFalse(
            $files->deleteDirectory($this->tempDir.'/bar/file.txt'),
        );
    }

    public function testCleanDirectory(): void {
        \mkdir($this->tempDir.'/baz');
        \file_put_contents($this->tempDir.'/baz/file.txt', 'Hello World');
        $files = new Filesystem();
        $files->cleanDirectory($this->tempDir.'/baz');
        self::assertDirectoryExists($this->tempDir.'/baz');
        self::assertFileDoesNotExist($this->tempDir.'/baz/file.txt');
    }

    public function testFilesMethod(): void {
        \mkdir($this->tempDir.'/views');
        \file_put_contents($this->tempDir.'/views/1.txt', '1');
        \file_put_contents($this->tempDir.'/views/2.txt', '2');
        \mkdir($this->tempDir.'/views/_layouts');
        $files = new Filesystem();
        $results = $files->files($this->tempDir.'/views');
        self::assertInstanceOf(\SplFileInfo::class, $results[0]);
        self::assertInstanceOf(\SplFileInfo::class, $results[1]);
    }

    public function testCopyDirectoryReturnsFalseIfSourceIsntDirectory(): void {
        $files = new Filesystem();
        self::assertFalse(
            $files->copyDirectory(
                $this->tempDir.'/breeze/boom/foo/bar/baz',
                $this->tempDir,
            ),
        );
    }

    public function testCopyDirectoryMovesEntireDirectory(): void {
        \mkdir($this->tempDir.'/tmp', 0777, true);
        \file_put_contents($this->tempDir.'/tmp/foo.txt', '');
        \file_put_contents($this->tempDir.'/tmp/bar.txt', '');
        \mkdir($this->tempDir.'/tmp/nested', 0777, true);
        \file_put_contents($this->tempDir.'/tmp/nested/baz.txt', '');

        $files = new Filesystem();
        $files->copyDirectory($this->tempDir.'/tmp', $this->tempDir.'/tmp2');
        self::assertDirectoryExists($this->tempDir.'/tmp2');
        self::assertFileExists($this->tempDir.'/tmp2/foo.txt');
        self::assertFileExists($this->tempDir.'/tmp2/bar.txt');
        self::assertDirectoryExists($this->tempDir.'/tmp2/nested');
        self::assertFileExists($this->tempDir.'/tmp2/nested/baz.txt');
    }

    public function testMoveDirectoryMovesEntireDirectory(): void {
        \mkdir($this->tempDir.'/tmp2', 0777, true);
        \file_put_contents($this->tempDir.'/tmp2/foo.txt', '');
        \file_put_contents($this->tempDir.'/tmp2/bar.txt', '');
        \mkdir($this->tempDir.'/tmp2/nested', 0777, true);
        \file_put_contents($this->tempDir.'/tmp2/nested/baz.txt', '');

        $files = new Filesystem();
        $files->moveDirectory($this->tempDir.'/tmp2', $this->tempDir.'/tmp3');
        self::assertDirectoryExists($this->tempDir.'/tmp3');
        self::assertFileExists($this->tempDir.'/tmp3/foo.txt');
        self::assertFileExists($this->tempDir.'/tmp3/bar.txt');
        self::assertDirectoryExists($this->tempDir.'/tmp3/nested');
        self::assertFileExists($this->tempDir.'/tmp3/nested/baz.txt');
        self::assertDirectoryDoesNotExist($this->tempDir.'/tmp2');
    }

    public function testMoveDirectoryMovesEntireDirectoryAndOverwrites(): void {
        \mkdir($this->tempDir.'/tmp4', 0777, true);
        \file_put_contents($this->tempDir.'/tmp4/foo.txt', '');
        \file_put_contents($this->tempDir.'/tmp4/bar.txt', '');
        \mkdir($this->tempDir.'/tmp4/nested', 0777, true);
        \file_put_contents($this->tempDir.'/tmp4/nested/baz.txt', '');
        \mkdir($this->tempDir.'/tmp5', 0777, true);
        \file_put_contents($this->tempDir.'/tmp5/foo2.txt', '');
        \file_put_contents($this->tempDir.'/tmp5/bar2.txt', '');

        $files = new Filesystem();
        $files->moveDirectory(
            $this->tempDir.'/tmp4',
            $this->tempDir.'/tmp5',
            true,
        );
        self::assertDirectoryExists($this->tempDir.'/tmp5');
        self::assertFileExists($this->tempDir.'/tmp5/foo.txt');
        self::assertFileExists($this->tempDir.'/tmp5/bar.txt');
        self::assertDirectoryExists($this->tempDir.'/tmp5/nested');
        self::assertFileExists($this->tempDir.'/tmp5/nested/baz.txt');
        self::assertFileDoesNotExist($this->tempDir.'/tmp5/foo2.txt');
        self::assertFileDoesNotExist($this->tempDir.'/tmp5/bar2.txt');
        self::assertDirectoryDoesNotExist($this->tempDir.'/tmp4');
    }

    public function testMoveDirectoryReturnsFalseWhileOverwritingAndUnableToDeleteDestinationDirectory(
    ): void {
        \mkdir($this->tempDir.'/tmp6', 0777, true);
        \file_put_contents($this->tempDir.'/tmp6/foo.txt', '');
        \mkdir($this->tempDir.'/tmp7', 0777, true);

        $files = new FilesystemWithFailingDeleteDirectory();
        self::assertFalse(
            $files->moveDirectory(
                $this->tempDir.'/tmp6',
                $this->tempDir.'/tmp7',
                true,
            ),
        );
        self::assertSame(1, $files->deleteDirectoryCalls);
    }

    public function testGetThrowsExceptionNonexisitingFile(): void {
        self::assertThrows(
            FileNotFoundException::class,
            () ==> (new Filesystem())->get($this->tempDir.'/unknown-file.txt'),
            'File does not exist at path '.$this->tempDir.'/unknown-file.txt.',
        );
    }

    public function testJsonReturnsDecodedJsonData(): void {
        \file_put_contents($this->tempDir.'/file.json', '{"foo": "bar"}');
        $files = new Filesystem();
        self::assertSame(
            dict['foo' => 'bar'],
            $files->json($this->tempDir.'/file.json'),
        );
    }

    public function testJsonReturnsNullIfJsonDataIsInvalid(): void {
        \file_put_contents($this->tempDir.'/file.json', '{"foo":');
        $files = new Filesystem();
        self::assertNull($files->json($this->tempDir.'/file.json'));
    }

    public function testAppendAddsDataToFile(): void {
        \file_put_contents($this->tempDir.'/file.txt', 'foo');
        $files = new Filesystem();
        $bytesWritten = $files->append($this->tempDir.'/file.txt', 'bar');
        self::assertEquals(Str\length('bar'), $bytesWritten);
        self::assertFileExists($this->tempDir.'/file.txt');
        self::assertStringEqualsFile($this->tempDir.'/file.txt', 'foobar');
    }

    public function testMoveMovesFiles(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        $files->move($this->tempDir.'/foo.txt', $this->tempDir.'/bar.txt');
        self::assertFileExists($this->tempDir.'/bar.txt');
        self::assertFileDoesNotExist($this->tempDir.'/foo.txt');
    }

    public function testNameReturnsName(): void {
        \file_put_contents($this->tempDir.'/foobar.txt', 'foo');
        $filesystem = new Filesystem();
        self::assertSame(
            'foobar',
            $filesystem->name($this->tempDir.'/foobar.txt'),
        );
    }

    public function testExtensionReturnsExtension(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        self::assertSame('txt', $files->extension($this->tempDir.'/foo.txt'));
    }

    public function testBasenameReturnsBasename(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        self::assertSame(
            'foo.txt',
            $files->basename($this->tempDir.'/foo.txt'),
        );
    }

    public function testDirnameReturnsDirectory(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        self::assertEquals(
            $this->tempDir,
            $files->dirname($this->tempDir.'/foo.txt'),
        );
    }

    public function testTypeIdentifiesFile(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        self::assertSame('file', $files->type($this->tempDir.'/foo.txt'));
    }

    public function testTypeIdentifiesDirectory(): void {
        \mkdir($this->tempDir.'/foo-dir');
        $files = new Filesystem();
        self::assertSame('dir', $files->type($this->tempDir.'/foo-dir'));
    }

    public function testSizeOutputsSize(): void {
        $size = \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        self::assertEquals($size, $files->size($this->tempDir.'/foo.txt'));
    }

    public function testMimeTypeOutputsMimeType(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        self::assertSame(
            'text/plain',
            $files->mimeType($this->tempDir.'/foo.txt'),
        );
    }

    // Hack addition: guessExtension() reads the type's first extension.
    public function testGuessExtensionFromMimeType(): void {
        \file_put_contents($this->tempDir.'/foo', 'foo');
        $files = new Filesystem();
        self::assertSame('txt', $files->guessExtension($this->tempDir.'/foo'));
    }

    public function testIsWritable(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        \chmod($this->tempDir.'/foo.txt', 0444);
        self::assertFalse($files->isWritable($this->tempDir.'/foo.txt'));
        \chmod($this->tempDir.'/foo.txt', 0777);
        self::assertTrue($files->isWritable($this->tempDir.'/foo.txt'));
    }

    public function testIsReadable(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $files = new Filesystem();
        \chmod($this->tempDir.'/foo.txt', 0000);
        self::assertFalse($files->isReadable($this->tempDir.'/foo.txt'));
        \chmod($this->tempDir.'/foo.txt', 0777);
        self::assertTrue($files->isReadable($this->tempDir.'/foo.txt'));
        self::assertFalse(
            $files->isReadable($this->tempDir.'/doesnotexist.txt'),
        );
    }

    public function testIsDirEmpty(): void {
        \mkdir($this->tempDir.'/foo-dir');
        \file_put_contents($this->tempDir.'/foo-dir/.hidden', 'foo');
        \mkdir($this->tempDir.'/bar-dir');
        \file_put_contents($this->tempDir.'/bar-dir/foo.txt', 'foo');
        \mkdir($this->tempDir.'/baz-dir');
        \mkdir($this->tempDir.'/baz-dir/.hidden');
        \mkdir($this->tempDir.'/quz-dir');
        \mkdir($this->tempDir.'/quz-dir/not-hidden');

        $files = new Filesystem();

        self::assertTrue(
            $files->isEmptyDirectory($this->tempDir.'/foo-dir', true),
        );
        self::assertFalse($files->isEmptyDirectory($this->tempDir.'/foo-dir'));
        self::assertFalse(
            $files->isEmptyDirectory($this->tempDir.'/bar-dir', true),
        );
        self::assertFalse($files->isEmptyDirectory($this->tempDir.'/bar-dir'));
        self::assertTrue(
            $files->isEmptyDirectory($this->tempDir.'/baz-dir', true),
        );
        self::assertFalse($files->isEmptyDirectory($this->tempDir.'/baz-dir'));
        self::assertFalse(
            $files->isEmptyDirectory($this->tempDir.'/quz-dir', true),
        );
        self::assertFalse($files->isEmptyDirectory($this->tempDir.'/quz-dir'));
    }

    public function testGlobFindsFiles(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        \file_put_contents($this->tempDir.'/bar.txt', 'bar');
        $files = new Filesystem();
        $glob = $files->glob($this->tempDir.'/*.txt');
        self::assertContains($this->tempDir.'/foo.txt', $glob);
        self::assertContains($this->tempDir.'/bar.txt', $glob);
    }

    public function testAllFilesFindsFiles(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        \file_put_contents($this->tempDir.'/bar.txt', 'bar');
        $files = new Filesystem();
        $allFiles = vec[];
        foreach ($files->allFiles($this->tempDir) as $file) {
            $allFiles[] = $file->getFilename();
        }
        self::assertContains('foo.txt', $allFiles);
        self::assertContains('bar.txt', $allFiles);
    }

    public function testDirectoriesFindsDirectories(): void {
        \mkdir($this->tempDir.'/film');
        \mkdir($this->tempDir.'/music');
        $files = new Filesystem();
        $directories = $files->directories($this->tempDir);
        self::assertContains($this->tempDir.'/film', $directories);
        self::assertContains($this->tempDir.'/music', $directories);
    }

    public function testAllDirectoriesFindsDirectories(): void {
        \mkdir($this->tempDir.'/film');
        \mkdir($this->tempDir.'/music');
        \mkdir($this->tempDir.'/music/rock');
        \mkdir($this->tempDir.'/music/blues');

        $directories = (new Filesystem())->allDirectories($this->tempDir);

        self::assertContains($this->tempDir.'/film', $directories);
        self::assertContains($this->tempDir.'/music', $directories);
        self::assertContains($this->tempDir.'/music/rock', $directories);
        self::assertContains($this->tempDir.'/music/blues', $directories);
    }

    public function testMakeDirectory(): void {
        $files = new Filesystem();
        self::assertTrue($files->makeDirectory($this->tempDir.'/created'));
        self::assertFileExists($this->tempDir.'/created');
    }

    public function testCopyCopiesFileProperly(): void {
        $filesystem = new Filesystem();
        $data = 'contents';
        \mkdir($this->tempDir.'/text');
        \file_put_contents($this->tempDir.'/text/foo.txt', $data);
        $filesystem->copy(
            $this->tempDir.'/text/foo.txt',
            $this->tempDir.'/text/foo2.txt',
        );
        self::assertFileExists($this->tempDir.'/text/foo2.txt');
        self::assertEquals(
            $data,
            \file_get_contents($this->tempDir.'/text/foo2.txt'),
        );
    }

    public function testHasSameHashChecksFileHashes(): void {
        $filesystem = new Filesystem();

        \mkdir($this->tempDir.'/text');
        \file_put_contents($this->tempDir.'/text/foo.txt', 'contents');
        \file_put_contents($this->tempDir.'/text/foo2.txt', 'contents');
        \file_put_contents($this->tempDir.'/text/foo3.txt', 'invalid');

        self::assertTrue(
            $filesystem->hasSameHash(
                $this->tempDir.'/text/foo.txt',
                $this->tempDir.'/text/foo2.txt',
            ),
        );
        self::assertFalse(
            $filesystem->hasSameHash(
                $this->tempDir.'/text/foo.txt',
                $this->tempDir.'/text/foo3.txt',
            ),
        );
        self::assertFalse(
            $filesystem->hasSameHash(
                $this->tempDir.'/text/foo4.txt',
                $this->tempDir.'/text/foo.txt',
            ),
        );
        self::assertFalse(
            $filesystem->hasSameHash(
                $this->tempDir.'/text/foo.txt',
                $this->tempDir.'/text/foo4.txt',
            ),
        );
    }

    public function testIsFileChecksFilesProperly(): void {
        $filesystem = new Filesystem();
        \mkdir($this->tempDir.'/help');
        \file_put_contents($this->tempDir.'/help/foo.txt', 'contents');
        self::assertTrue($filesystem->isFile($this->tempDir.'/help/foo.txt'));
        self::assertFalse($filesystem->isFile($this->tempDir.'./help'));
    }

    public function testFilesMethodReturnsFileInfoObjects(): void {
        \mkdir($this->tempDir.'/objects');
        \file_put_contents($this->tempDir.'/objects/1.txt', '1');
        \file_put_contents($this->tempDir.'/objects/2.txt', '2');
        \mkdir($this->tempDir.'/objects/bar');
        $files = new Filesystem();
        self::assertContainsOnlyInstancesOf(
            \SplFileInfo::class,
            $files->files($this->tempDir.'/objects'),
        );
    }

    public function testAllFilesReturnsFileInfoObjects(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        \file_put_contents($this->tempDir.'/bar.txt', 'bar');
        $files = new Filesystem();
        self::assertContainsOnlyInstancesOf(
            \SplFileInfo::class,
            $files->allFiles($this->tempDir),
        );
    }

    public function testHashWithDefaultValue(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $filesystem = new Filesystem();
        self::assertSame(
            'acbd18db4cc2f85cedef654fccc4a4d8',
            $filesystem->hash($this->tempDir.'/foo.txt'),
        );
    }

    public function testHash(): void {
        \file_put_contents($this->tempDir.'/foo.txt', 'foo');
        $filesystem = new Filesystem();
        self::assertSame(
            '0beec7b5ea3f0fdbc95d0dd47f3c5bc275da8a33',
            $filesystem->hash($this->tempDir.'/foo.txt', 'sha1'),
        );
        self::assertSame(
            '76d3bc41c9f588f7fcd0d5bf4718f8f84b1c41b20882703100b9eb9413807c01',
            $filesystem->hash($this->tempDir.'/foo.txt', 'sha3-256'),
        );
    }

    public function testLastModifiedReturnsTimestamp(): void {
        $path = $this->tempDir.'/timestamp.txt';
        \file_put_contents($path, 'test content');

        $filesystem = new Filesystem();
        $timestamp = $filesystem->lastModified($path);

        self::assertGreaterThan(0, $timestamp);
        self::assertEquals(\filemtime($path), $timestamp);
    }

    private static function getFilePermissions(string $file): int {
        $filePerms = Str\slice(Str\format('%o', \fileperms($file) as int), -3);

        return \intval($filePerms, 8);
    }

    public function testFileCreationAndContentVerification(): void {
        $files = new Filesystem();

        $testContent = 'This is a test file content';
        $filePath = $this->tempDir.'/test.txt';

        $files->put($filePath, $testContent);

        self::assertTrue($files->exists($filePath));
        self::assertSame($testContent, $files->get($filePath));
        self::assertEquals(Str\length($testContent), $files->size($filePath));
    }

    public function testDirectoryOperationsWithSubdirectories(): void {
        $files = new Filesystem();

        $dirPath = $this->tempDir.'/test_dir';
        $subDirPath = $dirPath.'/sub_dir';

        self::assertTrue($files->makeDirectory($dirPath));
        self::assertTrue($files->isDirectory($dirPath));

        self::assertTrue($files->makeDirectory($subDirPath));
        self::assertTrue($files->isDirectory($subDirPath));

        $filePath = $subDirPath.'/test.txt';
        $files->put($filePath, 'test content');

        self::assertTrue($files->exists($filePath));

        $allFiles = $files->allFiles($dirPath);

        self::assertCount(1, $allFiles);
        self::assertSame('test.txt', $allFiles[0]->getFilename());
    }

    // Hack-only: get($path, true) reads through sharedGet.
    public function testSharedGetReadsTheFile(): void {
        $files = new Filesystem();
        $files->put($this->tempDir.'/file.txt', 'Hello World', true);
        self::assertSame(
            'Hello World',
            $files->get($this->tempDir.'/file.txt', true),
        );
    }

    // Hack-only: Finder's sorted results, hidden files and depth.
    public function testFilesAreSortedAndSkipHiddenFilesUnlessAsked(): void {
        \mkdir($this->tempDir.'/a');
        \file_put_contents($this->tempDir.'/b.txt', '');
        \file_put_contents($this->tempDir.'/a.txt', '');
        \file_put_contents($this->tempDir.'/.hidden', '');
        \file_put_contents($this->tempDir.'/a/c.txt', '');
        \mkdir($this->tempDir.'/.dot');
        \file_put_contents($this->tempDir.'/.dot/d.txt', '');
        $files = new Filesystem();
        $names = (vec<\SplFileInfo> $found) ==>
            Vec\map($found, $file ==> $file->getPathname());

        self::assertSame(
            vec[$this->tempDir.'/a.txt', $this->tempDir.'/b.txt'],
            $names($files->files($this->tempDir)),
        );
        self::assertSame(
            vec[
                $this->tempDir.'/.hidden',
                $this->tempDir.'/a.txt',
                $this->tempDir.'/b.txt',
            ],
            $names($files->files($this->tempDir, true)),
        );
        self::assertSame(
            vec[
                $this->tempDir.'/a.txt',
                $this->tempDir.'/a/c.txt',
                $this->tempDir.'/b.txt',
            ],
            $names($files->allFiles($this->tempDir)),
        );
        self::assertSame(
            vec[
                $this->tempDir.'/.dot/d.txt',
                $this->tempDir.'/.hidden',
                $this->tempDir.'/a.txt',
                $this->tempDir.'/a/c.txt',
                $this->tempDir.'/b.txt',
            ],
            $names($files->allFiles($this->tempDir, true)),
        );
        self::assertSame(
            vec[$this->tempDir.'/a/c.txt'],
            $names($files->files($this->tempDir, false, '> 0')),
        );
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $files->files($this->tempDir.'/missing'),
            'The "'.$this->tempDir.'/missing" directory does not exist.',
        );
    }

    // Hack-only: Finder skips VCS directories and hidden directories.
    public function testDirectoriesSkipVcsAndHiddenDirectories(): void {
        \mkdir($this->tempDir.'/.git');
        \mkdir($this->tempDir.'/.cache');
        \mkdir($this->tempDir.'/src');
        \mkdir($this->tempDir.'/src/nested');
        \mkdir($this->tempDir.'/vendor');
        $files = new Filesystem();

        self::assertSame(
            vec[$this->tempDir.'/src', $this->tempDir.'/vendor'],
            $files->directories($this->tempDir),
        );
        self::assertSame(
            vec[
                $this->tempDir.'/src',
                $this->tempDir.'/src/nested',
                $this->tempDir.'/vendor',
            ],
            $files->allDirectories($this->tempDir),
        );
        self::assertTrue($files->deleteDirectories($this->tempDir));
        self::assertDirectoryExists($this->tempDir.'/.git');
        self::assertDirectoryDoesNotExist($this->tempDir.'/src');

        \rmdir($this->tempDir.'/.cache');
        self::assertTrue($files->isEmptyDirectory($this->tempDir));
    }

    // Hack-only: relativeLink links through a relative target.
    public function testRelativeLink(): void {
        \mkdir($this->tempDir.'/target');
        \file_put_contents($this->tempDir.'/target/file.txt', 'linked');
        \mkdir($this->tempDir.'/links');
        $files = new Filesystem();

        $files->relativeLink(
            $this->tempDir.'/target/file.txt',
            $this->tempDir.'/links/file.txt',
        );
        $files->relativeLink(
            $this->tempDir.'/target',
            $this->tempDir.'/links/dir',
        );

        self::assertSame(
            '../target/file.txt',
            \readlink($this->tempDir.'/links/file.txt'),
        );
        self::assertSame('../target/', \readlink($this->tempDir.'/links/dir'));
        self::assertSame(
            'linked',
            $files->get($this->tempDir.'/links/dir/file.txt'),
        );
    }

    // Hack-only: LockableFile reads, writes, truncates and locks.
    public function testLockableFile(): void {
        $path = $this->tempDir.'/locks/file.txt';
        $file = new LockableFile($path, 'c+');
        self::assertDirectoryExists($this->tempDir.'/locks');

        $file->getExclusiveLock()->write('Hello World');
        self::assertSame(11, $file->size());

        $other = new LockableFile($path, 'r');
        self::assertThrows(
            LockTimeoutException::class,
            () ==> $other->getSharedLock(),
            'Unable to acquire file lock at path ['.$path.'].',
        );

        $file->truncate()->write('Hi');
        self::assertTrue($file->close());

        self::assertSame('Hi', $other->getSharedLock()->read());
        self::assertSame('', $other->releaseLock()->read());
        self::assertTrue($other->close());
    }
}

// The upstream Double: a Filesystem whose deleteDirectory fails.
final class FilesystemWithFailingDeleteDirectory extends Filesystem {
    public int $deleteDirectoryCalls = 0;

    <<__Override>>
    public function deleteDirectory(
        string $directory,
        bool $preserve = false,
    ): bool {
        $this->deleteDirectoryCalls++;
        return false;
    }
}

<<__EntryPoint>>
async function laravel_filesystem_filesystem_test(): Awaitable<void> {
    await (new FilesystemTest())->run();
}
