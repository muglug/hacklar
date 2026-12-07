namespace Hacklar\Test;

use namespace HH\Lib\{OS, Str};
use type Illuminate\Contracts\Http\Kernel;
use type Illuminate\Foundation\{
    Application,
    ArrayMaintenanceMode,
    FileBasedMaintenanceMode,
};
use type Illuminate\Foundation\Http\MaintenanceModeBypassCookie;
use type Illuminate\Http\{Request, Response};

function maintenance_cookie_value(string $header): string {
    $pair = Str\split($header, ';', 2)[0];
    return \rawurldecode(Str\split($pair, '=', 2)[1]);
}

async function maintenance_file_state(string $directory): Awaitable<void> {
    $first = new FileBasedMaintenanceMode($directory);
    $second = new FileBasedMaintenanceMode($directory);
    $payload = shape('retry' => 60, 'refresh' => '5', 'secret' => null);
    $active = await $second->active();
    $loaded = await $second->data();
    invariant(!$active && $loaded is null, 'Initial state');
    await $first->activate($payload);
    $active = await $second->active();
    $loaded = await $second->data();
    invariant(
        $active && $loaded === $payload,
        'A separate driver reads the same typed maintenance marker',
    );
    await $second->activate(shape());
    $active = await $first->active();
    $loaded = await $first->data();
    invariant(
        $active && $loaded === shape(),
        'Activation with empty options still blocks requests',
    );
    await $second->deactivate();
    await $second->deactivate();
    $active = await $first->active();
    $loaded = await $first->data();
    invariant(!$active && $loaded is null, 'Up is idempotent');
}

async function maintenance_array_state(): Awaitable<void> {
    $mode = new ArrayMaintenanceMode();
    $first = Application::configure()->withMaintenanceMode($mode)->create();
    $other = Application::configure()->create();
    await $mode->activate(shape());
    $active = await $first->isDownForMaintenance();
    $otherActive = await $other->isDownForMaintenance();
    invariant(
        $active && !$otherActive,
        'In-memory maintenance is application-local',
    );
    await $mode->deactivate();
    invariant(
        !await $first->isDownForMaintenance(),
        'Clearing in-memory maintenance',
    );
}

async function maintenance_requests(string $directory): Awaitable<void> {
    $driver = new FileBasedMaintenanceMode($directory);
    $app = Application::configure($directory)
        ->withMaintenanceMode($driver, vec['assets/*'])
        ->withRouting(
            ($router, $_services) ==> {
                foreach (
                    vec['/', '/assets/ping', '/status/ping', '/offline'] as
                        $route
                )
                    $router->get(
                        $route,
                        async $_ ==> new Response(200, 'live'),
                    );
            },
            shape('health' => '/health'),
        )
        ->create();
    $other = Application::configure($directory)->create();
    $kernel = $app->service<Kernel>();
    // The pinned Laravel down command stores all seven options in this JSON file.
    \file_put_contents(
        $directory.'/down',
        '{"except":["status/*"],"redirect":"/offline",'.
        '"retry":"Sun, 06 Dec 2026 23:00:00 GMT","refresh":"10",'.
        '"secret":"staff-only","status":429,"template":"<h1>Maintenance</h1>"}',
    );
    $active = await $app->isDownForMaintenance();
    $otherActive = await $other->isDownForMaintenance();
    invariant(
        $active && !$otherActive,
        'Maintenance state belongs to the application',
    );
    $redirect = await $kernel->handle(new Request('GET', '/'));
    $html = await $kernel->handle(new Request('GET', '/offline'));
    $json = await $kernel->handle(
        new Request('GET', '/', '', dict['accept' => 'application/json']),
    );
    invariant(
        $redirect->status === 302 &&
            ($redirect->headers['Location'] ?? null) === '/offline' &&
            $html->status === 429 &&
            $html->body === '<h1>Maintenance</h1>' &&
            $json->status === 429 &&
            $json->body === '{"message":"Service Unavailable"}' &&
            ($json->headers['Retry-After'] ?? null) ===
                'Sun, 06 Dec 2026 23:00:00 GMT' &&
            ($json->headers['Refresh'] ?? null) === '10',
        'Redirects avoid loops and JSON receives the status and headers without the rendered view',
    );

    $asset = await $kernel->handle(new Request('GET', '/assets/ping'));
    $status = await $kernel->handle(new Request('GET', '/status/ping'));
    $health = await $kernel->handle(new Request('GET', '/health'));
    invariant(
        $asset->body === 'live' &&
            $status->body === 'live' &&
            $health->status === 200,
        'Configured and stored wildcard exclusions and the health route stay open',
    );

    $issue = await $kernel->handle(new Request('GET', '/staff-only'));
    $value = maintenance_cookie_value($issue->headers['Set-Cookie'] ?? '');
    $cookies = dict[MaintenanceModeBypassCookie::NAME => $value];
    $bypassed =
        await $kernel->handle(new Request('GET', '/', '', dict[], $cookies));
    invariant(
        $issue->status === 302 &&
            ($issue->headers['Location'] ?? null) === '/' &&
            $bypassed->body === 'live',
        'The secret route issues a bypass that grants access',
    );

    await $driver->activate(shape('secret' => 'new-secret'));
    $old = await $kernel->handle(new Request('GET', '/', '', dict[], $cookies));
    invariant(
        $old->status === 503,
        'Changing the secret rejects previous cookies',
    );
    $configuration = (new \Illuminate\Foundation\Configuration\Middleware())
        ->preventRequestsDuringMaintenance(vec['/', 'assets/*']);
    $globallyOpen = await $kernel->handle(new Request('GET', '/'));
    \Illuminate\Foundation\Http\Middleware\PreventRequestsDuringMaintenance::flushState();
    $closedAgain = await $kernel->handle(new Request('GET', '/'));
    invariant(
        $globallyOpen->body === 'live' &&
            $closedAgain->status === 503 &&
            $configuration->getGlobalMiddleware() === vec[],
        'Static exclusions apply to every instance until flushed',
    );
    await $driver->deactivate();
    $up = await $kernel->handle(new Request('GET', '/'));
    $active = await $app->isDownForMaintenance();
    invariant($up->body === 'live' && !$active, 'Resume requests');
}

function maintenance_cookie_format(): void {
    $cookie = maintenance_cookie_value(
        MaintenanceModeBypassCookie::create('secret', null, 1000)->__toString(),
    );
    $end = 1000 + MaintenanceModeBypassCookie::LIFETIME;
    // PHP Laravel signs the textual seconds and stores both fields as base64 JSON.
    $source = \base64_encode(
        \json_encode(shape(
            'expires_at' => 1200,
            'mac' => \hash_hmac('sha256', '1200', 'secret') as string,
        )) as string,
    );
    invariant(
        MaintenanceModeBypassCookie::isValid($cookie, 'secret', $end) &&
            !MaintenanceModeBypassCookie::isValid(
                $cookie,
                'secret',
                $end + 1,
            ) &&
            !MaintenanceModeBypassCookie::isValid($cookie, 'other', 1000) &&
            !MaintenanceModeBypassCookie::isValid('damaged!', 'secret', 1000) &&
            MaintenanceModeBypassCookie::isValid($source, 'secret', 1200),
        'Cookies accept the pinned wire format and reject tampering or expiry',
    );
}

<<__EntryPoint>>
async function test_maintenance_mode(): Awaitable<void> {
    $directory = OS\mkdtemp(\sys_get_temp_dir().'/maintenance-mode-XXXXXX');
    try {
        await maintenance_array_state();
        await maintenance_file_state($directory);
        await maintenance_requests($directory);
        maintenance_cookie_format();
    } finally {
        await (new FileBasedMaintenanceMode($directory))->deactivate();
        \rmdir($directory);
    }
    echo "Typed maintenance mode passed\n";
}
