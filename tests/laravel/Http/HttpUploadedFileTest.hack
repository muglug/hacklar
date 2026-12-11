namespace Hacklar\Test\Laravel\Http;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\UploadedFile;
use namespace HH\Lib\Str;

/**
 * Port of laravel/framework tests/Http/HttpUploadedFileTest.php.
 *
 * There is no Symfony UploadedFile, so the second test builds each base
 * file with UploadedFile's own constructor, which takes Symfony's
 * arguments, and converts it with createFromBase(), which takes an
 * UploadedFile.
 *
 * Not upstream: store(), storeAs(), storePublicly() and storePubliclyAs()
 * are checked against local disks registered on the container's
 * FilesystemManager, fake() returns the file factory, and move() (which
 * Laravel inherits from Symfony) moves a file into a new directory.
 */
final class HttpUploadedFileTest extends TestCase {
    public function testUploadedFileCanRetrieveContentsFromTextFile(): void {
        $file = new UploadedFile(
            __DIR__.'/Fixtures/test.txt',
            'test.txt',
            null,
            null,
            true,
        );

        self::assertSame(
            'This is a story about something that happened long ago when your grandfather was a child.',
            Str\trim($file->get()),
        );
    }

    public function testUploadedFileInRequestContainsOriginalPathAndName(
    ): void {
        $symfonyFile = new UploadedFile(__FILE__, '');
        self::assertSame('', $symfonyFile->getClientOriginalName());
        self::assertSame('', $symfonyFile->getClientOriginalPath());
        $file = UploadedFile::createFromBase($symfonyFile);
        self::assertSame('', $file->getClientOriginalName());
        self::assertSame('', $file->getClientOriginalPath());

        $symfonyFile = new UploadedFile(__FILE__, 'test.txt');
        self::assertSame('test.txt', $symfonyFile->getClientOriginalName());
        self::assertSame('test.txt', $symfonyFile->getClientOriginalPath());
        $file = UploadedFile::createFromBase($symfonyFile);
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('test.txt', $file->getClientOriginalPath());

        $symfonyFile = new UploadedFile(__FILE__, '/test.txt');
        self::assertSame('test.txt', $symfonyFile->getClientOriginalName());
        self::assertSame('/test.txt', $symfonyFile->getClientOriginalPath());
        $file = UploadedFile::createFromBase($symfonyFile);
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('/test.txt', $file->getClientOriginalPath());

        $symfonyFile = new UploadedFile(__FILE__, '/foo/bar/test.txt');
        self::assertSame('test.txt', $symfonyFile->getClientOriginalName());
        self::assertSame(
            '/foo/bar/test.txt',
            $symfonyFile->getClientOriginalPath(),
        );
        $file = UploadedFile::createFromBase($symfonyFile);
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('/foo/bar/test.txt', $file->getClientOriginalPath());

        $symfonyFile = new UploadedFile(__FILE__, '/foo/bar/test.txt');
        self::assertSame('test.txt', $symfonyFile->getClientOriginalName());
        self::assertSame(
            '/foo/bar/test.txt',
            $symfonyFile->getClientOriginalPath(),
        );
        $file = UploadedFile::createFromBase($symfonyFile);
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('/foo/bar/test.txt', $file->getClientOriginalPath());

        $symfonyFile = new UploadedFile(__FILE__, 'file:\\foo\\test.txt');
        self::assertSame('test.txt', $symfonyFile->getClientOriginalName());
        self::assertSame(
            'file:/foo/test.txt',
            $symfonyFile->getClientOriginalPath(),
        );
        $file = UploadedFile::createFromBase($symfonyFile);
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('file:/foo/test.txt', $file->getClientOriginalPath());
    }

    public async function testStoreMethods(): Awaitable<void> {
        $root = \sys_get_temp_dir().
            '/laravel-uploaded-file-'.
            \bin2hex(\random_bytes(6));
        \mkdir($root.'/default', 0777, true);
        \mkdir($root.'/other', 0777, true);
        $container = new \Illuminate\Container\Container();
        $manager = new \Illuminate\Filesystem\FilesystemManager(
            'local',
            'http://localhost',
        );
        $manager->set(
            'local',
            new \Illuminate\Filesystem\LocalFilesystemAdapter($root.'/default'),
        );
        $manager->set(
            'other',
            new \Illuminate\Filesystem\LocalFilesystemAdapter($root.'/other'),
        );
        $container->instance<\Illuminate\Filesystem\FilesystemManager>(
            $manager,
        );
        $previous = \Illuminate\Container\Container::getInstance();
        \Illuminate\Container\Container::setInstance($container);
        try {
            $file = new UploadedFile(
                __DIR__.'/Fixtures/test.txt',
                'test.txt',
                'text/plain',
                null,
                true,
            );

            self::assertSame(
                'docs/a.txt',
                await $file->storeAs('docs', 'a.txt'),
            );
            self::assertFileExists($root.'/default/docs/a.txt');

            self::assertSame('b.txt', await $file->storeAs('b.txt'));
            self::assertFileExists($root.'/default/b.txt');

            self::assertSame(
                'c.txt',
                await $file->storePubliclyAs('', 'c.txt', 'other'),
            );
            self::assertFileExists($root.'/other/c.txt');

            $stored = await $file->store('uploads', dict['disk' => 'other']);
            invariant($stored is nonnull, 'The disk accepts the write');
            self::assertSame($file->hashName('uploads'), $stored);
            self::assertStringEqualsFile(
                __DIR__.'/Fixtures/test.txt',
                (string)\file_get_contents($root.'/other/'.$stored),
            );

            $public = await $file->storePublicly('public');
            invariant($public is nonnull, 'The disk accepts the write');
            self::assertFileExists($root.'/default/'.$public);
        } finally {
            \Illuminate\Container\Container::setInstance($previous);
            (new \Illuminate\Filesystem\Filesystem())->deleteDirectory($root);
        }
    }

    public function testMoveCreatesTheDirectoryAndKeepsTheNameGiven(): void {
        $root = \sys_get_temp_dir().'/laravel-move-'.\bin2hex(\random_bytes(6));
        \mkdir($root);
        try {
            \file_put_contents($root.'/upload.tmp', 'photo');
            $file = new UploadedFile(
                $root.'/upload.tmp',
                'dir/photo.jpg',
                'image/jpeg',
                null,
                true,
            );
            $moved = $file->move($root.'/photos/2026', '../named.jpg');
            self::assertSame(
                $root.'/photos/2026/named.jpg',
                $moved->getPathname(),
            );
            self::assertSame(
                'photo',
                \file_get_contents($moved->getPathname()),
            );
            self::assertFalse(\is_file($root.'/upload.tmp'));
            $again = $moved->move($root.'/archive');
            self::assertSame($root.'/archive/named.jpg', $again->getPathname());

            $failed = new UploadedFile(
                $root.'/missing.tmp',
                'big.jpg',
                'image/jpeg',
                \UPLOAD_ERR_PARTIAL,
                true,
            );
            self::assertThrows(
                \HackCompat\Http\FileException::class,
                () ==> $failed->move($root.'/photos'),
                'The file "big.jpg" was only partially uploaded.',
            );
        } finally {
            (new \Illuminate\Filesystem\Filesystem())->deleteDirectory($root);
        }
    }

    public function testFakeReturnsTheFileFactory(): void {
        self::assertInstanceOf(
            \Illuminate\Http\Testing\FileFactory::class,
            UploadedFile::fake(),
        );
        $file = UploadedFile::fake()->create('report.pdf');
        self::assertSame('application/pdf', $file->getClientMimeType());
        self::assertSame(\UPLOAD_ERR_OK, $file->getError());
        self::assertSame(
            'application/pdf',
            UploadedFile::createFromBase($file)->getClientMimeType(),
        );
    }
}

<<__EntryPoint>>
async function laravel_http_uploaded_file_test(): Awaitable<void> {
    await (new HttpUploadedFileTest())->run();
}
