namespace Hacklar\Test\Laravel\Http;

use type HackCompat\Mime\MimeTypes;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Testing\MimeType;

/**
 * Port of laravel/framework tests/Http/HttpMimeTypeTest.php.
 *
 * getMimeTypes() returns HackCompat\Mime\MimeTypes, the port of Symfony's
 * MIME table, in place of a Symfony MimeTypesInterface.
 */
final class HttpMimeTypeTest extends TestCase {
    public function testMimeTypeFromFileNameExistsTrue(): void {
        self::assertSame('image/jpeg', MimeType::from('foo.jpg'));
    }

    public function testMimeTypeFromFileNameExistsFalse(): void {
        self::assertSame('application/octet-stream', MimeType::from('foo.bar'));
    }

    public function testMimeTypeFromExtensionExistsTrue(): void {
        self::assertSame('image/jpeg', MimeType::get('jpg'));
    }

    public function testMimeTypeFromExtensionExistsFalse(): void {
        self::assertSame('application/octet-stream', MimeType::get('bar'));
    }

    public function testMimeTypeSymfonyInstance(): void {
        self::assertInstanceOf(MimeTypes::class, MimeType::getMimeTypes());
    }

    public function testSearchExtensionFromMimeType(): void {
        self::assertContains(
            MimeType::search('video/quicktime'),
            vec['qt', 'mov'],
        );
        self::assertNull(MimeType::search('foo/bar'));
    }
}

<<__EntryPoint>>
async function laravel_http_http_mime_type_test(): Awaitable<void> {
    await (new HttpMimeTypeTest())->run();
}
