namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Console\DocsCommand;
use type Illuminate\Support\Facades\{Facade, Http};

/**
 * Port of laravel/framework tests/Foundation/FoundationDocsCommandTest.php.
 *
 * Hack differences:
 * - Laravel registers the configured command on the console kernel,
 *   replacing the built-in one; this console refuses a second command of
 *   the same name, so createApplication() binds a console holding only the
 *   test's DocsCommand. Tests that reconfigure the command change that
 *   instance, where Laravel registers a new one.
 * - The application binds the HTTP client factory and setUp() points the
 *   facades at it, as Laravel's bootstrapped test application does.
 * - There is no cache configuration: the command uses an array store when
 *   the container has no cache repository, as WithConfig('cache.default',
 *   'array') arranges in Laravel.
 * - A pending command runs when its run() is awaited, and options are long
 *   only ('--no-interaction' for -n).
 * - testItCanProvidePageToVisit passes the page as one parameter, where
 *   Laravel's input parser reads 'eloquent\ collections' as one argument.
 * - testItCanPerformSearchAgainstLaravelDotCom sets the command's process
 *   arguments with setProcessArguments(), where Laravel sets
 *   $_SERVER['argv'].
 * - testCanGetHelpWithoutInstantiatingDependencies builds the command with
 *   the application its constructor requires, and asserts the help text
 *   (Laravel's stringContains() call asserts nothing).
 *
 * Left out (HHVM cannot load the PHP strategy files that the
 * ARTISAN_DOCS_ASK_STRATEGY and ARTISAN_DOCS_OPEN_STRATEGY environment
 * variables name, so DocsCommand does not support them):
 * - testItCanUseCustomAskStrategy,
 *   testItFallsbackToAutocompleteWhenAskStrategyContainsBadSyntax,
 *   testItFallsbackToAutocompleteWithBadAskStrategyReturnValue,
 *   testItCatchesAndHandlesProcessInterruptExceptionsInAskStrategies,
 *   testItBubblesUpAskStrategyExceptions,
 *   testItBubblesUpNonProcessInterruptExceptionsInAskStrategies.
 * - testItCanSpecifyCustomOpenCommandsViaEnvVariables,
 *   testItHandlesBadSyntaxInOpeners, testItHandlesBadReturnTypesInOpeners.
 */
final class FoundationDocsCommandTest extends ApplicationTestCase {
    // The URL opened by the command.
    private ?string $openedUrl = null;

    // The command registered to the console.
    private ?DocsCommand $command = null;

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->container()->singleton<\Illuminate\Http\Client\Factory>(
            $_ ==> new \Illuminate\Http\Client\Factory(),
        );
        $command = $this->command($app);
        $app->container()->singleton<Artisan>($_ ==> {
            $console = new Artisan();
            $command->register($console);
            return $console;
        });
        return $app;
    }

    <<__Override>>
    protected function setUp(): void {
        $this->openedUrl = null;
        Facade::setFacadeApplication($this->app()->container());
        Http::preventStrayRequests();
        Http::fake(dict[
            'https://laravel.com/docs/8.x/index.json' => Http::response(
                (string)\file_get_contents(__DIR__.'/Fixtures/docs.json'),
            ),
        ]);
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
    }

    public async function testItCanOpenTheLaravelDocumentation(
    ): Awaitable<void> {
        await $this->artisan('docs')
            ->expectsQuestion('Which page would you like to open?', '')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/installation',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/installation',
            $this->openedUrl,
        );
    }

    public async function testItCanSpecifyAutocompleteInOriginalCasing(
    ): Awaitable<void> {
        await $this->artisan('docs')
            ->expectsQuestion(
                'Which page would you like to open?',
                'Laravel Dusk',
            )
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/dusk',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame('https://laravel.com/docs/8.x/dusk', $this->openedUrl);
    }

    public async function testItCanSpecifyAutocompleteInLowerCasing(
    ): Awaitable<void> {
        await $this->artisan('docs')
            ->expectsQuestion(
                'Which page would you like to open?',
                'laravel dusk',
            )
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/dusk',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame('https://laravel.com/docs/8.x/dusk', $this->openedUrl);
    }

    public async function testItMatchesSectionsThatStartWithInput(
    ): Awaitable<void> {
        await $this->artisan('docs el-col uni')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/eloquent-collections#method-unique',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/eloquent-collections#method-unique',
            $this->openedUrl,
        );
    }

    public async function testItMatchesSectionsWithFuzzyMatching(
    ): Awaitable<void> {
        await $this->artisan('docs el-col qery')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/eloquent-collections#method-toquery',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/eloquent-collections#method-toquery',
            $this->openedUrl,
        );
    }

    public async function testItCanProvidePageToVisit(): Awaitable<void> {
        await $this->artisan('docs', vec['eloquent collections'])
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/eloquent-collections',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/eloquent-collections',
            $this->openedUrl,
        );
    }

    public async function testItCanUseHyphensInsteadOfEscapingSpaces(
    ): Awaitable<void> {
        await $this->artisan('docs eloquent-collections')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/eloquent-collections',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/eloquent-collections',
            $this->openedUrl,
        );
    }

    public async function testItHasMinimumScoreToMatch(): Awaitable<void> {
        await $this->artisan('docs zag')
            ->expectsOutputToContain(
                'Unable to determine the page you are trying to visit.',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame('https://laravel.com/docs/8.x', $this->openedUrl);
    }

    public async function testItMinimumScoreAccountsForInputLength(
    ): Awaitable<void> {
        await $this->artisan('docs z')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/localization',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/localization',
            $this->openedUrl,
        );
    }

    public async function testItCanGuessTheRequestedPageWhenItIsTheStartOfAPageTitle(
    ): Awaitable<void> {
        await $this->artisan('docs elo')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/eloquent',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/eloquent',
            $this->openedUrl,
        );
    }

    public async function testItCanGuessTheRequestedPageWhenItIsContainedSomewhereInThePageTitle(
    ): Awaitable<void> {
        await $this->artisan('docs quent')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/eloquent',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/eloquent',
            $this->openedUrl,
        );
    }

    public async function testItCanGuessTheWithTopAndTailMatching(
    ): Awaitable<void> {
        await $this->artisan('docs elo-col')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/eloquent-collections',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/eloquent-collections',
            $this->openedUrl,
        );
    }

    public async function testItCanPerformSearchAgainstLaravelDotCom(
    ): Awaitable<void> {
        ($this->command as nonnull)->setProcessArguments(Str\split(
            'artisan docs -- here is my search term for the laravel website',
            ' ',
        ));

        await $this
            ->artisan('docs -- here is my search term for the laravel website')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x?q=here%20is%20my%20search%20term%20for%20the%20laravel%20website',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x?q=here%20is%20my%20search%20term%20for%20the%20laravel%20website',
            $this->openedUrl,
        );
    }

    public async function testUnknownSystemNotifiedToOpenManually(
    ): Awaitable<void> {
        ($this->command as nonnull)
            ->setUrlOpener(null)
            ->setSystemOsFamily('Laravel OS');

        await $this->artisan('docs validation')
            ->expectsOutputToContain(
                'Unable to open the URL on your system. You will need to open it yourself or create a custom opener for your system.',
            )
            ->assertSuccessful()
            ->run();
    }

    public async function testGuessedMatchesThatDirectlyContainTheGivenStringRankHigherThanArbitraryMatches(
    ): Awaitable<void> {
        await $this->artisan('docs ora')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/filesystem',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/filesystem',
            $this->openedUrl,
        );
    }

    public async function testItHandlesPoorSpelling(): Awaitable<void> {
        await $this->artisan('docs vewis')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x/views',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame(
            'https://laravel.com/docs/8.x/views',
            $this->openedUrl,
        );
    }

    public async function testItHandlesNoInteractionOption(): Awaitable<void> {
        await $this->artisan('docs --no-interaction')
            ->expectsOutputToContain(
                'Opening the docs to: https://laravel.com/docs/8.x',
            )
            ->assertSuccessful()
            ->run();

        self::assertSame('https://laravel.com/docs/8.x', $this->openedUrl);
    }

    public function testCanGetHelpWithoutInstantiatingDependencies(): void {
        $help = (new DocsCommand($this->app()))->getHelp();

        self::assertStringContainsString('php artisan docs', $help);
    }

    private function command(Application $app): DocsCommand {
        $command = (new DocsCommand($app))
            ->setVersion('8.30.12')
            ->setUrlOpener(async ($url) ==> {
                $this->openedUrl = $url;
            });
        $this->command = $command;
        return $command;
    }
}

<<__EntryPoint>>
async function laravel_foundation_docs_command_test(): Awaitable<void> {
    await (new FoundationDocsCommandTest())->run();
}
