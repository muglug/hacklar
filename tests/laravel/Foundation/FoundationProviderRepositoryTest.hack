namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\{Application, ProviderRepository};
use type Illuminate\Support\ServiceProvider;

/**
 * Port of laravel/framework tests/Foundation/FoundationProviderRepositoryTest.php.
 *
 * The manifest is a versioned JSON file rather than a PHP file returning
 * an array, and a deferred provider's provides() lists service classes, so
 * the deferred services are keyed by class name. loadManifest() returns
 * the manifest the repository loaded, so testLoadManifestReturnsParsedJSON
 * reads it back after load(). shouldRecompile() takes a typed manifest.
 * A stored manifest is trusted only when it is consistent with the
 * providers being loaded, so the first case lists the deferred provider
 * among them (Laravel's fixture names it in the deferred services only);
 * the manifest written there still holds only the one deferred service,
 * so reading it rather than recompiling is what the case checks.
 * Laravel's writeManifest() throws when the cache directory is missing;
 * the Hack cache is optional, so
 * testWriteManifestThrowsExceptionIfManifestDirDoesntExist checks that the
 * manifest is returned and nothing is written.
 */
final class FoundationProviderRepositoryTest extends TestCase {
    public function testServicesAreRegisteredWhenManifestIsNotRecompiled(
    ): void {
        $app = self::app();
        $manifestPath = self::manifestPath();
        \file_put_contents($manifestPath, \json_encode(dict[
            'version' => ProviderRepository::MANIFEST_VERSION,
            'eager' => vec[nameof RepositoryTestEagerProviderStub],
            'deferred' => dict[
                nameof RepositoryTestDeferredService =>
                    nameof RepositoryTestDeferredProviderStub,
            ],
            'providers' => vec[
                nameof RepositoryTestEagerProviderStub,
                nameof RepositoryTestDeferredProviderStub,
            ],
            'when' => dict[nameof RepositoryTestDeferredProviderStub => vec[]],
        ]));
        $repo = new ProviderRepository($app, new Filesystem(), $manifestPath);

        $repo->load(vec[
            RepositoryTestEagerProviderStub::class,
            RepositoryTestDeferredProviderStub::class,
        ]);

        self::assertInstanceOf(
            RepositoryTestEagerProviderStub::class,
            $app->getProvider(RepositoryTestEagerProviderStub::class),
        );
        self::assertSame(
            dict[
                nameof RepositoryTestDeferredService =>
                    RepositoryTestDeferredProviderStub::class,
            ],
            $app->getDeferredServices(),
        );
        \unlink($manifestPath);
    }

    public function testManifestIsProperlyRecompiled(): void {
        $app = self::app();
        $manifestPath = self::manifestPath();
        $repo = new ProviderRepository($app, new Filesystem(), $manifestPath);

        $repo->load(vec[
            RepositoryTestDeferredProviderStub::class,
            RepositoryTestEagerProviderStub::class,
        ]);

        self::assertInstanceOf(
            RepositoryTestEagerProviderStub::class,
            $app->getProvider(RepositoryTestEagerProviderStub::class),
        );
        self::assertNull(
            $app->getProvider(RepositoryTestDeferredProviderStub::class),
        );
        self::assertSame(
            dict[
                nameof RepositoryTestDeferredService =>
                    RepositoryTestDeferredProviderStub::class,
                nameof RepositoryTestOtherDeferredService =>
                    RepositoryTestDeferredProviderStub::class,
            ],
            $app->getDeferredServices(),
        );

        $decoded = \json_decode(
            (string)\file_get_contents($manifestPath),
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        );
        $written = dict($decoded as KeyedContainer<_, _>);
        self::assertSame(
            vec[
                nameof RepositoryTestDeferredProviderStub,
                nameof RepositoryTestEagerProviderStub,
            ],
            $written['providers'] ?? null,
        );
        self::assertSame(
            vec[nameof RepositoryTestEagerProviderStub],
            $written['eager'] ?? null,
        );
        \unlink($manifestPath);
    }

    public function testShouldRecompileReturnsCorrectValue(): void {
        $repo = new ProviderRepository(
            self::app(),
            new Filesystem(),
            __DIR__.'/services.json',
        );
        $manifest = shape(
            'providers' => vec[RepositoryTestEagerProviderStub::class],
            'eager' => vec[],
            'deferred' => dict[],
            'when' => vec[],
        );

        self::assertTrue($repo->shouldRecompile(null, vec[]));
        self::assertTrue(
            $repo->shouldRecompile($manifest, vec[
                RepositoryTestEagerProviderStub::class,
                RepositoryTestDeferredProviderStub::class,
            ]),
        );
        self::assertFalse(
            $repo->shouldRecompile(
                $manifest,
                vec[RepositoryTestEagerProviderStub::class],
            ),
        );
    }

    public function testLoadManifestReturnsParsedJSON(): void {
        $manifestPath = self::manifestPath();
        \file_put_contents($manifestPath, \json_encode(dict[
            'version' => ProviderRepository::MANIFEST_VERSION,
            'eager' => vec[nameof RepositoryTestEagerProviderStub],
            'deferred' => dict[],
            'providers' => vec[nameof RepositoryTestEagerProviderStub],
            'when' => dict[],
        ]));
        $repo = new ProviderRepository(
            self::app(),
            new Filesystem(),
            $manifestPath,
        );

        $repo->load(vec[RepositoryTestEagerProviderStub::class]);

        self::assertEquals(
            shape(
                'providers' => vec[RepositoryTestEagerProviderStub::class],
                'eager' => vec[RepositoryTestEagerProviderStub::class],
                'deferred' => dict[],
                'when' => vec[],
            ),
            $repo->loadManifest(),
        );
        \unlink($manifestPath);
    }

    public function testWriteManifestStoresToProperLocation(): void {
        $manifestPath = self::manifestPath();
        $repo = new ProviderRepository(
            self::app(),
            new Filesystem(),
            $manifestPath,
        );
        $manifest = shape(
            'providers' => vec[RepositoryTestEagerProviderStub::class],
            'eager' => vec[RepositoryTestEagerProviderStub::class],
            'deferred' => dict[],
            'when' => vec[],
        );

        $result = $repo->writeManifest($manifest);

        self::assertEquals($manifest, $result);
        self::assertSame(
            \json_encode(dict[
                'version' => ProviderRepository::MANIFEST_VERSION,
                'providers' => vec[nameof RepositoryTestEagerProviderStub],
                'eager' => vec[nameof RepositoryTestEagerProviderStub],
                'deferred' => dict[],
                'when' => dict[],
            ]),
            \file_get_contents($manifestPath),
        );
        \unlink($manifestPath);
    }

    public function testWriteManifestThrowsExceptionIfManifestDirDoesntExist(
    ): void {
        $manifestPath = __DIR__.'/cache/services.json';
        $repo = new ProviderRepository(
            self::app(),
            new Filesystem(),
            $manifestPath,
        );
        $manifest = shape(
            'providers' => vec[],
            'eager' => vec[],
            'deferred' => dict[],
            'when' => vec[],
        );

        self::assertEquals($manifest, $repo->writeManifest($manifest));
        self::assertFalse(\file_exists($manifestPath));
    }

    private static function app(): Application {
        return new Application((string)\sys_get_temp_dir());
    }

    private static function manifestPath(): string {
        $base = (string)\tempnam((string)\sys_get_temp_dir(), 'services');
        \unlink($base);
        return $base.'.json';
    }
}

final class RepositoryTestDeferredService {}
final class RepositoryTestOtherDeferredService {}

final class RepositoryTestEagerProviderStub extends ServiceProvider {}

final class RepositoryTestDeferredProviderStub
    extends ServiceProvider
    implements DeferrableProvider {
    public function provides(): vec<class<nonnull>> {
        return vec[
            RepositoryTestDeferredService::class,
            RepositoryTestOtherDeferredService::class,
        ];
    }
}

<<__EntryPoint>>
async function laravel_foundation_provider_repository_test(): Awaitable<void> {
    await (new FoundationProviderRepositoryTest())->run();
}
