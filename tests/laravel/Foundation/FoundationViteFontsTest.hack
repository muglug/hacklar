namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\{Vite, ViteException, ViteFonts};

/**
 * Port of laravel/framework tests/Foundation/FoundationViteFontsTest.php.
 *
 * Hack differences:
 * - Each test builds a Vite over a temporary public directory's build/
 *   asset root, with that directory's hot file, where Laravel resolves the
 *   container's Vite with public_path(); the hot file is set with
 *   useHotFile(), as this port's Vite has no default one.
 * - Preload URLs are the root-relative public URLs the other Vite tags
 *   use (/build/...), where Laravel prefixes app.asset_url
 *   (https://example.com/build/...).
 * - fonts() takes the aliases as a vec, so the string alias case passes
 *   vec['sans'].
 * - useCspNonce() is given the nonce, as this port's generated nonce is a
 *   UUID rather than Str::random(40).
 * - PHPUnit's expectExceptionObject() checks that the message contains
 *   the expected one, which assertThrowsContaining() does here.
 * - filterVariables() is protected on a final class, so it is reached by
 *   reflection, as in Laravel; its aliases parameter is a vec<string>.
 *
 * Left out:
 * - testFontsRespectsCreateAssetPathsUsing,
 *   testFontsRespectsUsePreloadTagAttributes,
 *   testFontsRespectsPreloadTagAttributesReturningFalse,
 *   testFontsPreloadCallbackReceivesStableSourceIdentifier: this port's
 *   Vite has neither createAssetPathsUsing() nor preload tag attribute
 *   resolvers.
 * - testFontsCallsIsRunningHotOnceInHotMode,
 *   testFontsCallsIsRunningHotOnceInBuildMode: Vite is final, so no
 *   subclass can count the isRunningHot() calls.
 */
final class FoundationViteFontsTest extends TestCase {
    private string $public = '';
    private Filesystem $files;

    public function __construct() {
        $this->files = new Filesystem();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->public = \sys_get_temp_dir().
            '/hacklar-vite-fonts-'.
            \bin2hex(\random_bytes(6));
        $this->files->ensureDirectoryExists($this->public);
    }

    <<__Override>>
    protected function tearDown(): void {
        (new ViteFonts($this->public))->flush();
        $this->files->deleteDirectory($this->public);
    }

    private function vite(): Vite {
        return (new Vite($this->public.'/build'))
            ->useHotFile($this->public.'/hot');
    }

    private static function assertThrowsContaining(
        string $message,
        (function(): mixed) $callback,
    ): void {
        try {
            $callback();
        } catch (ViteException $error) {
            self::assertStringContainsString($message, $error->getMessage());
            return;
        }
        self::fail('Failed asserting that a ViteException is thrown.');
    }

    public function testFontsReturnsEmptyStringWhenNoManifestExists(): void {
        $result = $this->vite()->fonts();

        self::assertSame('', $result->toHtml());
    }

    public function testFontsReturnsEmptyStringWhenHotFileExistsButNoHotManifest(
    ): void {
        $this->makeHotFile();

        $result = $this->vite()->fonts();

        self::assertSame('', $result->toHtml());
    }

    public function testFontsRendersPreloadsAndStyleInBuildMode(): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; src: url('../fonts/inter-400.woff2') format('woff2'); }",
        );

        $result = $this->vite()->fonts();

        self::assertStringContainsString(
            '<link rel="preload" as="font" href="/build/assets/inter-400.woff2" type="font/woff2" crossorigin="anonymous" />',
            $result->toHtml(),
        );
        self::assertStringContainsString(
            "<style>\n@font-face { font-family: 'Inter'; src: url('../fonts/inter-400.woff2') format('woff2'); }\n</style>",
            $result->toHtml(),
        );
    }

    public function testFontsRendersPreloadsBeforeStyle(): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $result = $this->vite()->fonts()->toHtml();

        $preloadPos = Str\search($result, '<link rel="preload"');
        $stylePos = Str\search($result, '<style>');

        self::assertNotNull($preloadPos);
        self::assertNotNull($stylePos);
        self::assertLessThan($stylePos as nonnull, $preloadPos as nonnull);
    }

    public function testFontsRendersInHotMode(): void {
        $this->makeHotFile();
        $this->makeHotFontsManifest();

        $result = $this->vite()->fonts();

        self::assertStringContainsString(
            '<link rel="preload" as="font" href="http://localhost:3000/__laravel_vite_plugin__/fonts/inter.woff2" type="font/woff2" crossorigin="anonymous" />',
            $result->toHtml(),
        );
        self::assertStringContainsString(
            "<style>\n@font-face { font-family: 'Inter'; src: url('http://localhost:3000/fonts/inter.woff2'); }\n</style>",
            $result->toHtml(),
        );
    }

    public function testFontsRespectsCustomBuildDirectory(): void {
        $this->makeFontsManifest(self::defaultManifest(), 'custom-build');
        $this->makeFontsCssFile(
            'custom-build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $result = $this->vite()->useBuildDirectory('custom-build')->fonts();

        self::assertStringContainsString(
            'href="/custom-build/assets/inter-400.woff2"',
            $result->toHtml(),
        );
    }

    public function testFontsAppliesCspNonceToStyleAndPreloads(): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $vite = $this->vite();
        $vite->useCspNonce('random-string-with-length:40');

        $result = $vite->fonts()->toHtml();

        self::assertStringContainsString(
            'nonce="random-string-with-length:40"',
            $result,
        );
        self::assertStringContainsString(
            '<style nonce="random-string-with-length:40">',
            $result,
        );
        self::assertStringContainsString(
            '<link rel="preload" as="font" href="/build/assets/inter-400.woff2" type="font/woff2" crossorigin="anonymous" nonce="random-string-with-length:40" />',
            $result,
        );
    }

    public function testFontsFiltersByAliasUsingManifestFamilyStyles(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' =>
                        "@font-face { font-family: \"Inter\"; src: url('inter.woff2'); }\n\n@font-face { font-family: \"Inter fallback\"; src: local(\"Arial\"); }",
                    'mono' =>
                        "@font-face { font-family: \"JetBrains Mono\"; src: url('jb.woff2'); }",
                ],
                'variables' => dict[
                    'sans' => '--font-sans: "Inter", "Inter fallback";',
                    'mono' => '--font-mono: "JetBrains Mono";',
                ],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
                self::preload(
                    'mono',
                    'JetBrains Mono',
                    400,
                    'assets/jetbrains-400.woff2',
                ),
            ],
            'families' => dict[
                'sans' => self::family('Inter', '--font-sans'),
                'mono' => self::family('JetBrains Mono', '--font-mono'),
            ],
        ]);
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            'full-css-not-used-during-filtering',
        );

        $result = $this->vite()->fonts(vec['sans'])->toHtml();

        self::assertStringContainsString('inter-400.woff2', $result);
        self::assertStringNotContainsString('jetbrains-400.woff2', $result);
        self::assertStringContainsString('font-family: "Inter"', $result);
        self::assertStringContainsString(
            'font-family: "Inter fallback"',
            $result,
        );
        self::assertStringNotContainsString(
            'font-family: "JetBrains Mono"',
            $result,
        );
        self::assertStringContainsString(':root {', $result);
        self::assertStringContainsString('--font-sans:', $result);
        self::assertStringNotContainsString('--font-mono:', $result);
        self::assertStringNotContainsString(
            'full-css-not-used-during-filtering',
            $result,
        );
    }

    public function testFontsFilteredByAliasDoesNotThrowForMalformedPreloadOfOtherAlias(
    ): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'inline' => "@font-face { font-family: 'Inter'; }",
                'familyStyles' => dict[
                    'sans' => "@font-face { font-family: 'Inter'; }",
                ],
                'variables' => vec[],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
                dict['alias' => 'broken', 'family' => 'Broken', 'as' => 'font'],
            ],
            'families' => dict[
                'sans' => self::family('Inter', '--font-sans'),
                'broken' => self::family('Broken', '--font-broken'),
            ],
        ]);

        $result = $this->vite()->fonts(vec['sans'])->toHtml();

        self::assertStringContainsString('inter-400.woff2', $result);
    }

    public function testFontsAcceptsStringAlias(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'inline' => "@font-face { font-family: 'Inter'; }",
                'familyStyles' => dict[
                    'sans' => "@font-face { font-family: 'Inter'; }",
                ],
                'variables' => vec[],
            ],
            'preloads' => vec[],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        $result = $this->vite()->fonts(vec['sans'])->toHtml();

        self::assertStringContainsString("font-family: 'Inter'", $result);
    }

    public function testFontsRecordsPreloadedAssets(): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $vite = $this->vite();
        $vite->fonts();

        self::assertArrayHasKey(
            '/build/assets/inter-400.woff2',
            $vite->preloadedAssets(),
        );
    }

    public function testFontsDoesNotDuplicatePreloadedAssets(): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $vite = $this->vite();

        $first = $vite->fonts()->toHtml();
        $second = $vite->fonts()->toHtml();

        self::assertSame(1, \substr_count($first, '<link'));
        self::assertSame(0, \substr_count($second, '<link'));
    }

    public function testMalformedManifestThrowsException(): void {
        $this->files->ensureDirectoryExists($this->public.'/build');
        $this->files->put(
            $this->public.'/build/fonts-manifest.json',
            'not-valid-json{',
        );

        self::assertThrowsContaining(
            'not valid JSON',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testUnsupportedManifestVersionThrowsException(): void {
        $this->makeFontsManifest(dict['version' => 99, 'families' => vec[]]);

        self::assertThrowsContaining(
            'Unsupported font manifest version [99]. Supported versions: 1.',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testMissingManifestVersionThrowsException(): void {
        $this->makeFontsManifest(dict[
            'style' => dict['inline' => ''],
            'families' => vec[],
        ]);

        self::assertThrowsContaining(
            'missing the [version] key',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testMissingFamiliesKeyThrowsException(): void {
        $this->makeFontsManifest(dict['version' => 1]);

        self::assertThrowsContaining(
            'missing the [families] key',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testMissingCssFileThrowsException(): void {
        $this->makeFontsManifest();

        self::assertThrowsContaining(
            'Unable to locate font CSS file',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testUnknownRequestedAliasThrowsException(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict['inline' => ''],
            'preloads' => vec[],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        self::assertThrowsContaining(
            'Font alias [display] is not defined in the font manifest. Available aliases: sans.',
            () ==> $this->vite()->fonts(vec['display']),
        );
    }

    public function testMalformedPreloadEntryMissingAliasThrowsException(
    ): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict['inline' => ''],
            'preloads' => vec[
                dict[
                    'family' => 'Inter',
                    'file' => 'assets/font.woff2',
                    'as' => 'font',
                ],
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        self::assertThrowsContaining(
            'preload entry [0] is missing the [alias] key',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testMalformedPreloadEntryMissingFileInBuildModeThrowsException(
    ): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict['inline' => ''],
            'preloads' => vec[
                dict['alias' => 'sans', 'family' => 'Inter', 'as' => 'font'],
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        self::assertThrowsContaining(
            'preload entry [0] for alias [sans] is missing the [file] key',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testMalformedPreloadEntryMissingUrlInHotModeThrowsException(
    ): void {
        $this->makeHotFile();
        $this->makeHotFontsManifest(dict[
            'version' => 1,
            'style' => dict['inline' => ''],
            'preloads' => vec[
                dict['alias' => 'sans', 'family' => 'Inter', 'as' => 'font'],
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        self::assertThrowsContaining(
            'preload entry [0] for alias [sans] is missing the [url] key',
            () ==> $this->vite()->fonts(),
        );
    }

    public function testMultiplePreloadsRenderedForMultipleWeights(): void {
        $this->makeFontsManifest(self::twoWeightsManifest());

        $result = $this->vite()->fonts()->toHtml();

        self::assertSame(2, \substr_count($result, '<link'));
        self::assertStringContainsString('inter-400.woff2', $result);
        self::assertStringContainsString('inter-700.woff2', $result);
    }

    public function testFontsRendersEachPreloadLinkOnItsOwnLine(): void {
        $this->makeFontsManifest(self::twoWeightsManifest());

        $result = $this->vite()->fonts()->toHtml();

        self::assertStringContainsString("/>\n<link", $result);
        self::assertStringNotContainsString('/><link', $result);
    }

    public function testFontsRendersStyleTagOnItsOwnLines(): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $result = $this->vite()->fonts()->toHtml();

        self::assertMatchesRegularExpression(
            '/<style>\n@font-face \{ font-family: \'Inter\'; \}\n<\/style>/',
            $result,
        );
    }

    public function testFontsPutsANewlineBetweenTheLastPreloadAndTheStyleBlock(
    ): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $result = $this->vite()->fonts()->toHtml();

        self::assertMatchesRegularExpression('/\/>\n<style>/', $result);
    }

    public function testFontsThrowsContractExceptionWhenStyleVariablesIsAString(
    ): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' => "@font-face { font-family: 'Inter'; }",
                ],
                'variables' => ":root {\n  --font-sans: \"Inter\";\n}",
            ],
            'preloads' => vec[],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        self::assertThrowsContaining(
            'keyed by alias',
            () ==> $this->vite()->fonts(vec['sans']),
        );
    }

    public function testFontsThrowsContractExceptionWhenStyleFamilyStylesIsAString(
    ): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => "@font-face { font-family: 'Inter'; }",
                'variables' => dict['sans' => '--font-sans: "Inter";'],
            ],
            'preloads' => vec[],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        self::assertThrowsContaining(
            'keyed by alias',
            () ==> $this->vite()->fonts(vec['sans']),
        );
    }

    public function testFontsDoesNotCheckVariablesShapeWhenNoAliasFilterIsGiven(
    ): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' => "@font-face { font-family: 'Inter'; }",
                ],
                'variables' => 'legacy-string-payload',
            ],
            'preloads' => vec[],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $result = $this->vite()->fonts()->toHtml();

        self::assertStringContainsString(
            "@font-face { font-family: 'Inter'; }",
            $result,
        );
    }

    public function testFontsOutputIsDeterministic(): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $vite = $this->vite();
        $first = $vite->fonts()->toHtml();

        $vite->flush();

        $second = $vite->fonts()->toHtml();

        self::assertSame($first, $second);
    }

    public function testFontsWithNoPreloadsStillRendersStyle(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict['inline' => "@font-face { font-family: 'Inter'; }"],
            'preloads' => vec[],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        $result = $this->vite()->fonts()->toHtml();

        self::assertStringNotContainsString('<link', $result);
        self::assertStringContainsString(
            "<style>\n@font-face { font-family: 'Inter'; }\n</style>",
            $result,
        );
    }

    public function testFontsWithNoStyleStillRendersPreloads(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        $result = $this->vite()->fonts()->toHtml();

        self::assertStringContainsString('<link', $result);
        self::assertStringNotContainsString('<style', $result);
    }

    public function testFlushIsSafeWhenFontsWasNeverAccessed(): void {
        $vite = $this->vite();

        $vite->flush();

        self::assertEmpty($vite->preloadedAssets());
    }

    public function testFontsFlushClearsPreloadedAssetsButPreservesConfiguration(
    ): void {
        $this->makeFontsManifest();
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: 'Inter'; }",
        );

        $vite = $this->vite();
        $vite->useFontsManifestFilename('fonts-manifest.json');
        $vite->fonts();

        self::assertNotEmpty($vite->preloadedAssets());

        $vite->flush();

        self::assertEmpty($vite->preloadedAssets());

        $result = $vite->fonts()->toHtml();
        self::assertStringContainsString('<link', $result);
    }

    public function testHotManifestPathDerivesFromHotFile(): void {
        $customHotDir = $this->public.'/custom-hot-dir';
        $this->files->ensureDirectoryExists($customHotDir);
        $this->files->put($customHotDir.'/hot', 'http://localhost:3000');

        $this->files->put(
            $customHotDir.'/fonts-manifest.dev.json',
            self::json(dict[
                'version' => 1,
                'style' => dict[
                    'inline' => "@font-face { font-family: 'Inter'; }",
                ],
                'preloads' => vec[],
                'families' => dict[
                    'sans' => self::family('Inter', '--font-sans'),
                ],
            ]),
        );

        $result = $this->vite()
            ->useHotFile($customHotDir.'/hot')
            ->fonts()
            ->toHtml();

        self::assertStringContainsString("font-family: 'Inter'", $result);
    }

    public function testHotManifestNotFoundWithCustomHotFileReturnsEmpty(
    ): void {
        $customHotDir = $this->public.'/custom-hot-dir';
        $this->files->ensureDirectoryExists($customHotDir);
        $this->files->put($customHotDir.'/hot', 'http://localhost:3000');

        $result = $this->vite()
            ->useHotFile($customHotDir.'/hot')
            ->fonts()
            ->toHtml();

        self::assertSame('', $result);
    }

    public function testFontsRendersUtilityClassInBuildMode(): void {
        $this->makeFontsManifest(self::utilityManifest());
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: \"Inter\"; }\n\n.font-sans { font-family: var(--font-sans); }",
        );

        $result = $this->vite()->fonts()->toHtml();

        self::assertStringContainsString('.font-sans', $result);
        self::assertStringContainsString(
            'font-family: var(--font-sans)',
            $result,
        );
    }

    public function testFontsRendersUtilityClassInHotMode(): void {
        $this->makeHotFile();
        $this->makeHotFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'inline' =>
                    "@font-face { font-family: \"Inter\"; }\n\n.font-sans {\n  font-family: var(--font-sans);\n}",
                'familyStyles' => dict[
                    'sans' =>
                        "@font-face { font-family: \"Inter\"; }\n\n.font-sans {\n  font-family: var(--font-sans);\n}",
                ],
                'variables' => dict['sans' => '--font-sans: "Inter";'],
            ],
            'preloads' => vec[
                dict[
                    'alias' => 'sans',
                    'family' => 'Inter',
                    'weight' => 400,
                    'style' => 'normal',
                    'url' =>
                        'http://localhost:3000/__laravel_vite_plugin__/fonts/inter.woff2',
                    'as' => 'font',
                    'type' => 'font/woff2',
                    'crossorigin' => 'anonymous',
                ],
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ]);

        $result = $this->vite()->fonts()->toHtml();

        self::assertStringContainsString('.font-sans', $result);
        self::assertStringContainsString(
            'font-family: var(--font-sans)',
            $result,
        );
    }

    public function testFontsFilteredByAliasIncludesUtilityClass(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' =>
                        "@font-face { font-family: \"Inter\"; }\n\n.font-sans {\n  font-family: var(--font-sans);\n}",
                    'heading' =>
                        "@font-face { font-family: \"Roboto\"; }\n\n.font-heading {\n  font-family: var(--font-heading);\n}",
                ],
                'variables' => dict[
                    'sans' => '--font-sans: "Inter";',
                    'heading' => '--font-heading: "Roboto";',
                ],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
                self::preload(
                    'heading',
                    'Roboto',
                    400,
                    'assets/roboto-400.woff2',
                ),
            ],
            'families' => dict[
                'sans' => self::family('Inter', '--font-sans'),
                'heading' => self::family('Roboto', '--font-heading'),
            ],
        ]);
        $this->makeFontsCssFile('build', 'assets/fonts-abc123.css', 'full-css');

        $result = $this->vite()->fonts(vec['sans'])->toHtml();

        self::assertStringContainsString('.font-sans', $result);
        self::assertStringNotContainsString('.font-heading', $result);
    }

    public function testFontsFiltersByMultipleAliases(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' => '@font-face { font-family: "Inter"; }',
                    'mono' => '@font-face { font-family: "JetBrains Mono"; }',
                    'heading' =>
                        '@font-face { font-family: "Playfair Display"; }',
                ],
                'variables' => dict[
                    'sans' => '--font-sans: "Inter";',
                    'mono' => '--font-mono: "JetBrains Mono";',
                    'heading' => '--font-heading: "Playfair Display";',
                ],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
                self::preload(
                    'mono',
                    'JetBrains Mono',
                    400,
                    'assets/jb-400.woff2',
                ),
                self::preload(
                    'heading',
                    'Playfair Display',
                    400,
                    'assets/playfair-400.woff2',
                ),
            ],
            'families' => dict[
                'sans' => self::family('Inter', '--font-sans'),
                'mono' => self::family('JetBrains Mono', '--font-mono'),
                'heading' => self::family('Playfair Display', '--font-heading'),
            ],
        ]);
        $this->makeFontsCssFile('build', 'assets/fonts-abc123.css', 'full-css');

        $result = $this->vite()->fonts(vec['sans', 'mono'])->toHtml();

        self::assertStringContainsString('inter-400.woff2', $result);
        self::assertStringContainsString('jb-400.woff2', $result);
        self::assertStringNotContainsString('playfair-400.woff2', $result);
        self::assertStringContainsString('font-family: "Inter"', $result);
        self::assertStringContainsString(
            'font-family: "JetBrains Mono"',
            $result,
        );
        self::assertStringNotContainsString('Playfair Display', $result);
        self::assertStringContainsString('--font-sans:', $result);
        self::assertStringContainsString('--font-mono:', $result);
        self::assertStringNotContainsString('--font-heading:', $result);
    }

    public function testFontsFiltersByAliasWithSingleLineVariables(): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' => '@font-face { font-family: "Inter"; }',
                    'mono' => '@font-face { font-family: "JetBrains Mono"; }',
                ],
                'variables' => dict[
                    'sans' => '--font-sans: "Inter", "Inter fallback";',
                    'mono' => '--font-mono: "JetBrains Mono";',
                ],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
                self::preload(
                    'mono',
                    'JetBrains Mono',
                    400,
                    'assets/jb-400.woff2',
                ),
            ],
            'families' => dict[
                'sans' => self::family('Inter', '--font-sans'),
                'mono' => self::family('JetBrains Mono', '--font-mono'),
            ],
        ]);
        $this->makeFontsCssFile('build', 'assets/fonts-abc123.css', 'full-css');

        $result = $this->vite()->fonts(vec['sans'])->toHtml();

        self::assertStringContainsString('--font-sans:', $result);
        self::assertStringNotContainsString('--font-mono:', $result);
    }

    public function testFontsDuplicateFamilyWithDifferentAliasesRenderIndependently(
    ): void {
        $this->makeFontsManifest(dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' =>
                        '@font-face { font-family: "Inter"; font-weight: 400; }',
                    'heading' =>
                        '@font-face { font-family: "Inter"; font-weight: 700; }',
                ],
                'variables' => dict[
                    'sans' => '--font-sans: "Inter";',
                    'heading' => '--font-heading: "Inter";',
                ],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
                self::preload(
                    'heading',
                    'Inter',
                    700,
                    'assets/inter-700.woff2',
                ),
            ],
            'families' => dict[
                'sans' => self::family('Inter', '--font-sans'),
                'heading' => self::family('Inter', '--font-heading'),
            ],
        ]);
        $this->makeFontsCssFile('build', 'assets/fonts-abc123.css', 'full-css');

        $result = $this->vite()->fonts(vec['sans'])->toHtml();

        self::assertStringContainsString('inter-400.woff2', $result);
        self::assertStringNotContainsString('inter-700.woff2', $result);
        self::assertStringContainsString('font-weight: 400', $result);
        self::assertStringNotContainsString('font-weight: 700', $result);
    }

    public function testFontsRendersUtilityClassWithCustomAlias(): void {
        $this->makeFontsManifest(self::utilityManifest());
        $this->makeFontsCssFile(
            'build',
            'assets/fonts-abc123.css',
            "@font-face { font-family: \"Inter\"; }\n\n.font-sans { font-family: var(--font-sans); }",
        );

        $result = $this->vite()->fonts()->toHtml();

        self::assertStringContainsString('.font-sans', $result);
        self::assertStringContainsString(
            'font-family: var(--font-sans)',
            $result,
        );
    }

    public function testFilterVariablesSignatureIsNonNullable(): void {
        $method = new \ReflectionMethod(ViteFonts::class, 'filterVariables');
        $aliasesParam = $method->getParameters()[1];

        self::assertSame('aliases', $aliasesParam->getName());
        self::assertFalse(
            $aliasesParam->allowsNull(),
            'filterVariables() must declare $aliases as a non-nullable array; the null branch was dead.',
        );
        self::assertSame('HH\\vec<HH\\string>', $aliasesParam->getTypeText());
    }

    public function testFilterVariablesEmitsOnlyRequestedAlias(): void {
        $result = self::filterVariables(
            dict[
                'sans' => '--font-sans: "Inter";',
                'mono' => '--font-mono: "JetBrains Mono";',
            ],
            vec['sans'],
        );

        self::assertStringContainsString('--font-sans:', $result);
        self::assertStringNotContainsString('--font-mono:', $result);
    }

    public function testFilterVariablesPreservesAliasOrder(): void {
        $result = self::filterVariables(
            dict[
                'sans' => '--font-sans: "Inter";',
                'mono' => '--font-mono: "JetBrains Mono";',
                'heading' => '--font-heading: "Playfair";',
            ],
            vec['heading', 'sans'],
        );

        $headingPos = Str\search($result, '--font-heading:');
        $sansPos = Str\search($result, '--font-sans:');

        self::assertNotNull($headingPos);
        self::assertNotNull($sansPos);
        self::assertLessThan($sansPos as nonnull, $headingPos as nonnull);
        self::assertStringNotContainsString('--font-mono:', $result);
    }

    public function testFilterVariablesSkipsUnknownAlias(): void {
        $result = self::filterVariables(
            dict['sans' => '--font-sans: "Inter";'],
            vec['sans', 'missing'],
        );

        self::assertStringContainsString('--font-sans:', $result);
        self::assertStringNotContainsString('missing', $result);
    }

    public function testFilterVariablesEmptyAliasListProducesNoBlock(): void {
        $result = self::filterVariables(
            dict['sans' => '--font-sans: "Inter";'],
            vec[],
        );

        self::assertSame('', $result);
    }

    // Laravel invokes the protected method through ReflectionMethod;
    // Hack deprecates reflective invocation, so the method is reached
    // through resolveStyleContent() with aliases and no family styles,
    // whose result is filterVariables()'s alone.
    private static function filterVariables(
        dict<string, string> $variables,
        vec<string> $aliases,
    ): string {
        return (new ViteFonts('/tmp'))->resolveStyleContent(
            dict['style' => dict['variables' => $variables]],
            $aliases,
            'build',
        );
    }

    private static function preload(
        string $alias,
        string $family,
        int $weight,
        string $file,
    ): dict<string, mixed> {
        return dict[
            'alias' => $alias,
            'family' => $family,
            'weight' => $weight,
            'style' => 'normal',
            'file' => $file,
            'as' => 'font',
            'type' => 'font/woff2',
            'crossorigin' => 'anonymous',
        ];
    }

    private static function family(
        string $family,
        string $variable,
    ): dict<string, string> {
        return dict['family' => $family, 'variable' => $variable];
    }

    private static function twoWeightsManifest(): dict<string, mixed> {
        return dict[
            'version' => 1,
            'style' => dict['inline' => ''],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
                self::preload('sans', 'Inter', 700, 'assets/inter-700.woff2'),
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ];
    }

    private static function utilityManifest(): dict<string, mixed> {
        return dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' =>
                        "@font-face { font-family: \"Inter\"; src: url('inter.woff2'); }\n\n.font-sans {\n  font-family: var(--font-sans);\n}",
                ],
                'variables' => dict['sans' => '--font-sans: "Inter";'],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ];
    }

    private static function defaultManifest(): dict<string, mixed> {
        return dict[
            'version' => 1,
            'style' => dict[
                'file' => 'assets/fonts-abc123.css',
                'familyStyles' => dict[
                    'sans' => "@font-face { font-family: 'Inter'; }",
                ],
                'variables' => dict['sans' => '--font-sans: "Inter";'],
            ],
            'preloads' => vec[
                self::preload('sans', 'Inter', 400, 'assets/inter-400.woff2'),
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ];
    }

    private static function defaultHotManifest(): dict<string, mixed> {
        return dict[
            'version' => 1,
            'style' => dict[
                'inline' =>
                    "@font-face { font-family: 'Inter'; src: url('http://localhost:3000/fonts/inter.woff2'); }",
                'familyStyles' => dict[
                    'sans' =>
                        "@font-face { font-family: 'Inter'; src: url('http://localhost:3000/fonts/inter.woff2'); }",
                ],
                'variables' => dict['sans' => '--font-sans: "Inter";'],
            ],
            'preloads' => vec[
                dict[
                    'alias' => 'sans',
                    'family' => 'Inter',
                    'weight' => 400,
                    'style' => 'normal',
                    'url' =>
                        'http://localhost:3000/__laravel_vite_plugin__/fonts/inter.woff2',
                    'as' => 'font',
                    'type' => 'font/woff2',
                    'crossorigin' => 'anonymous',
                ],
            ],
            'families' => dict['sans' => self::family('Inter', '--font-sans')],
        ];
    }

    private static function json(dict<string, mixed> $contents): string {
        return (string)\json_encode(
            $contents,
            \JSON_PRETTY_PRINT | \JSON_UNESCAPED_SLASHES,
        );
    }

    private function makeFontsManifest(
        ?dict<string, mixed> $contents = null,
        string $buildDir = 'build',
    ): void {
        $this->files->ensureDirectoryExists($this->public.'/'.$buildDir);
        $this->files->put(
            $this->public.'/'.$buildDir.'/fonts-manifest.json',
            self::json($contents ?? self::defaultManifest()),
        );
    }

    private function makeFontsCssFile(
        string $buildDir,
        string $file,
        string $content,
    ): void {
        $this->files
            ->ensureDirectoryExists($this->public.'/'.$buildDir.'/assets');
        $this->files->put($this->public.'/'.$buildDir.'/'.$file, $content);
    }

    private function makeHotFile(): void {
        $this->files->put($this->public.'/hot', 'http://localhost:3000');
    }

    private function makeHotFontsManifest(
        ?dict<string, mixed> $contents = null,
    ): void {
        $this->files->put(
            $this->public.'/fonts-manifest.dev.json',
            self::json($contents ?? self::defaultHotManifest()),
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_vite_fonts_test(): Awaitable<void> {
    await (new FoundationViteFontsTest())->run();
}
