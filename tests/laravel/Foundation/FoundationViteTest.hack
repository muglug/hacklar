namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Vite;

/**
 * Port of cases from laravel/framework tests/Foundation/FoundationViteTest.php.
 *
 * Hack differences:
 * - Laravel's app(Vite::class)($entrypoints) is invoke(): Hack does not
 *   type a call through an object's __invoke. Entry points are a vec.
 * - Each test builds a Vite over a temporary public directory, with the
 *   build directory as its asset root, and an asset path resolver that
 *   prefixes https://example.com/, which stands in for app.asset_url.
 * - Attribute resolvers are closures (Laravel also takes arrays), and a
 *   preload resolver returns null rather than false to skip a tag.
 * - preloadedAssets() keys the attributes by name rather than holding the
 *   key="value" strings.
 * - Integrity hashes are checked against the subresource integrity
 *   format, so the integrity case uses sha384 values.
 *
 * Left out: the cases that check the container's Vite or facade, macros,
 * deprecated exceptions, build-directory hashes, content and asset URLs
 * (covered by tests/vite_assets.hack), the protected resolveImports, and
 * the prefetch cases' exact scripts (Laravel's Js::from output); a smaller
 * prefetch case checks the script and its assets.
 */
final class FoundationViteTest extends TestCase {
    private string $public = '';
    private Filesystem $files;

    public function __construct() {
        $this->files = new Filesystem();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->public =
            \sys_get_temp_dir().'/hacklar-vite-'.\bin2hex(\random_bytes(6));
        $this->files->ensureDirectoryExists($this->public);
    }

    <<__Override>>
    protected function tearDown(): void {
        $this->files->deleteDirectory($this->public);
    }

    private function vite(string $buildDir = 'build'): Vite {
        return (new Vite($this->public.'/'.$buildDir))
            ->useHotFile($this->public.'/hot')
            ->useBuildDirectory($buildDir)
            ->createAssetPathsUsing(
                ($path, $_secure) ==> 'https://example.com/'.$path,
            );
    }

    private function makeViteManifest(
        ?dict<string, mixed> $contents = null,
        string $path = 'build',
    ): void {
        $this->files->ensureDirectoryExists($this->public.'/'.$path);
        $manifest = \json_encode(
            $contents ??
                dict[
                    'resources/js/app.js' => dict[
                        'src' => 'resources/js/app.js',
                        'file' => 'assets/app.versioned.js',
                    ],
                    'resources/js/app-with-css-import.js' => dict[
                        'src' => 'resources/js/app-with-css-import.js',
                        'file' => 'assets/app-with-css-import.versioned.js',
                        'css' => vec['assets/imported-css.versioned.css'],
                    ],
                    'resources/css/imported-css.css' => dict[
                        'file' => 'assets/imported-css.versioned.css',
                    ],
                    'resources/js/app-with-shared-css.js' => dict[
                        'src' => 'resources/js/app-with-shared-css.js',
                        'file' => 'assets/app-with-shared-css.versioned.js',
                        'imports' => vec['_someFile.js'],
                    ],
                    'resources/css/app.css' => dict[
                        'src' => 'resources/css/app.css',
                        'file' => 'assets/app.versioned.css',
                    ],
                    '_someFile.js' => dict[
                        'file' => 'assets/someFile.versioned.js',
                        'css' => vec['assets/shared-css.versioned.css'],
                    ],
                    'resources/css/shared-css' => dict[
                        'src' => 'resources/css/shared-css',
                        'file' => 'assets/shared-css.versioned.css',
                    ],
                ],
            \JSON_UNESCAPED_SLASHES,
        );
        \file_put_contents(
            $this->public.'/'.$path.'/manifest.json',
            $manifest as string,
        );
    }

    private function makeViteHotFile(): void {
        \file_put_contents($this->public.'/hot', 'http://localhost:3000');
    }

    public function testViteWithJsOnly(): void {
        $this->makeViteManifest();
        $result = $this->vite()->invoke(vec['resources/js/app.js']);
        self::assertStringEndsWith(
            '<script type="module" src="https://example.com/build/assets/app.versioned.js"></script>',
            $result->toHtml(),
        );
    }

    public function testViteWithCssAndJs(): void {
        $this->makeViteManifest();
        $result = $this->vite()
            ->invoke(vec['resources/css/app.css', 'resources/js/app.js']);
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/build/assets/app.versioned.css" />'.
            '<script type="module" src="https://example.com/build/assets/app.versioned.js"></script>',
            $result->toHtml(),
        );
    }

    public function testViteWithCssImport(): void {
        $this->makeViteManifest();
        $result =
            $this->vite()->invoke(vec['resources/js/app-with-css-import.js']);
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/build/assets/imported-css.versioned.css" />'.
            '<script type="module" src="https://example.com/build/assets/app-with-css-import.versioned.js"></script>',
            $result->toHtml(),
        );
    }

    public function testViteWithSharedCssImport(): void {
        $this->makeViteManifest();
        $result =
            $this->vite()->invoke(vec['resources/js/app-with-shared-css.js']);
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/build/assets/shared-css.versioned.css" />'.
            '<script type="module" src="https://example.com/build/assets/app-with-shared-css.versioned.js"></script>',
            $result->toHtml(),
        );
    }

    public function testViteWithNestedCssImport(): void {
        $buildDir = 'nested';
        $this->makeViteManifest(
            dict[
                'resources/js/app.js' => dict[
                    'src' => 'resources/js/app.js',
                    'file' => 'assets/app.versioned.js',
                    'imports' => vec['_layout.js'],
                ],
                '_layout.js' => dict[
                    'file' => 'assets/layout.versioned.js',
                    'css' => vec['assets/layout.versioned.css'],
                    'imports' => vec['_header.js'],
                ],
                '_header.js' => dict[
                    'file' => 'assets/header.versioned.js',
                    'css' => vec['assets/header.versioned.css'],
                ],
            ],
            $buildDir,
        );
        $result = $this->vite($buildDir)
            ->invoke(vec['resources/js/app.js'], $buildDir);
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/nested/assets/layout.versioned.css" />'.
            '<link rel="stylesheet" href="https://example.com/nested/assets/header.versioned.css" />'.
            '<script type="module" src="https://example.com/nested/assets/app.versioned.js"></script>',
            $result->toHtml(),
        );
    }

    public function testItCanRetrieveTheDevServerUrl(): void {
        $this->makeViteHotFile();
        self::assertSame(
            'http://localhost:3000',
            $this->vite()->devServerUrl(),
        );
    }

    public function testTheDevServerUrlIsNullWhenNotRunningHot(): void {
        self::assertNull($this->vite()->devServerUrl());
    }

    public function testViteHotModuleReplacementWithJsOnly(): void {
        $this->makeViteHotFile();
        $result = $this->vite()->invoke(vec['resources/js/app.js']);
        self::assertSame(
            '<script type="module" src="http://localhost:3000/@vite/client"></script>'.
            '<script type="module" src="http://localhost:3000/resources/js/app.js"></script>',
            $result->toHtml(),
        );
    }

    public function testViteHotModuleReplacementWithJsAndCss(): void {
        $this->makeViteHotFile();
        $result = $this->vite()
            ->invoke(vec['resources/css/app.css', 'resources/js/app.js']);
        self::assertSame(
            '<script type="module" src="http://localhost:3000/@vite/client"></script>'.
            '<link rel="stylesheet" href="http://localhost:3000/resources/css/app.css" />'.
            '<script type="module" src="http://localhost:3000/resources/js/app.js"></script>',
            $result->toHtml(),
        );
    }

    public function testItCanSpecifyCspNonceWithManifest(): void {
        $this->makeViteManifest();
        $vite = $this->vite();
        $nonce = $vite->useCspNonce('expected-nonce');
        $result =
            $vite->invoke(vec['resources/css/app.css', 'resources/js/app.js']);
        self::assertSame('expected-nonce', $nonce);
        self::assertSame('expected-nonce', $vite->cspNonce());
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/build/assets/app.versioned.css" nonce="expected-nonce" />'.
            '<script type="module" src="https://example.com/build/assets/app.versioned.js" nonce="expected-nonce"></script>',
            $result->toHtml(),
        );
    }

    public function testReactRefreshWithNoNonce(): void {
        $this->makeViteHotFile();
        $result = $this->vite()->reactRefresh();
        self::assertStringNotContainsString('nonce', $result?->toHtml() ?? '');
        self::assertStringContainsString(
            "import RefreshRuntime from 'http://localhost:3000/@react-refresh'",
            $result?->toHtml() ?? '',
        );
    }

    public function testReactRefreshNonce(): void {
        $this->makeViteHotFile();
        $vite = $this->vite();
        $nonce = $vite->useCspNonce('expected-nonce');
        $result = $vite->reactRefresh();
        self::assertStringContainsString(
            Str\format('nonce="%s"', $nonce),
            $result?->toHtml() ?? '',
        );
        self::assertNull($this->vite()->useHotFile('/missing')->reactRefresh());
    }

    public function testItCanInjectIntegrityWhenPresentInManifest(): void {
        $buildDir = 'integrity';
        $this->makeViteManifest(
            dict[
                'resources/js/app.js' => dict[
                    'src' => 'resources/js/app.js',
                    'file' => 'assets/app.versioned.js',
                    'integrity' => 'sha384-appjs',
                ],
                'resources/css/app.css' => dict[
                    'src' => 'resources/css/app.css',
                    'file' => 'assets/app.versioned.css',
                    'integrity' => 'sha384-appcss',
                ],
            ],
            $buildDir,
        );
        $result = $this->vite($buildDir)
            ->invoke(
                vec['resources/css/app.css', 'resources/js/app.js'],
                $buildDir,
            );
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/integrity/assets/app.versioned.css" integrity="sha384-appcss" />'.
            '<script type="module" src="https://example.com/integrity/assets/app.versioned.js" integrity="sha384-appjs"></script>',
            $result->toHtml(),
        );
    }

    public function testItCanSpecifyArbitraryAttributesForScriptTagsWhenBuilt(
    ): void {
        $this->makeViteManifest();
        $vite = $this->vite()
            ->useScriptTagAttributes(
                ($_src, $_url, $_chunk, $_manifest) ==>
                    dict['general' => 'attribute'],
            )
            ->useScriptTagAttributes(($src, $url, $chunk, $manifest) ==> {
                self::assertSame('resources/js/app.js', $src);
                self::assertSame(
                    'https://example.com/build/assets/app.versioned.js',
                    $url,
                );
                self::assertSame(
                    'assets/app.versioned.js',
                    $chunk['file'] ?? null,
                );
                self::assertNotNull($manifest);
                return dict[
                    'crossorigin' => true,
                    'data-persistent-across-pages' => 'YES',
                    'remove-me' => false,
                    'keep-me' => true,
                    'null' => null,
                    'empty-string' => '',
                    'zero' => 0,
                ];
            });
        $result =
            $vite->invoke(vec['resources/css/app.css', 'resources/js/app.js']);
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/build/assets/app.versioned.css" />'.
            '<script type="module" src="https://example.com/build/assets/app.versioned.js" general="attribute" crossorigin data-persistent-across-pages="YES" keep-me empty-string="" zero="0"></script>',
            $result->toHtml(),
        );
    }

    public function testItCanSpecifyArbitraryAttributesForStylesheetTagsWhenHotModuleReloading(
    ): void {
        $this->makeViteHotFile();
        $vite = $this->vite()->useStyleTagAttributes(
            ($_src, $_url, $_chunk, $_manifest) ==>
                dict['general' => 'attribute'],
        );
        $result =
            $vite->invoke(vec['resources/css/app.css', 'resources/js/app.js']);
        self::assertSame(
            '<script type="module" src="http://localhost:3000/@vite/client"></script>'.
            '<link rel="stylesheet" href="http://localhost:3000/resources/css/app.css" general="attribute" />'.
            '<script type="module" src="http://localhost:3000/resources/js/app.js"></script>',
            $result->toHtml(),
        );
    }

    public function testItGeneratesPreloadDirectivesForJsAndCssImports(): void {
        $buildDir = 'jetstream';
        $manifest = \json_decode(
            \file_get_contents(__DIR__.'/Fixtures/jetstream-manifest.json')
                as string,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as dict<_, _>;
        $this->makeViteManifest(
            \HH\Lib\Dict\map_keys($manifest, $key ==> (string)$key),
            $buildDir,
        );
        $vite = $this->vite($buildDir);
        $result =
            $vite->invoke(vec['resources/js/Pages/Auth/Login.vue'], $buildDir);
        $url = (string $file) ==> 'https://example.com/jetstream/assets/'.$file;
        self::assertSame(
            '<link rel="preload" as="style" href="'.
            $url('app.9842b564.css').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('Login.8c52c4a3.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('app.a26d8e4d.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('AuthenticationCard.47ef70cc.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('_plugin-vue_export-helper.cdc0426e.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('AuthenticationCardLogo.9999a373.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('Checkbox.33ba23f3.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('TextInput.e2f0248c.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('InputLabel.d245ec4e.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('PrimaryButton.931d2859.js').
            '" />'.
            '<link rel="stylesheet" href="'.
            $url('app.9842b564.css').
            '" />'.
            '<script type="module" src="'.
            $url('Login.8c52c4a3.js').
            '"></script>',
            $result->toHtml(),
        );
        self::assertSame(
            dict['rel' => 'preload', 'as' => 'style'],
            $vite->preloadedAssets()[$url('app.9842b564.css')] ?? null,
        );
        self::assertSame(
            dict['rel' => 'modulepreload', 'as' => 'script'],
            $vite->preloadedAssets()[$url('Login.8c52c4a3.js')] ?? null,
        );
        self::assertCount(10, $vite->preloadedAssets());
    }

    public function testItCanSuppressPreloadTagGeneration(): void {
        $buildDir = 'suppress';
        $this->makeViteManifest(
            dict[
                'resources/js/app.js' => dict[
                    'src' => 'resources/js/app.js',
                    'file' => 'assets/app.versioned.js',
                    'imports' => vec['import.js', 'import-nopreload.js'],
                    'css' => vec[
                        'assets/app.versioned.css',
                        'assets/app-nopreload.versioned.css',
                    ],
                ],
                'resources/js/app-nopreload.js' => dict[
                    'src' => 'resources/js/app-nopreload.js',
                    'file' => 'assets/app-nopreload.versioned.js',
                ],
                'import.js' => dict['file' => 'assets/import.versioned.js'],
                'import-nopreload.js' => dict[
                    'file' => 'assets/import-nopreload.versioned.js',
                ],
                'resources/css/app.css' => dict[
                    'src' => 'resources/css/app.css',
                    'file' => 'assets/app.versioned.css',
                ],
                'resources/css/app-nopreload.css' => dict[
                    'src' => 'resources/css/app-nopreload.css',
                    'file' => 'assets/app-nopreload.versioned.css',
                ],
            ],
            $buildDir,
        );
        $vite = $this->vite($buildDir)
            ->usePreloadTagAttributes(
                ($src, $_url, $_chunk, $_manifest) ==>
                    $src is nonnull && Str\contains($src, 'nopreload')
                        ? null
                        : dict[],
            );
        $result = $vite->invoke(
            vec['resources/js/app.js', 'resources/js/app-nopreload.js'],
            $buildDir,
        );
        $url = (string $file) ==> 'https://example.com/suppress/assets/'.$file;
        self::assertSame(
            '<link rel="preload" as="style" href="'.
            $url('app.versioned.css').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('app.versioned.js').
            '" />'.
            '<link rel="modulepreload" as="script" href="'.
            $url('import.versioned.js').
            '" />'.
            '<link rel="stylesheet" href="'.
            $url('app.versioned.css').
            '" />'.
            '<link rel="stylesheet" href="'.
            $url('app-nopreload.versioned.css').
            '" />'.
            '<script type="module" src="'.
            $url('app.versioned.js').
            '"></script>'.
            '<script type="module" src="'.
            $url('app-nopreload.versioned.js').
            '"></script>',
            $result->toHtml(),
        );
        self::assertCount(3, $vite->preloadedAssets());
    }

    public function testItCanPrefetchAggressively(): void {
        $this->makeViteManifest(dict[
            'resources/js/app.js' => dict[
                'src' => 'resources/js/app.js',
                'file' => 'assets/app.js',
                'dynamicImports' => vec['resources/js/Pages/Login.vue'],
            ],
            'resources/js/Pages/Login.vue' => dict[
                'file' => 'assets/Login.js',
                'imports' => vec['_Layout.js'],
            ],
            '_Layout.js' => dict['file' => 'assets/Layout.js'],
        ]);
        $vite = $this->vite()->withEntryPoints(vec['resources/js/app.js']);
        $vite->useCspNonce('nonce');
        $html = $vite->prefetch()->toHtml();
        self::assertStringContainsString(
            "<script nonce=\"nonce\">\nwindow.addEventListener('load'",
            $html,
        );
        self::assertStringContainsString(
            '"href":"https://example.com/build/assets/Login.js"',
            $html,
        );
        self::assertStringContainsString(
            '"href":"https://example.com/build/assets/Layout.js"',
            $html,
        );
        self::assertStringContainsString('"rel":"prefetch"', $html);
        self::assertStringContainsString(
            'fragment.append(makeLink(asset))',
            $html,
        );

        $waterfall = $this->vite()
            ->withEntryPoints(vec['resources/js/app.js'])
            ->prefetch(2, 'vite:prefetch')
            ->toHtml();
        self::assertStringContainsString(
            "window.addEventListener('vite:prefetch'",
            $waterfall,
        );
        self::assertStringContainsString(', 2)', $waterfall);
    }

    public function testViteCanMergeEntryPoints(): void {
        $this->makeViteManifest();
        $vite = $this->vite()
            ->withEntryPoints(vec['resources/js/app.js'])
            ->mergeEntryPoints(
                vec['resources/css/app.css', 'resources/js/app.js'],
            );
        self::assertStringEndsWith(
            '<link rel="stylesheet" href="https://example.com/build/assets/app.versioned.css" />'.
            '<script type="module" src="https://example.com/build/assets/app.versioned.js"></script>',
            $vite->toHtml(),
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_vite_test(): Awaitable<void> {
    await (new FoundationViteTest())->run();
}
