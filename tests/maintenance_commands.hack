namespace Hacklar\Test;

use namespace HH\Lib\{OS, Regex, Str};
use type HH\Lib\Ref;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernel;
use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Foundation\{Application, FileBasedMaintenanceMode};
use type Illuminate\Foundation\Events\MaintenanceModeEnabled;
use type Illuminate\Http\Request;
use type Hacklar\{MaintenanceModeEvents, MaintenanceModeView};
use type Hacklar\Testing\ConsoleCommand;

async function maintenance_command_transitions(
    string $directory,
): Awaitable<void> {
    $mode = new FileBasedMaintenanceMode($directory);
    $app = Application::configure($directory)
        ->withMaintenanceMode($mode, vec['assets/*'])
        ->withServices($services ==> {
            $services->instance<MaintenanceModeView>(new MaintenanceModeView(
                async ($name, $retry) ==> {
                    if ($name !== 'offline')
                        throw new \RuntimeException(
                            'Unknown maintenance template',
                        );
                    return '<p>Retry after '.($retry ?? 'unknown').'</p>';
                },
            ));
        })
        ->create();
    $state = new Ref(vec[]);
    $app->service<MaintenanceModeEvents>()
        ->dispatcher
        ->listen(async $event ==> {
            $active = await $mode->active();
            $state->value[] = tuple($event is MaintenanceModeEnabled, $active);
        });
    $console = $app->service<ConsoleKernel>();
    $alreadyUp = await ConsoleCommand::run($console, vec['up']);
    $alreadyUp->assertSuccessful()->assertOutputContains('already up');
    $bad = await ConsoleCommand::run($console, vec['down', '--status=600']);
    $bad->assertExitCode(2)->assertErrorContains('Invalid --status value');
    $badRedirect = await ConsoleCommand::run(
        $console,
        vec['down', '--redirect=https://example.invalid'],
    );
    $badRedirect->assertExitCode(2)
        ->assertErrorContains('Expected a local path');
    $renderFailure =
        await ConsoleCommand::run($console, vec['down', '--render=unknown']);
    $renderFailure->assertExitCode(1)
        ->assertErrorContains('Unknown maintenance template');
    $active = await $mode->active();
    invariant(
        !$active && $state->value === vec[],
        'Failures and idempotent up preserve state',
    );

    $down = await ConsoleCommand::run($console, vec[
        'down',
        '--redirect=offline/',
        '--retry=2026-12-06T20:00:00-03:00',
        '--refresh=5',
        '--status=429',
        '--secret=staff/only',
        '--with-secret',
        '--render=offline',
    ]);
    $down->assertSuccessful()
        ->assertOutputContains('Application is now in maintenance mode.')
        ->assertOutputContains('[/staff/only]');
    $stored = await (new FileBasedMaintenanceMode($directory))->data();
    invariant(
        $stored ===
            shape(
                'except' => vec['assets/*'],
                'redirect' => '/offline',
                'retry' => 'Sun, 06 Dec 2026 23:00:00 GMT',
                'refresh' => '5',
                'secret' => 'staff/only',
                'status' => 429,
                'template' => '<p>Retry after 2026-12-06T20:00:00-03:00</p>',
            ),
        'Options are persisted in the Laravel down-file shape',
    );
    $http = $app->service<HttpKernel>();
    $response = await $http->handle(new Request('GET', '/offline'));
    invariant(
        $response->status === 429 &&
            $response->body ===
                '<p>Retry after 2026-12-06T20:00:00-03:00</p>' &&
            ($response->headers['Refresh'] ?? null) === '5',
        'The HTTP middleware uses the state written by Artisan',
    );

    $update = await ConsoleCommand::run(
        $console,
        vec['down', '--with-secret', '--retry=12'],
    );
    $update->assertSuccessful()
        ->assertOutputContains('Maintenance mode options updated.');
    $updated = await $mode->data();
    $random = $updated['secret'] ?? '';
    invariant(
        Regex\matches($random, re'/^[a-zA-Z0-9]{32}$/') &&
            Str\contains($update->output, '[/'.$random.']') &&
            ($updated['retry'] ?? null) === 12 &&
            ($updated['status'] ?? null) === 503,
        'Repeated down replaces previous options and creates a usable secret',
    );
    $up = await ConsoleCommand::run($console, vec['up']);
    $up->assertSuccessful()->assertOutputContains('Application is now live.');
    $active = await $mode->active();
    invariant(
        !$active &&
            $state->value ===
                vec[tuple(true, true), tuple(true, true), tuple(false, false)],
        'Events fire after the new state becomes visible',
    );
}

<<__EntryPoint>>
async function test_maintenance_commands(): Awaitable<void> {
    $directory = OS\mkdtemp(\sys_get_temp_dir().'/maintenance-commands-XXXXXX');
    try {
        await maintenance_command_transitions($directory);
    } finally {
        await (new FileBasedMaintenanceMode($directory))->deactivate();
        \rmdir($directory);
    }
    echo "Artisan maintenance commands passed\n";
}
