namespace Hacklar\Test\Laravel\Integration\Filesystem;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Filesystem\{
    FilesystemServiceProvider,
    ReceiveFile,
    ServeFile,
};
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\Facades\Storage;

/**
 * Port of laravel/framework tests/Integration/Filesystem/ServeFileTest.php
 * and ReceiveFileTest.php.
 *
 * Hack-forced differences:
 * - FilesystemServiceProvider registers no storage routes and local disks
 *   have no temporaryUrl() or temporaryUploadUrl(), so the test names two
 *   routes, signs their URLs with temporarySignedRoute(), and calls the
 *   controllers with requests made from those URLs.
 * - Hack cannot call an object, so each controller's __invoke() is
 *   invoke(), which returns an Awaitable (the disk is async), and a
 *   rejected request is a Hacklar\HttpError with the status.
 *
 * Left out: the URI-delimiter path cases (a "?" in a stored file name),
 * since a route parameter here is one path segment.
 */
final class ServeFileTest extends ApplicationTestCase {
    const dict<string, mixed> DISK = dict['driver' => 'local', 'serve' => true];

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $root = $app->storagePath().'/serve-file-test';
        (new \Illuminate\Filesystem\Filesystem())->deleteDirectory($root);
        $app->instance<Repository>(new Repository(dict[
            'filesystems' => dict[
                'default' => 'local',
                'disks' => dict[
                    'local' => dict[
                        'driver' => 'local',
                        'root' => $root,
                        'serve' => true,
                    ],
                ],
            ],
        ]));
        $app->register(FilesystemServiceProvider::class);
        $app->router()
            ->get('/storage/{path}', async $_ ==> new Response(''))
            ->name('storage.local');
        $app->router()
            ->put('/storage/{path}', async $_ ==> new Response(''))
            ->name('storage.local.upload');
        return $app;
    }

    private async function seedFile(): Awaitable<void> {
        await Storage::put('serve-file-test.txt', 'Hello World');
    }

    private function url(
        string $path,
        string $expiration,
        bool $upload = false,
    ): string {
        return $this->app()
            ->make<\Illuminate\Routing\UrlGenerator>()
            ->temporarySignedRoute(
                $this->app()->router(),
                $upload ? 'storage.local.upload' : 'storage.local',
                new \DateTimeImmutable($expiration),
                $upload
                    ? dict['path' => $path, 'upload' => '1']
                    : dict['path' => $path],
                false,
            );
    }

    private function serve(string $url, string $path): Awaitable<Response> {
        return (new ServeFile('local', self::DISK, false))
            ->invoke(Request::create($url), $path);
    }

    private function receive(
        string $url,
        string $path,
        string $body,
    ): Awaitable<Response> {
        $request = Request::create($url, 'PUT');
        $request->body = $body;
        return (new ReceiveFile('local', self::DISK, false))->invoke(
            $request,
            $path,
        );
    }

    private static async function status(
        Awaitable<Response> $response,
    ): Awaitable<int> {
        try {
            return (await $response)->status;
        } catch (\Hacklar\HttpError $e) {
            return $e->status;
        }
    }

    public async function testItCanServeAnExistingFile(): Awaitable<void> {
        await $this->seedFile();
        $response = await $this->serve(
            $this->url('serve-file-test.txt', '+1 minute'),
            'serve-file-test.txt',
        );
        self::assertSame('Hello World', $response->getContent());
        self::assertSame(
            "default-src 'none'; style-src 'unsafe-inline'; sandbox",
            $response->headers['Content-Security-Policy'] ?? null,
        );
    }

    public async function testItWill404OnMissingFile(): Awaitable<void> {
        self::assertSame(
            404,
            await self::status(
                $this->serve(
                    $this->url('serve-missing-test.txt', '+1 minute'),
                    'serve-missing-test.txt',
                ),
            ),
        );
    }

    public async function testItWill403OnWrongSignature(): Awaitable<void> {
        await $this->seedFile();
        self::assertSame(
            403,
            await self::status(
                $this->serve(
                    $this->url('serve-file-test.txt', '+1 minute').'c',
                    'serve-file-test.txt',
                ),
            ),
        );
    }

    public async function testItWill403OnExpiredUrl(): Awaitable<void> {
        await $this->seedFile();
        self::assertSame(
            403,
            await self::status(
                $this->serve(
                    $this->url('serve-file-test.txt', '-1 minute'),
                    'serve-file-test.txt',
                ),
            ),
        );
    }

    public async function testAPublicDiskNeedsNoSignature(): Awaitable<void> {
        await $this->seedFile();
        $response = await (
            new ServeFile(
                'local',
                dict['driver' => 'local', 'visibility' => 'public'],
                false,
            )
        )->invoke(
            Request::create('/storage/serve-file-test.txt'),
            'serve-file-test.txt',
        );
        self::assertSame('Hello World', $response->getContent());
    }

    public async function testItCanReceiveAFile(): Awaitable<void> {
        $response = await $this->receive(
            $this->url('receive-file-test.txt', '+1 minute', true),
            'receive-file-test.txt',
            'Hello World',
        );
        self::assertSame(204, $response->status);
        self::assertSame(
            'Hello World',
            await Storage::get('receive-file-test.txt'),
        );
    }

    public async function testItWill403OnWrongUploadSignature(
    ): Awaitable<void> {
        self::assertSame(
            403,
            await self::status(
                $this->receive(
                    $this->url('receive-file-test.txt', '+1 minute', true).'c',
                    'receive-file-test.txt',
                    'Hello World',
                ),
            ),
        );
        self::assertFalse(await Storage::exists('receive-file-test.txt'));
    }

    public async function testItWill403OnExpiredUploadUrl(): Awaitable<void> {
        self::assertSame(
            403,
            await self::status(
                $this->receive(
                    $this->url('receive-file-test.txt', '-1 minute', true),
                    'receive-file-test.txt',
                    'Hello World',
                ),
            ),
        );
        self::assertFalse(await Storage::exists('receive-file-test.txt'));
    }

    public async function testDownloadUrlCannotBeUsedForUpload(
    ): Awaitable<void> {
        await Storage::put('receive-file-test.txt', 'Original Content');
        self::assertSame(
            403,
            await self::status(
                $this->receive(
                    $this->url('receive-file-test.txt', '+1 minute'),
                    'receive-file-test.txt',
                    'Overwritten',
                ),
            ),
        );
        self::assertSame(
            'Original Content',
            await Storage::get('receive-file-test.txt'),
        );
    }

    public async function testUploadUrlCannotBeUsedForDownload(
    ): Awaitable<void> {
        await $this->seedFile();
        self::assertSame(
            403,
            await self::status(
                $this->serve(
                    $this->url('serve-file-test.txt', '+1 minute', true),
                    'serve-file-test.txt',
                ),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_filesystem_serve_file_test(
): Awaitable<void> {
    await (new ServeFileTest())->run();
}
