namespace Hacklar\Test\Laravel\View;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\View\FileViewFinder;

/**
 * Port of laravel/framework tests/View/ViewFileViewFinderTest.php.
 *
 * The filesystem double is ViewFileViewFinderTestFilesystem, which answers
 * exists() from a set of paths and records each path it is asked about,
 * standing in for the expects('exists') calls. The finder's default
 * extensions are css and html (Hack cannot include PHP templates), so the
 * cascades probe foo.css then foo.html where Laravel probes foo.blade.php,
 * foo.php, foo.css and foo.html, and adding an extension leaves three
 * rather than five. __DIR__ is the Laravel test directory here too, and
 * testNormalizedNamespaceHints builds its Fixtures/nested and
 * Fixtures/namespaced directories in a temporary directory, as the PHP
 * fixtures do not exist in this repository. Nothing is left out.
 */
final class ViewFileViewFinderTest extends TestCase {
    public function testBasicViewFinding(): void {
        $finder = $this->getFinder(keyset[__DIR__.'/foo.css']);

        self::assertEquals(__DIR__.'/foo.css', $finder->find('foo'));
    }

    public function testCascadingFileLoading(): void {
        $finder = $this->getFinder(keyset[__DIR__.'/foo.html']);

        self::assertEquals(__DIR__.'/foo.html', $finder->find('foo'));
        self::assertSame(
            vec[__DIR__.'/foo.css', __DIR__.'/foo.html'],
            self::files($finder)->asked,
        );
    }

    public function testDirectoryCascadingFileLoading(): void {
        $finder = $this->getFinder(keyset[__DIR__.'/nested/foo.css']);
        $finder->addLocation(__DIR__.'/nested');

        self::assertEquals(__DIR__.'/nested/foo.css', $finder->find('foo'));
        self::assertSame(
            vec[
                __DIR__.'/foo.css',
                __DIR__.'/foo.html',
                __DIR__.'/nested/foo.css',
            ],
            self::files($finder)->asked,
        );
    }

    public function testNamespacedBasicFileLoading(): void {
        $finder = $this->getFinder(keyset[__DIR__.'/foo/bar/baz.css']);
        $finder->addNamespace('foo', __DIR__.'/foo');

        self::assertEquals(
            __DIR__.'/foo/bar/baz.css',
            $finder->find('foo::bar.baz'),
        );
    }

    public function testCascadingNamespacedFileLoading(): void {
        $finder = $this->getFinder(keyset[__DIR__.'/foo/bar/baz.html']);
        $finder->addNamespace('foo', __DIR__.'/foo');

        self::assertEquals(
            __DIR__.'/foo/bar/baz.html',
            $finder->find('foo::bar.baz'),
        );
    }

    public function testDirectoryCascadingNamespacedFileLoading(): void {
        $finder = $this->getFinder(keyset[__DIR__.'/bar/bar/baz.css']);
        $finder->addNamespace('foo', vec[__DIR__.'/foo', __DIR__.'/bar']);

        self::assertEquals(
            __DIR__.'/bar/bar/baz.css',
            $finder->find('foo::bar.baz'),
        );
        self::assertSame(
            vec[
                __DIR__.'/foo/bar/baz.css',
                __DIR__.'/foo/bar/baz.html',
                __DIR__.'/bar/bar/baz.css',
            ],
            self::files($finder)->asked,
        );
    }

    public function testExceptionThrownWhenViewNotFound(): void {
        $finder = $this->getFinder();

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $finder->find('foo'),
        );
        self::assertSame(
            vec[__DIR__.'/foo.css', __DIR__.'/foo.html'],
            self::files($finder)->asked,
        );
    }

    public function testExceptionThrownOnInvalidViewName(): void {
        $finder = $this->getFinder();
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $finder->find('name::'),
            'No hint path defined for [name].',
        );
    }

    public function testExceptionThrownWhenNoHintPathIsRegistered(): void {
        $finder = $this->getFinder();
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $finder->find('name::foo'),
            'No hint path defined for [name].',
        );
    }

    public function testAddingExtensionPrependsNotAppends(): void {
        $finder = $this->getFinder();
        $finder->addExtension('baz');
        $extensions = $finder->getExtensions();
        self::assertSame('baz', $extensions[0]);
    }

    public function testAddingExtensionsReplacesOldOnes(): void {
        $finder = $this->getFinder();
        $finder->addExtension('baz');
        $finder->addExtension('baz');

        self::assertCount(3, $finder->getExtensions());
    }

    public function testPassingViewWithHintReturnsTrue(): void {
        $finder = $this->getFinder();

        self::assertTrue($finder->hasHintInformation('hint::foo.bar'));
    }

    public function testPassingViewWithoutHintReturnsFalse(): void {
        $finder = $this->getFinder();

        self::assertFalse($finder->hasHintInformation('foo.bar'));
    }

    public function testPassingViewWithFalseHintReturnsFalse(): void {
        $finder = $this->getFinder();

        self::assertFalse($finder->hasHintInformation('::foo.bar'));
    }

    public function pathsProvider(): vec<(string, string)> {
        return vec[
            tuple('incorrect_path', 'incorrect_path'),
        ];
    }

    <<DataProvider('pathsProvider')>>
    public function testNormalizedPaths(
        string $originalPath,
        string $exceptedPath,
    ): void {
        $finder = $this->getFinder();
        $finder->prependLocation($originalPath);
        $normalizedPath = $finder->getPaths()[0];
        self::assertSame($exceptedPath, $normalizedPath);
    }

    public function testNormalizedNamespaceHints(): void {
        $dir = \sys_get_temp_dir().'/view-finder-'.\bin2hex(\random_bytes(6));
        \mkdir($dir.'/Fixtures/nested', 0777, true);
        \mkdir($dir.'/Fixtures/namespaced', 0777, true);
        try {
            $finder = $this->getFinder();
            $finder->addNamespace('foo', $dir.'/Fixtures/../Fixtures/nested');
            $finder->prependNamespace('foo', 'incorrect_path');
            $finder->replaceNamespace(
                'bar',
                vec[$dir.'/Fixtures/nested/../namespaced'],
            );

            self::assertSame(
                vec['incorrect_path', \realpath($dir.'/Fixtures/nested')],
                $finder->getHints()['foo'] ?? null,
            );
            self::assertSame(
                vec[\realpath($dir.'/Fixtures/namespaced')],
                $finder->getHints()['bar'] ?? null,
            );
        } finally {
            \rmdir($dir.'/Fixtures/nested');
            \rmdir($dir.'/Fixtures/namespaced');
            \rmdir($dir.'/Fixtures');
            \rmdir($dir);
        }
    }

    protected function getFinder(
        keyset<string> $existing = keyset[],
    ): FileViewFinder {
        return new FileViewFinder(
            new ViewFileViewFinderTestFilesystem($existing),
            vec[__DIR__],
        );
    }

    private static function files(
        FileViewFinder $finder,
    ): ViewFileViewFinderTestFilesystem {
        return $finder->getFilesystem() as ViewFileViewFinderTestFilesystem;
    }
}

// Answers exists() from the given paths and records each path asked about.
final class ViewFileViewFinderTestFilesystem extends Filesystem {
    public vec<string> $asked = vec[];

    public function __construct(private keyset<string> $existing) {}

    <<__Override>>
    public function exists(string $path): bool {
        $this->asked[] = $path;
        return \HH\Lib\C\contains_key($this->existing, $path);
    }
}

<<__EntryPoint>>
async function laravel_view_file_view_finder_test(): Awaitable<void> {
    await (new ViewFileViewFinderTest())->run();
}
