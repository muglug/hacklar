namespace Hacklar\Testing;

use namespace HH\Lib\{C, Dict, Str};
use type Illuminate\Contracts\Http\Kernel;
use namespace Hacklar;
// Each instance owns its migrated in-memory database and application container.
final class Client {
    private dict<string, string> $cookies = dict[];
    private dict<string, string> $headers = dict[];
    private function __construct(
        public \Illuminate\Database\Connection $db,
        private \Illuminate\Foundation\Application $app,
    ) {}

    public static async function create(
        vec<\HackCompat\Migration> $migrations,
        (function(
            \Illuminate\Database\Connection,
        ): \Illuminate\Foundation\Application) $build,
    ): Awaitable<\Hacklar\Testing\Client> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        try {
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                $migrations,
            );
            return new \Hacklar\Testing\Client($db, $build($db));
        } catch (\Throwable $error) {
            await $db->close();
            throw $error;
        }
    }

    public async function actingAs(
        \Hacklar\BrowserAuth $auth,
        string $identity,
    ): Awaitable<void> {
        $login = await $auth->login(
            new \Illuminate\Http\Request(
                'POST',
                '/',
                '',
                dict[],
                $this->cookies,
            ),
            $identity,
        );
        $this->captureCookie($login);
        $body = self::jsonObject($login);
        $this->headers['x-csrf-token'] = ($body['csrf'] ?? null) as string;
    }

    public function fakeQueue(
        ?keyset<string> $only = null,
        keyset<string> $except = keyset[],
    ): \Illuminate\Support\Testing\Fakes\QueueFake {
        return new \Illuminate\Support\Testing\Fakes\QueueFake(
            $this->app->service<\Hacklar\JobQueue>(),
            $only,
            $except,
        );
    }

    public function fakeMailer(): \Illuminate\Support\Testing\Fakes\MailFake {
        // Laravel's Mail::fake() swaps the mail manager for the fake; here
        // the fake replaces the mail factory binding.
        $mailer = new \Illuminate\Support\Testing\Fakes\MailFake();
        $this->app
            ->withServices(
                $services ==> $services
                    ->instance<\Illuminate\Contracts\Mail\Factory>($mailer),
            );
        return $mailer;
    }

    public static function jsonObject(
        \Illuminate\Http\Response $response,
    ): dict<arraykey, mixed> {
        $body = \json_decode($response->body, true, 512, \JSON_FB_HACK_ARRAYS);
        invariant($body is dict<_, _>, 'Expected a JSON response object');
        return $body;
    }

    private function captureCookie(\Illuminate\Http\Response $response): void {
        $cookie = $response->headers['Set-Cookie'] ?? null;
        if ($cookie is nonnull) $this->rememberCookie($cookie);
        foreach ($response->additionalCookies as $value)
            $this->rememberCookie($value);
    }
    private function rememberCookie(string $cookie): void {
        $pair = Str\split(Str\split($cookie, ';', 2)[0], '=', 2);
        if (C\count($pair) !== 2) return;
        if ($pair[1] === '') unset($this->cookies[$pair[0]]);
        else $this->cookies[$pair[0]] = $pair[1];
    }

    public async function request(
        string $method,
        string $path,
        dict<arraykey, mixed> $json = dict[],
        dict<string, string> $withHeaders = dict[],
    ): Awaitable<\Illuminate\Http\Response> {
        $headers = $this->headers;
        $headers['content-type'] = 'application/json';
        $headers['accept'] = 'application/json';
        foreach ($withHeaders as $key => $value)
            $headers[Str\lowercase($key)] = $value;
        $parts = Str\split($path, '?', 2);
        $query = dict[];
        foreach (Str\split($parts[1] ?? '', '&') as $item) {
            if ($item === '') continue;
            $kv = Str\split($item, '=', 2);
            $query[\urldecode($kv[0])] = \urldecode($kv[1] ?? '');
        }
        $request = new \Illuminate\Http\Request(
            $method,
            $parts[0],
            \json_encode($json) as string,
            $headers,
            $this->cookies,
            $query,
            '',
            dict[],
            $parts[1] ?? '',
        );
        $kernel = $this->app->service<Kernel>();
        $response = await $kernel->handle($request);
        await $kernel->terminate($request, $response);
        $this->captureCookie($response);
        return $response;
    }

    public async function inertia(
        string $path,
        dict<string, string> $headers = dict[],
    ): Awaitable<\Laravel\Inertia\Testing\InertiaPage> {
        $headers = Dict\merge(dict['accept' => 'text/html'], $headers);
        $response = await $this->request('GET', $path, dict[], $headers);
        return new \Laravel\Inertia\Testing\InertiaPage(
            $this,
            $path,
            $response,
            $headers,
        );
    }

    public async function assertDatabaseHas(
        string $table,
        dict<string, \HackCompat\Scalar> $fields,
    ): Awaitable<void> {
        invariant(!C\is_empty($fields), 'Expected at least one field to match');
        $where = vec[];
        foreach ($fields as $name => $value)
            $where[] =
                \Hacklar\Sql::compare($name, \Hacklar\Comparison::EQ, $value);
        $result = await $this->db->execute(
            \Hacklar\Sql::raw('SELECT 1 AS present FROM ')
                ->then(\Hacklar\Sql::identifier($table))
                ->then(\Hacklar\Sql::raw(' WHERE '))
                ->then(\Hacklar\Sql::allOf($where))
                ->then(\Hacklar\Sql::raw(' LIMIT 1')),
        );
        invariant(
            !C\is_empty($result['rows']),
            'Expected a matching row in %s',
            $table,
        );
    }
}
