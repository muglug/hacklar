namespace Hacklar\Test\Laravel\Http;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\UploadedFile;
use namespace HH\Lib\Str;

/**
 * Port of laravel/framework tests/Http/HttpUploadedFileTest.php.
 *
 * There is no Symfony UploadedFile to convert with createFromBase(), so
 * the second test builds each file with UploadedFile's own constructor,
 * which takes Symfony's arguments, and checks the same names and paths.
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
        $file = new UploadedFile(__FILE__, '');
        self::assertSame('', $file->getClientOriginalName());
        self::assertSame('', $file->getClientOriginalPath());

        $file = new UploadedFile(__FILE__, 'test.txt');
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('test.txt', $file->getClientOriginalPath());

        $file = new UploadedFile(__FILE__, '/test.txt');
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('/test.txt', $file->getClientOriginalPath());

        $file = new UploadedFile(__FILE__, '/foo/bar/test.txt');
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('/foo/bar/test.txt', $file->getClientOriginalPath());

        $file = new UploadedFile(__FILE__, 'file:\\foo\\test.txt');
        self::assertSame('test.txt', $file->getClientOriginalName());
        self::assertSame('file:/foo/test.txt', $file->getClientOriginalPath());
    }
}

<<__EntryPoint>>
async function laravel_http_uploaded_file_test(): Awaitable<void> {
    await (new HttpUploadedFileTest())->run();
}
