namespace Hacklar\Test\Laravel\Integration\Foundation;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Hacklar\{MaintenanceModeEvent, MaintenanceModeEvents};
use type Illuminate\Foundation\Events\{
    MaintenanceModeDisabled,
    MaintenanceModeEnabled,
};
use type Illuminate\Foundation\FileBasedMaintenanceMode;
use type Illuminate\Foundation\Http\MaintenanceModeBypassCookie;
use type Illuminate\Foundation\Http\Middleware\PreventRequestsDuringMaintenance;
use type Illuminate\Http\{Request, Response};
use type HackCompat\Handler;

/**
 * Port of laravel/framework tests/Integration/Foundation/MaintenanceModeTest.php.
 *
 * The maintenance driver is a FileBasedMaintenanceMode over a temporary
 * framework directory, so the cases write the same "down" file. The
 * application runs its own PreventRequestsDuringMaintenance check around
 * every route (Laravel's default global middleware); routes also take the
 * middleware as a closure. The excluded-URL case configures the
 * application's excluded paths and passes the same list to the route
 * middleware's constructor, rather than binding a subclass. Maintenance events go through the
 * typed MaintenanceModeEvents dispatcher, which the test listens on in
 * place of Event::fake(). The application's Hacklar\Clock stands in for
 * Carbon::setTestNow, and the bypass cookie's validity takes the time to
 * check against. Commands run through artisan('down'/'up').
 *
 * Left out: testCacheMaintenanceModeAllowsRequestWhenDeactivatedWhileReadingPayload
 * (a cache double whose has() answers change between calls; the driver
 * reads the payload once), testPrerenderedMaintenanceFileAllowsJsonRequestsToReachFramework
 * (no maintenance.php prerender stub: the PHP front controller include is
 * not ported). The rows of testMaintenanceModeRetryCanAcceptDatetime run
 * in one case, against a frozen clock in UTC.
 */
final class MaintenanceModeTest extends ApplicationTestCase {
    private string $directory = '';

    <<__Override>>
    protected function setUp(): void {
        $this->directory = \sys_get_temp_dir().
            '/laravel-maintenance-'.
            \bin2hex(\random_bytes(6));
        \mkdir($this->directory, 0777, true);
        $this->app()
            ->configureMaintenanceMode(
                new FileBasedMaintenanceMode($this->directory),
                vec[],
            );
    }

    <<__Override>>
    protected function tearDown(): void {
        if (\is_file($this->directory.'/down'))
            \unlink($this->directory.'/down');
        if (\is_dir($this->directory)) \rmdir($this->directory);
        PreventRequestsDuringMaintenance::flushState();
    }

    private function down(dict<string, mixed> $payload): void {
        \file_put_contents($this->directory.'/down', \json_encode($payload));
    }

    private function downData(): dict<string, mixed> {
        return \json_decode(
            \file_get_contents($this->directory.'/down') as string,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as dict<_, _>
            |> \HH\Lib\Dict\map_keys($$, $k ==> (string)$k);
    }

    private function route(
        string $uri,
        ?PreventRequestsDuringMaintenance $middleware = null,
    ): void {
        $middleware ??= new PreventRequestsDuringMaintenance($this->app());
        $this->app()
            ->router()
            ->get($uri, async $_ ==> new Response('Hello World'))
            ->middleware(vec[
                (Request $request, Handler $next) ==>
                    $middleware->handle($request, $next),
            ]);
    }

    public async function testBasicMaintenanceModeResponse(): Awaitable<void> {
        $this->down(dict['retry' => 60, 'refresh' => 60]);
        $this->route('/foo');

        $response = await $this->get('/foo');

        $response->assertStatus(503);
        $response->assertHeader('Retry-After', '60');
        $response->assertHeader('Refresh', '60');
    }

    public async function testMaintenanceModeCanHaveCustomStatus(
    ): Awaitable<void> {
        $this->down(dict['retry' => 60, 'status' => 200]);
        $this->route('/foo');

        $response = await $this->get('/foo');

        $response->assertStatus(200);
        $response->assertHeader('Retry-After', '60');
    }

    public async function testMaintenanceModeCanHaveCustomTemplate(
    ): Awaitable<void> {
        $this->down(dict['retry' => 60, 'template' => 'Rendered Content']);
        $this->route('/foo');

        $response = await $this->get('/foo');

        $response->assertStatus(503);
        $response->assertHeader('Retry-After', '60');
        self::assertSame('Rendered Content', $response->getContent());
    }

    public async function testMaintenanceModeDoesNotUseCustomTemplateForJsonRequests(
    ): Awaitable<void> {
        $this->down(dict['retry' => 60, 'template' => 'Rendered Content']);
        $this->route('/foo');

        $response = await $this->getJson('/foo');

        $response->assertStatus(503);
        $response->assertHeader('Retry-After', '60');
        $response->assertJson(dict['message' => 'Service Unavailable']);
    }

    public async function testMaintenanceModeDoesNotRedirectJsonRequests(
    ): Awaitable<void> {
        $this->down(dict['redirect' => '/maintenance']);
        $this->route('/foo');

        $response = await $this->getJson('/foo');

        $response->assertStatus(503);
        $response->assertJson(dict['message' => 'Service Unavailable']);
    }

    public async function testMaintenanceModeCanRedirectWithBypassCookie(
    ): Awaitable<void> {
        $this->down(dict[
            'retry' => 60,
            'secret' => 'foo',
            'template' => 'Rendered Content',
        ]);
        $this->route('/foo');

        $response = await $this->get('/foo');

        $response->assertStatus(302);
        $response->assertCookie('laravel_maintenance');
    }

    public async function testMaintenanceModeCanBeBypassedWithValidCookie(
    ): Awaitable<void> {
        $this->down(dict['retry' => 60, 'secret' => 'foo']);

        $cookie = MaintenanceModeBypassCookie::create('foo');

        $this->route('/test');

        $response = await $this->withUnencryptedCookies(
            dict['laravel_maintenance' => (string)$cookie->getValue()],
        )
            ->get('/test');

        $response->assertStatus(200);
        self::assertSame('Hello World', $response->getContent());
    }

    public async function testMaintenanceModeCanBeBypassedOnExcludedUrls(
    ): Awaitable<void> {
        $this->app()
            ->configureMaintenanceMode(
                new FileBasedMaintenanceMode($this->directory),
                vec['/test'],
            );
        $this->down(dict['retry' => 60]);
        $this->route(
            '/test',
            new PreventRequestsDuringMaintenance($this->app(), vec['/test']),
        );

        $response = await $this->get('/test');

        $response->assertStatus(200);
        self::assertSame('Hello World', $response->getContent());
    }

    public async function testMaintenanceModeCantBeBypassedWithInvalidCookie(
    ): Awaitable<void> {
        $this->down(dict['retry' => 60, 'secret' => 'foo']);

        $cookie = MaintenanceModeBypassCookie::create('test-key');

        $this->route('/test');

        $response = await $this->withUnencryptedCookies(
            dict['laravel_maintenance' => (string)$cookie->getValue()],
        )
            ->get('/test');

        $response->assertStatus(503);
    }

    public function testCanCreateBypassCookies(): void {
        $cookie = MaintenanceModeBypassCookie::create('test-key');

        self::assertSame('laravel_maintenance', $cookie->getName());

        self::assertTrue(
            MaintenanceModeBypassCookie::isValid(
                (string)$cookie->getValue(),
                'test-key',
            ),
        );
        self::assertFalse(
            MaintenanceModeBypassCookie::isValid(
                (string)$cookie->getValue(),
                'wrong-key',
            ),
        );

        // Six months on.
        self::assertFalse(MaintenanceModeBypassCookie::isValid(
            (string)$cookie->getValue(),
            'test-key',
            \time() + 183 * 86400,
        ));
    }

    public function testBypassCookieWithMalformedMacIsInvalid(): void {
        foreach (
            vec[
                dict['expires_at' => 9999999999, 'mac' => vec[]],
                dict['expires_at' => 9999999999, 'mac' => vec['nested']],
                dict['expires_at' => 9999999999],
            ] as $payload
        ) {
            $cookie = \base64_encode(\json_encode($payload) as string);

            self::assertFalse(
                MaintenanceModeBypassCookie::isValid($cookie, 'test-key'),
            );
        }
    }

    private function recordEvents(): \HH\Lib\Ref<vec<MaintenanceModeEvent>> {
        $events = new \HH\Lib\Ref(vec[]);
        $this->app()
            ->get<MaintenanceModeEvents>()
            ->dispatcher
            ->listen(async (MaintenanceModeEvent $event) ==> {
                $events->value[] = $event;
            });
        return $events;
    }

    public async function testDispatchEventWhenMaintenanceModeIsEnabled(
    ): Awaitable<void> {
        $events = $this->recordEvents();

        self::assertCount(0, $events->value);
        await $this->artisan('down')->run();
        self::assertCount(1, $events->value);
        self::assertInstanceOf(
            MaintenanceModeEnabled::class,
            $events->value[0],
        );
    }

    public async function testDispatchEventWhenMaintenanceModeIsDisabled(
    ): Awaitable<void> {
        $this->down(dict['retry' => 60, 'refresh' => 60]);

        $events = $this->recordEvents();

        self::assertCount(0, $events->value);
        await $this->artisan('up')->run();
        self::assertCount(1, $events->value);
        self::assertInstanceOf(
            MaintenanceModeDisabled::class,
            $events->value[0],
        );
    }

    public async function testMaintenanceModeRetryCanAcceptDatetime(
    ): Awaitable<void> {
        // 2023-01-01 00:00:00 UTC.
        $this->travelTo(new \DateTimeImmutable('@1672531200'));
        $timezone = \date_default_timezone_get();
        \date_default_timezone_set('UTC');
        try {
            foreach (
                dict[
                    '2023-01-08 00:00:00' => 'Sun, 08 Jan 2023 00:00:00 GMT',
                    'tomorrow 14:00' => 'Mon, 02 Jan 2023 14:00:00 GMT',
                    '+2 hours' => 'Sun, 01 Jan 2023 02:00:00 GMT',
                ] as $datetime => $expected
            ) {
                await $this->artisan('down', vec['--retry='.$datetime])->run();

                self::assertSame($expected, $this->downData()['retry'] ?? null);
            }
        } finally {
            \date_default_timezone_set($timezone);
        }
    }

    public async function testMaintenanceModeRetryDatetimeIsConvertedToGmt(
    ): Awaitable<void> {
        $timezone = \date_default_timezone_get();

        \date_default_timezone_set('Europe/Berlin');

        try {
            await $this->artisan('down', vec['--retry=2026-12-31 15:30:00'])
                ->run();

            self::assertSame(
                'Thu, 31 Dec 2026 14:30:00 GMT',
                $this->downData()['retry'] ?? null,
            );

            await $this
                ->artisan('down', vec['--retry=2026-12-31T15:30:00+02:00'])
                ->run();

            self::assertSame(
                'Thu, 31 Dec 2026 13:30:00 GMT',
                $this->downData()['retry'] ?? null,
            );
        } finally {
            \date_default_timezone_set($timezone);
        }
    }

    public async function testMaintenanceModeRetryWithHttpDateHeader(
    ): Awaitable<void> {
        $expectedHeader =
            \gmdate('D, d M Y H:i:s \\G\\M\\T', \time() + 7 * 86400) as string;

        $this->down(dict['retry' => $expectedHeader]);
        $this->route('/foo');

        $response = await $this->get('/foo');

        $response->assertStatus(503);
        $response->assertHeader('Retry-After', $expectedHeader);
    }

    public async function testMaintenanceModeRetryWithInvalidDatetimeReturnsNull(
    ): Awaitable<void> {
        await $this->artisan('down', vec['--retry=not-a-valid-date'])->run();

        self::assertNull($this->downData()['retry'] ?? null);
    }

    public async function testMaintenanceModeRetryWithAtTimestampNotation(
    ): Awaitable<void> {
        $futureTimestamp = \time() + 3600;

        await $this->artisan('down', vec['--retry=@'.$futureTimestamp])->run();

        self::assertSame(
            \gmdate('D, d M Y H:i:s \\G\\M\\T', $futureTimestamp),
            $this->downData()['retry'] ?? null,
        );
    }

    public async function testMaintenanceModeCanBeRefreshedWithNewOptions(
    ): Awaitable<void> {
        await $this->artisan('down', vec['--retry=60'])
            ->expectsOutputToContain('Application is now in maintenance mode.')
            ->run();

        self::assertSame(60, $this->downData()['retry'] ?? null);

        await $this->artisan('down', vec['--retry=120'])
            ->expectsOutputToContain('Maintenance mode options updated.')
            ->run();

        self::assertSame(120, $this->downData()['retry'] ?? null);
    }

    public async function testMaintenanceModeRespectsBootstrapConfiguredExcludedPaths(
    ): Awaitable<void> {
        PreventRequestsDuringMaintenance::except(vec['/api/*', '/webhooks/*']);
        await $this->artisan('down')->run();

        self::assertEquals(
            vec['/api/*', '/webhooks/*'],
            $this->downData()['except'] ?? null,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_maintenance_mode_test(
): Awaitable<void> {
    await (new MaintenanceModeTest())->run();
}
