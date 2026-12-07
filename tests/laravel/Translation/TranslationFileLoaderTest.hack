namespace Hacklar\Test\Laravel\Translation;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\FileLoader;

/**
 * Port of laravel/framework tests/Translation/TranslationFileLoaderTest.php.
 * Every test is ported.
 *
 * Group files are JSON in Hack (en/messages.json for en/messages.php), and
 * the loader reads through a file reader in place of Laravel's Filesystem.
 * The Filesystem doubles are FakeTranslationFiles: canned contents per path,
 * where exists returning false is a missing path, getRequire's arrays are
 * JSON, and expects(...)->never() is asserting the reads.
 * testLoadMethodForJSONPreservesNumericKeys's keys stay strings ('404'):
 * Hack dicts do not turn integer-like string keys into ints as PHP arrays
 * do. The order and the replacements are upstream's.
 * testLoadMethodReadsTheLocalDiskByDefault is Hack-only: it covers the
 * default reader against Fixtures/lang.
 */
final class TranslationFileLoaderTest extends TestCase {
    public function testLoadMethodLoadsTranslationsFromAddedPath(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en/messages.json' => '{"foo":"bar"}',
            __DIR__.'/another/en/messages.json' => '{"baz":"backagesplash"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addPath(__DIR__.'/another');

        self::assertEquals(
            dict['foo' => 'bar', 'baz' => 'backagesplash'],
            $loader->load('en', 'messages'),
        );
    }

    public function testLoadMethodIgnoresLocalesAndGroupsContainingPathTraversal(
    ): void {
        $files = new FakeTranslationFiles(dict[]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addNamespace('namespace', __DIR__.'/namespace');

        self::assertEquals(dict[], $loader->load('../secret', 'config'));
        self::assertEquals(dict[], $loader->load('..\\secret', 'config'));
        self::assertEquals(dict[], $loader->load('..', 'secret/config'));
        self::assertEquals(dict[], $loader->load("en\0", 'messages'));
        self::assertEquals(dict[], $loader->load('en', '../../secret/config'));
        self::assertEquals(dict[], $loader->load('en', '..\\secret\\config'));
        self::assertEquals(
            dict[],
            $loader->load('../secret', 'config', 'namespace'),
        );
        self::assertEquals(dict[], $loader->load('../secret', '*', '*'));
        self::assertSame(vec[], $files->reads);
    }

    public function testLoadMethodAllowsGroupsInSubdirectories(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en/admin/messages.json' => '{"foo":"bar"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);

        self::assertEquals(
            dict['foo' => 'bar'],
            $loader->load('en', 'admin/messages'),
        );
    }

    public function testLoadMethodHandlesMissingAddedPath(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en/messages.json' => '{"foo":"bar"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addPath(__DIR__.'/missing');

        self::assertEquals(
            dict['foo' => 'bar'],
            $loader->load('en', 'messages'),
        );
        self::assertSame(
            vec[
                __DIR__.'/en/messages.json',
                __DIR__.'/missing/en/messages.json',
            ],
            $files->reads,
        );
    }

    public function testLoadMethodOverwritesExistingKeysFromAddedPath(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en/messages.json' => '{"foo":"bar"}',
            __DIR__.'/another/en/messages.json' => '{"foo":"baz"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addPath(__DIR__.'/another');

        self::assertEquals(
            dict['foo' => 'baz'],
            $loader->load('en', 'messages'),
        );
    }

    public function testLoadMethodLoadsTranslationsFromMultipleAddedPaths(
    ): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en/messages.json' => '{"foo":"bar"}',
            __DIR__.'/another/en/messages.json' => '{"baz":"backagesplash"}',
            __DIR__.'/yet-another/en/messages.json' => '{"qux":"quux"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addPath(__DIR__.'/another');
        $loader->addPath(__DIR__.'/yet-another');

        self::assertEquals(
            dict['foo' => 'bar', 'baz' => 'backagesplash', 'qux' => 'quux'],
            $loader->load('en', 'messages'),
        );
    }

    public function testLoadMethodWithoutNamespacesProperlyCallsLoader(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en/foo.json' => '["messages"]',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);

        self::assertEquals(
            dict[0 => 'messages'],
            $loader->load('en', 'foo', null),
        );
    }

    public function testLoadMethodWithoutNamespacesProperlyCallsLoaderWithMultiplePaths(
    ): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en/foo.json' => '{"messages":"first"}',
            __DIR__.'/second/en/foo.json' => '{"messages":"second"}',
        ]);
        $loader =
            new FileLoader($files->reader(), vec[__DIR__, __DIR__.'/second']);

        self::assertEquals(
            dict['messages' => 'second'],
            $loader->load('en', 'foo', null),
        );
    }

    public function testLoadMethodWithNamespacesProperlyCallsLoader(): void {
        $files = new FakeTranslationFiles(dict[
            'bar/en/foo.json' => '{"foo":"bar"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addNamespace('namespace', 'bar');

        self::assertEquals(
            dict['foo' => 'bar'],
            $loader->load('en', 'foo', 'namespace'),
        );
        self::assertSame(
            vec['bar/en/foo.json', __DIR__.'/vendor/namespace/en/foo.json'],
            $files->reads,
        );
    }

    public function testLoadMethodWithNamespacesProperlyCallsLoaderWithMultiplePaths(
    ): void {
        $files = new FakeTranslationFiles(dict[
            'test-namespace-dir/en/foo.json' => '{"foo":"bar"}',
        ]);
        $loader =
            new FileLoader($files->reader(), vec[__DIR__, __DIR__.'/second']);
        $loader->addNamespace('namespace', 'test-namespace-dir');

        self::assertEquals(
            dict['foo' => 'bar'],
            $loader->load('en', 'foo', 'namespace'),
        );
        self::assertSame(
            vec[
                'test-namespace-dir/en/foo.json',
                __DIR__.'/vendor/namespace/en/foo.json',
                __DIR__.'/second/vendor/namespace/en/foo.json',
            ],
            $files->reads,
        );
    }

    public function testLoadMethodWithNamespacesProperlyCallsLoaderAndLoadsLocalOverrides(
    ): void {
        $files = new FakeTranslationFiles(dict[
            'bar/en/foo.json' => '{"foo":"bar"}',
            __DIR__.'/vendor/namespace/en/foo.json' =>
                '{"foo":"override","baz":"boom"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addNamespace('namespace', 'bar');

        self::assertEquals(
            dict['foo' => 'override', 'baz' => 'boom'],
            $loader->load('en', 'foo', 'namespace'),
        );
    }

    public function testLoadMethodWithNamespacesProperlyCallsLoaderAndLoadsLocalOverridesWithMultiplePaths(
    ): void {
        $files = new FakeTranslationFiles(dict[
            'test-namespace-dir/en/foo.json' => '{"foo":"bar"}',
            __DIR__.'/vendor/namespace/en/foo.json' =>
                '{"foo":"override","baz":"boom"}',
            __DIR__.'/second/vendor/namespace/en/foo.json' =>
                '{"foo":"override-2","baz":"boom-2"}',
        ]);
        $loader =
            new FileLoader($files->reader(), vec[__DIR__, __DIR__.'/second']);
        $loader->addNamespace('namespace', 'test-namespace-dir');

        self::assertEquals(
            dict['foo' => 'override-2', 'baz' => 'boom-2'],
            $loader->load('en', 'foo', 'namespace'),
        );
    }

    public function testLoadMethodWithNamespacesProperlyCallsLoaderAndLoadsLocalOverridesWithMultiplePathsWithMissingKey(
    ): void {
        $files = new FakeTranslationFiles(dict[
            'test-namespace-dir/en/foo.json' => '{"foo":"bar"}',
            __DIR__.'/vendor/namespace/en/foo.json' =>
                '{"foo":"override","baz":"boom"}',
            __DIR__.'/second/vendor/namespace/en/foo.json' =>
                '{"baz":"boom-2"}',
        ]);
        $loader =
            new FileLoader($files->reader(), vec[__DIR__, __DIR__.'/second']);
        $loader->addNamespace('namespace', 'test-namespace-dir');

        self::assertEquals(
            dict['foo' => 'override', 'baz' => 'boom-2'],
            $loader->load('en', 'foo', 'namespace'),
        );
    }

    public function testEmptyArraysReturnedWhenFilesDontExist(): void {
        $files = new FakeTranslationFiles(dict[]);
        $loader = new FileLoader($files->reader(), __DIR__);

        self::assertSame(dict[], $loader->load('en', 'foo', null));
        self::assertSame(vec[__DIR__.'/en/foo.json'], $files->reads);
    }

    public function testEmptyArraysReturnedWhenFilesDontExistForNamespacedItems(
    ): void {
        $files = new FakeTranslationFiles(dict[]);
        $loader = new FileLoader($files->reader(), __DIR__);

        self::assertSame(dict[], $loader->load('en', 'foo', 'bar'));
        self::assertSame(vec[], $files->reads);
    }

    public function testLoadMethodForJSONProperlyCallsLoader(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en.json' => '{"foo":"bar"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);

        self::assertEquals(dict['foo' => 'bar'], $loader->load('en', '*', '*'));
    }

    public function testLoadMethodForJSONProperlyCallsLoaderForMultiplePaths(
    ): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en.json' => '{"foo":"bar"}',
            __DIR__.'/another/en.json' =>
                '{"foo":"backagebar", "baz": "backagesplash"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addJsonPath(__DIR__.'/another');

        self::assertEquals(
            dict['foo' => 'bar', 'baz' => 'backagesplash'],
            $loader->load('en', '*', '*'),
        );
    }

    public function testLoadMethodForJSONPreservesNumericKeys(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/en.json' => '{"404":"Page not found","foo":"bar"}',
            __DIR__.'/another/en.json' =>
                '{"404":"Not found","500":"Server error"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addJsonPath(__DIR__.'/another');

        self::assertSame(
            dict[
                '404' => 'Page not found',
                '500' => 'Server error',
                'foo' => 'bar',
            ],
            $loader->load('en', '*', '*'),
        );
    }

    public function testLoadMethodThrowExceptionWhenProvideInvalidJSON(): void {
        $files = new FakeTranslationFiles(dict[
            __DIR__.'/invalid/en.json' =>
                '.{"foo":"cricket", "baz": "football"}',
        ]);
        $loader = new FileLoader($files->reader(), __DIR__);
        $loader->addJsonPath(__DIR__.'/invalid');

        self::assertThrows(
            \RuntimeException::class,
            () ==> $loader->load('en', '*', '*'),
        );
    }

    public function testAllRegisteredNamespaceReturnProperly(): void {
        $loader = new FileLoader(
            (new FakeTranslationFiles(dict[]))->reader(),
            __DIR__,
        );
        $loader->addNamespace('namespace', 'foo');
        $loader->addNamespace('namespace2', 'bar');
        self::assertEquals(
            dict['namespace' => 'foo', 'namespace2' => 'bar'],
            $loader->namespaces(),
        );
    }

    public function testAllAddedJsonPathsReturnProperly(): void {
        $loader = new FileLoader(
            (new FakeTranslationFiles(dict[]))->reader(),
            __DIR__,
        );
        $path1 = __DIR__.'/another';
        $path2 = __DIR__.'/another2';
        $loader->addJsonPath($path1);
        $loader->addJsonPath($path2);
        self::assertEquals(vec[$path1, $path2], $loader->jsonPaths());
    }

    public function testAllAddedPathsReturnProperly(): void {
        $loader = new FileLoader(
            (new FakeTranslationFiles(dict[]))->reader(),
            __DIR__,
        );
        $path1 = __DIR__.'/another';
        $path2 = __DIR__.'/another2';
        $loader->addPath($path1);
        $loader->addPath($path2);
        self::assertEquals(vec[$path1, $path2], Vec\drop($loader->paths(), 1));
    }

    public function testLoadMethodReadsTheLocalDiskByDefault(): void {
        $loader = new FileLoader(null, __DIR__.'/Fixtures/lang');

        self::assertEquals(
            dict['foo' => 'bar', 'nested' => dict['baz' => 'qux']],
            $loader->load('en', 'messages'),
        );
        self::assertEquals(
            dict['json' => 'From JSON'],
            $loader->load('en', '*', '*'),
        );
        self::assertSame(dict[], $loader->load('fr', 'messages'));
        self::assertCount(0, $loader->load('fr', '*', '*'));
        self::assertTrue(C\is_empty($loader->namespaces()));
    }
}

// Laravel's Filesystem double: canned file contents by path, recording
// each read.
final class FakeTranslationFiles {
    public vec<string> $reads = vec[];

    public function __construct(private dict<string, string> $contents) {}

    public function reader(): (function(string): ?string) {
        return (string $path): ?string ==> {
            $this->reads[] = $path;
            return $this->contents[$path] ?? null;
        };
    }
}

<<__EntryPoint>>
async function laravel_translation_file_loader_test(): Awaitable<void> {
    await (new TranslationFileLoaderTest())->run();
}
