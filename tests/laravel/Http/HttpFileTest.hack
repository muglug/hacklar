namespace Hacklar\Test\Laravel\Http;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{File, UploadedFile};
use namespace HH\Lib\{Regex, Str};

/**
 * Tests for Illuminate\Http\File and the FileHelpers trait. Upstream has no
 * test of its own for either (File is Symfony's File with FileHelpers), so
 * these check the helpers on both File and UploadedFile, and storing a
 * File with putFile().
 */
final class HttpFileTest extends TestCase {
    public function testConstructorChecksThePath(): void {
        self::assertThrows(
            \Illuminate\Contracts\Filesystem\FileNotFoundException::class,
            () ==> new File(__DIR__.'/Fixtures/missing.txt'),
        );
        $file = new File(__DIR__.'/Fixtures/missing.txt', false);
        self::assertSame('missing.txt', $file->getFilename());
        self::assertSame('txt', $file->getExtension());
    }

    public function testFileHelpers(): void {
        $file = new File(__DIR__.'/Fixtures/test.txt');
        self::assertSame(
            \realpath(__DIR__.'/Fixtures/test.txt'),
            $file->path(),
        );
        self::assertSame('text/plain', $file->getMimeType());
        self::assertSame('txt', $file->extension());
        self::assertNull($file->dimensions());

        $name = $file->hashName();
        self::assertTrue(
            Regex\matches($name, re'/^[A-Za-z0-9]{40}\.txt$/D'),
            $name,
        );
        self::assertSame($name, $file->hashName());
        self::assertSame('photos/'.$name, $file->hashName('photos/'));
        self::assertSame('photos/'.$name, $file->hashName('photos'));
    }

    public function testUploadedFileUsesTheHelpers(): void {
        $file = new UploadedFile(
            __DIR__.'/Fixtures/test.txt',
            'story.txt',
            null,
            null,
            true,
        );
        self::assertSame(__DIR__.'/Fixtures/test.txt', $file->path());
        self::assertSame('txt', $file->extension());
        self::assertTrue(Str\ends_with($file->hashName('docs'), '.txt'));
        self::assertTrue(Str\starts_with($file->hashName('docs'), 'docs/'));

        $image = UploadedFile::fake()->image('photo.png', 3, 2);
        self::assertSame(tuple(3, 2), $image->dimensions());
    }

    public async function testPutFileStoresAFile(): Awaitable<void> {
        $root = \sys_get_temp_dir().
            '/larahack-http-file-'.
            \bin2hex(\random_bytes(6));
        \mkdir($root);
        try {
            $disk = new \Illuminate\Filesystem\LocalFilesystemAdapter($root);
            $file = new File(__DIR__.'/Fixtures/test.txt');
            $path = await $disk->putFile('stories', $file);
            self::assertSame('stories/'.$file->hashName(), $path);
            self::assertSame(
                \file_get_contents(__DIR__.'/Fixtures/test.txt'),
                await $disk->get($path as string),
            );
            $named = await $disk->putFileAs('stories', $file, 'tale.txt');
            self::assertSame('stories/tale.txt', $named);
            // As in Laravel, put() stores a File under the path as a
            // directory, with the file's hash name.
            self::assertTrue(await $disk->put('copies', $file));
            self::assertTrue(await $disk->exists('copies/'.$file->hashName()));
        } finally {
            (new \Illuminate\Filesystem\Filesystem())->deleteDirectory($root);
        }
    }
}

<<__EntryPoint>>
async function laravel_http_file_test(): Awaitable<void> {
    await (new HttpFileTest())->run();
}
