namespace Lara;

use namespace HH\Lib\{C, Regex, Str};
type Seeder = (function(\Lara\Transaction): Awaitable<void>);
type PackageDefinition = shape(
    ?'schedule' => (function(\Lara\SchedulePlan): void),
    ?'errors' => (function(\Illuminate\Foundation\Exceptions\Handler): void),
    ?'services' => (function(\Illuminate\Container\Container): void),
    ?'routes' => (function(
        \Illuminate\Routing\Router,
        \Illuminate\Container\Container,
    ): void),
    ?'middleware' => vec<\Lara\Middleware>,
    ?'commands' => (function(
        \Illuminate\Console\Application,
        \Illuminate\Database\Connection,
    ): void),
    ?'ticks' => (function(\Lara\Ticks): void),
    ?'queue_connections' => (function(\Lara\QueueConnections): void),
    ?'jobs' => (function(
        \Lara\JobQueue,
        \Illuminate\Database\Connection,
    ): void),
    ?'workflow_events' => (function(\Lara\WorkflowEvents): void),
    ?'migrations' => (function(\Lara\Dialect): vec<\Lara\Migration>),
    ?'seeders' => dict<string, \Lara\Seeder>,
    ?'check' => (function(): void),
    ?'assets' => dict<string, shape('file' => string, 'type' => string)>,
    ?'resources' => dict<string, string>,
);

// Install packages explicitly. All service bindings exist before the first
// package registers routes, so dependencies do not depend on route order.
final class Packages {
    private dict<string, \Lara\PackageDefinition> $installed = dict[];
    public function add(string $name, \Lara\PackageDefinition $package): void {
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
    public function web(\Illuminate\Foundation\Application $app): void {
        foreach ($this->installed as $package) {
            $errors = $package['errors'] ?? null;
            if ($errors is nonnull) $errors($app->errors);
            $bind = $package['services'] ?? null;
            if ($bind is nonnull) $app->withServices($bind);
        }
        foreach ($this->installed as $name => $package) {
            foreach ($package['assets'] ?? dict[] as $path => $asset)
                $app->withRouting(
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
            if ($routes is nonnull) $app->withRouting($routes);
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
    public function ticks(\Lara\Ticks $ticks): void {
        foreach ($this->installed as $package) {
            $bind = $package['services'] ?? null;
            if ($bind is nonnull) $bind($ticks->services);
        }
        foreach ($this->installed as $package) {
            $register = $package['ticks'] ?? null;
            if ($register is nonnull) $register($ticks);
        }
    }
    public function schedule(\Lara\SchedulePlan $plan): void {
        foreach ($this->installed as $package) {
            $register = $package['schedule'] ?? null;
            if ($register is nonnull) $register($plan);
        }
    }
    public function jobs(
        \Lara\JobQueue $jobs,
        \Illuminate\Database\Connection $db,
    ): void {
        foreach ($this->installed as $package) {
            $register = $package['jobs'] ?? null;
            if ($register is nonnull) $register($jobs, $db);
        }
    }
    public function queueConnections(
        \Lara\QueueConnections $connections,
    ): void {
        foreach ($this->installed as $package) {
            $register = $package['queue_connections'] ?? null;
            if ($register is nonnull) $register($connections);
        }
    }
    public function workflowEvents(\Lara\WorkflowEvents $events): void {
        foreach ($this->installed as $package) {
            $register = $package['workflow_events'] ?? null;
            if ($register is nonnull) $register($events);
        }
    }
    public function migrations(\Lara\Dialect $dialect): vec<\Lara\Migration> {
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
    public function seeders(): dict<string, \Lara\Seeder> {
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
