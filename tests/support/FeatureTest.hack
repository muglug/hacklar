namespace Hacklar\Test\Support;

use namespace HH\Lib\{C, Str};
use type Illuminate\Database\Connection;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Testing\TestResponse;

/**
 * An application test case for the feature scripts under tests/, which
 * are entry points rather than TestCase subclasses. create() migrates a
 * private in-memory SQLite database, builds the application over it and
 * sets up the test environment; close() tears it down. Requests go
 * through Illuminate\Foundation\Testing\TestCase's MakesHttpRequests.
 *
 * Like a browser, the case keeps the cookies each response sets and sends
 * them, with credentials, on later requests; loginAs() starts a browser
 * session and sends its CSRF token. fakeQueue() and fakeMailer() stand in
 * for Laravel's Queue::fake() and Mail::fake().
 */
final class FeatureTest extends \Illuminate\Foundation\Testing\TestCase {
    private function __construct(
        public Connection $db,
        private (function(Connection): Application) $build,
    ) {}

    public static async function create(
        vec<\HackCompat\Migration> $migrations,
        (function(Connection): Application) $build,
    ): Awaitable<FeatureTest> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        try {
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                $migrations,
            );
            $test = new FeatureTest($db, $build);
            $test->withCredentials();
            await $test->setUpTheTestEnvironment();
            return $test;
        } catch (\Throwable $error) {
            await $db->close();
            throw $error;
        }
    }

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        return ($this->build)($this->db);
    }

    // Feature scripts run without an APP_KEY, which the example
    // application's URL generator requires, so relative URIs are sent to
    // localhost as given.
    <<__Override>>
    protected function prepareUrlForRequest(
        \Illuminate\Foundation\Testing\Concerns\RequestUri $uri,
    ): string {
        $uri = $uri is string ? $uri : $uri->__toString();
        if (
            Str\starts_with($uri, 'http://') ||
            Str\starts_with($uri, 'https://')
        )
            return $uri;
        return 'http://localhost/'.Str\strip_prefix($uri, '/');
    }

    // Destroy the application and close the database.
    public async function close(): Awaitable<void> {
        try {
            await $this->tearDownTheTestEnvironment();
        } finally {
            await $this->db->close();
        }
    }

    // Log in as the given identity and send its session and CSRF token.
    public async function loginAs(
        \Hacklar\BrowserAuth $auth,
        string $identity,
    ): Awaitable<void> {
        $login = await $auth->login(
            new Request('POST', '/', '', dict[], $this->defaultCookies),
            $identity,
        );
        $this->rememberCookies($login);
        $body = (new TestResponse($login))->json();
        invariant($body is dict<_, _>, 'Expected a JSON login reply');
        $this->withHeader('x-csrf-token', ($body['csrf'] ?? null) as string);
    }

    // Laravel's Queue::fake(): capture the application's dispatches.
    public function fakeQueue(
        ?keyset<string> $only = null,
        keyset<string> $except = keyset[],
    ): \Illuminate\Support\Testing\Fakes\QueueFake {
        return new \Illuminate\Support\Testing\Fakes\QueueFake(
            $this->app->get<\Hacklar\JobQueue>(),
            $only,
            $except,
        );
    }

    // Laravel's Mail::fake(): the fake replaces the mail factory binding.
    public function fakeMailer(): \Illuminate\Support\Testing\Fakes\MailFake {
        $mailer = new \Illuminate\Support\Testing\Fakes\MailFake();
        $this->app
            ->withServices(
                $services ==> $services
                    ->instance<\Illuminate\Contracts\Mail\Factory>($mailer),
            );
        return $mailer;
    }

    // Visit an Inertia page as a browser would.
    public async function inertia(
        string $path,
        dict<string, string> $headers = dict[],
    ): Awaitable<\Laravel\Inertia\Testing\InertiaPage> {
        $headers = \HH\Lib\Dict\merge(dict['accept' => 'text/html'], $headers);
        $response = await $this->json('GET', $path, dict[], $headers);
        return new \Laravel\Inertia\Testing\InertiaPage(
            $this,
            $path,
            $response,
            $headers,
        );
    }

    <<__Override>>
    public async function assertDatabaseHas(
        string $table,
        dict<string, \HackCompat\Scalar> $data = dict[],
        ?string $connection = null,
    ): Awaitable<this> {
        return await parent::assertDatabaseHas($table, $data, $connection);
    }

    <<__Override>>
    protected function createTestResponse(
        Response $response,
        ?Request $request,
    ): TestResponse {
        $this->rememberCookies($response);
        return parent::createTestResponse($response, $request);
    }

    private function rememberCookies(Response $response): void {
        $lines = $response->additionalCookies;
        $cookie = $response->headers['Set-Cookie'] ?? null;
        if ($cookie is nonnull) $lines[] = $cookie;
        foreach ($lines as $line) {
            $pair = Str\split(Str\split($line, ';', 2)[0], '=', 2);
            if (C\count($pair) !== 2) continue;
            if ($pair[1] === '') unset($this->defaultCookies[$pair[0]]);
            else $this->defaultCookies[$pair[0]] = $pair[1];
        }
    }
}
