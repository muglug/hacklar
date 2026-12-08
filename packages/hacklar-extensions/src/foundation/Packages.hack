namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str};
use type Illuminate\Foundation\{Application, PackageManifest};
use type Illuminate\Routing\RouteFileLoader;
use type Illuminate\Support\ServiceProvider;
type Seeder = (function(\Hacklar\Transaction): Awaitable<void>);
type PackageDefinition = shape(
    ?'providers' => vec<class<ServiceProvider>>,
    ?'dont_discover' => vec<string>,
    ?'schedule' => (function(\Illuminate\Console\Scheduling\Schedule): void),
    ?'errors' => (function(\Illuminate\Foundation\Exceptions\Handler): void),
    ?'services' => (function(\Illuminate\Container\Container): mixed),
    ?'routes' => (function(
        \Illuminate\Routing\Router,
        \Illuminate\Container\Container,
    ): void),
    ?'middleware' => vec<\HackCompat\Middleware>,
    ?'commands' => (function(
        \Illuminate\Console\Application,
        \Illuminate\Database\Connection,
    ): void),
    ?'ticks' => (function(\Hacklar\Ticks): void),
    ?'queue_connections' => (function(\Hacklar\QueueConnections): void),
    ?'jobs' => (function(
        \Hacklar\JobQueue,
        \Illuminate\Database\Connection,
    ): void),
    ?'workflow_events' => (function(\Laravel\Workflow\WorkflowEvents): void),
    ?'migrations' => (function(\Hacklar\Dialect): vec<\HackCompat\Migration>),
    ?'seeders' => dict<string, \Hacklar\Seeder>,
    ?'check' => (function(): void),
    ?'assets' => dict<string, shape('file' => string, 'type' => string)>,
    ?'resources' => dict<string, string>,
);

// Install packages explicitly. All service bindings exist before the first
// package registers routes, so dependencies do not depend on route order.
final class Packages {
    private dict<string, \Hacklar\PackageDefinition> $installed = dict[];
    public function add(
        string $name,
        \Hacklar\PackageDefinition $package,
    ): void {
        invariant(
            Regex\matches($name, re'~^[a-z0-9_-]+(?:/[a-z0-9_-]+)?$~D') &&
                !C\contains_key($this->installed, $name),
            'Invalid or duplicate package %s',
            $name,
        );
        foreach ($package['assets'] ?? dict[] as $path => $asset)
            invariant(
                Regex\matches(
                    $path,
                    re'~^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*(?:/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*)*$~D',
                ) &&
                    \is_file($asset['file']),
                'Invalid package asset %s',
                $path,
            );
        $check = $package['check'] ?? null;
        if ($check is nonnull) $check();
        $this->installed[$name] = $package;
    }
    public function providerManifest(
        keyset<string> $dontDiscover = keyset[],
    ): PackageManifest {
        return new PackageManifest($this->installed, $dontDiscover);
    }

    public function web(
        Application $app,
        keyset<string> $dontDiscover = keyset[],
    ): void {
        $providers = $this->providerManifest($dontDiscover)->providers();
        $app->configurePackageProviders($providers);
        foreach ($this->installed as $package) {
            $errors = $package['errors'] ?? null;
            if ($errors is nonnull) $errors($app->errors);
            $bind = $package['services'] ?? null;
            if ($bind is nonnull) $app->withServices($bind);
        }
        if ($app->isBooted()) $app->registerConfiguredProviders();
        $registerRoute = (RouteFileLoader $loader): void ==> {
            if (C\is_empty($providers)) $app->withRouting($loader);
            else $app->withRouteFiles(vec[$loader]);
        };
        foreach ($this->installed as $name => $package) {
            foreach ($package['assets'] ?? dict[] as $path => $asset)
                $registerRoute(
                    ($router, $_) ==> {
                        $router->get(
                            '/vendor/'.$name.'/'.$path,
                            async $_request ==> \Illuminate\Http\Response::file(
                                $asset['file'],
                                $asset['type'],
                            ),
                        );
                    },
                );
            foreach ($package['middleware'] ?? vec[] as $middleware)
                $app->withMiddleware($middleware);
            $routes = $package['routes'] ?? null;
            if ($routes is nonnull) $registerRoute($routes);
        }
    }
    public function commands(
        \Illuminate\Console\Application $console,
        \Illuminate\Database\Connection $db,
    ): void {
        foreach ($this->installed as $package) {
            $register = $package['commands'] ?? null;
            if ($register is nonnull) $register($console, $db);
        }
    }
    public function ticks(\Hacklar\Ticks $ticks): void {
        foreach ($this->installed as $package) {
            $bind = $package['services'] ?? null;
            if ($bind is nonnull) $bind($ticks->services);
        }
        foreach ($this->installed as $package) {
            $register = $package['ticks'] ?? null;
            if ($register is nonnull) $register($ticks);
        }
    }
    public function schedule(
        \Illuminate\Console\Scheduling\Schedule $schedule,
    ): void {
        foreach ($this->installed as $package) {
            $register = $package['schedule'] ?? null;
            if ($register is nonnull) $register($schedule);
        }
    }
    public function jobs(
        \Hacklar\JobQueue $jobs,
        \Illuminate\Database\Connection $db,
    ): void {
        foreach ($this->installed as $package) {
            $register = $package['jobs'] ?? null;
            if ($register is nonnull) $register($jobs, $db);
        }
    }
    public function queueConnections(
        \Hacklar\QueueConnections $connections,
    ): void {
        foreach ($this->installed as $package) {
            $register = $package['queue_connections'] ?? null;
            if ($register is nonnull) $register($connections);
        }
    }
    public function workflowEvents(
        \Laravel\Workflow\WorkflowEvents $events,
    ): void {
        foreach ($this->installed as $package) {
            $register = $package['workflow_events'] ?? null;
            if ($register is nonnull) $register($events);
        }
    }
    public function migrations(
        \Hacklar\Dialect $dialect,
    ): vec<\HackCompat\Migration> {
        $result = vec[];
        $ids = keyset[];
        foreach ($this->installed as $name => $package) {
            $list = $package['migrations'] ?? null;
            if ($list is null) continue;
            foreach ($list($dialect) as $entry) {
                $id = $name.'::'.$entry['id'];
                invariant(
                    Str\length($id) <= 190 && !C\contains($ids, $id),
                    'Invalid or duplicate package migration %s',
                    $id,
                );
                $ids[] = $id;
                $entry['id'] = $id;
                $result[] = $entry;
            }
        }
        return $result;
    }
    public function seeders(): dict<string, \Hacklar\Seeder> {
        $result = dict[];
        foreach ($this->installed as $name => $package)
            foreach ($package['seeders'] ?? dict[] as $key => $seed)
                $result[$name.'::'.$key] = $seed;
        return $result;
    }
    public function resource(string $qualifiedName): string {
        $parts = Str\split($qualifiedName, '::', 2);
        $package = $this->installed[$parts[0]] ?? null;
        $files = $package['resources'] ?? dict[];
        $file = $files[$parts[1] ?? ''] ?? null;
        if ($file is null)
            throw new \OutOfBoundsException('Unknown package resource');
        $bytes = \file_get_contents($file);
        invariant(
            $bytes is string,
            'Cannot read package resource %s',
            $qualifiedName,
        );
        return $bytes;
    }
}
