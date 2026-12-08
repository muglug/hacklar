namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Console\View\Components\Component;
use type Illuminate\Routing\{Route, Router};
use type Hacklar\{MiddlewareReference, OptionType};

type RouteListRow = shape(
    'domain' => ?string,
    'method' => string,
    'uri' => string,
    'name' => ?string,
    'action' => string,
    'middleware' => vec<string>,
    'path' => ?string,
);

/**
 * Laravel's route:list.
 *
 * Hack differences:
 * - Middleware is listed as the route declares it (aliases and group names,
 *   and class names for middleware objects) unless the output is very
 *   verbose (-vv), when the router's resolved, sorted middleware classes
 *   are listed, as Laravel does by flushing the middleware groups.
 * - The path column, which Laravel fills with a closure's file and line by
 *   reflection, is always null, so --except-vendor and --only-vendor are
 *   left out and closure actions show the route name alone.
 * - Laravel's ANY shorthand applies when a route has every method this
 *   router knows (GET, HEAD, OPTIONS, POST, PUT, PATCH and DELETE).
 * - The terminal width comes from resolveTerminalWidthUsing(), then
 *   COLUMNS, then 80.
 */
final class RouteListCommand extends \Illuminate\Console\Command {
    // The table headers for the command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    protected vec<string> $headers =
        vec['Domain', 'Method', 'URI', 'Name', 'Action', 'Middleware', 'Path'];

    // The terminal width resolver callback.
    private static ?(function(): int) $terminalWidthResolver = null;

    // The verb colors for the command.
    protected dict<string, string> $verbColors = dict[
        'ANY' => 'red',
        'GET' => 'blue',
        'HEAD' => '#6C7280',
        'OPTIONS' => '#6C7280',
        'POST' => 'yellow',
        'PUT' => 'yellow',
        'PATCH' => 'yellow',
        'DELETE' => 'red',
    ];

    public function __construct(protected Router $router) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'route:list [--json] [--method=METHOD] [--action=ACTION] [--name=NAME] [--domain=DOMAIN] [--middleware=MIDDLEWARE] [--path=PATH] [--except-path=PATHS] [--reverse] [--sort=COLUMN]',
            0,
            0,
            dict[
                'json' => OptionType::FLAG,
                'method' => OptionType::VALUE,
                'action' => OptionType::VALUE,
                'name' => OptionType::VALUE,
                'domain' => OptionType::VALUE,
                'middleware' => OptionType::VALUE,
                'path' => OptionType::VALUE,
                'except-path' => OptionType::VALUE,
                'reverse' => OptionType::FLAG,
                'sort' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $json = $this->option('json') is nonnull;

        if ($this->router->getRoutes()->count() === 0) {
            if ($json) {
                await $this->getOutput()->line('[]');
            } else {
                await $this->components
                    ->error("Your application doesn't have any routes.");
            }
            return;
        }

        $routes = $this->getRoutes();
        if (C\is_empty($routes)) {
            if ($json) {
                await $this->getOutput()->line('[]');
            } else {
                await $this->components->error(
                    "Your application doesn't have any routes matching the given criteria.",
                );
            }
            return;
        }

        await $this->displayRoutes($routes);
    }

    // Compile the routes into a displayable format.
    protected function getRoutes(): vec<RouteListRow> {
        $routes = vec[];
        foreach ($this->router->getRoutes()->getRoutes() as $route) {
            if ($route->isFallback) continue;
            $row = $this->filterRoute($this->getRouteInformation($route));
            if ($row is nonnull) $routes[] = $row;
        }

        $routes = $this->sortRoutes($this->option('sort') ?? 'uri', $routes);

        if ($this->option('reverse') is nonnull) {
            $routes = Vec\reverse($routes);
        }

        return $routes;
    }

    // Get the route information for a given route.
    protected function getRouteInformation(Route $route): RouteListRow {
        return shape(
            'domain' => $route->getDomain(),
            'method' => Str\join(
                Vec\map($route->methods(), $method ==> (string)$method),
                '|',
            ),
            'uri' => $this->resolveUri($route),
            'name' => $route->getName(),
            'action' => Str\trim_left($route->getActionName(), '\\'),
            'middleware' => $this->getMiddleware($route),
            'path' => null,
        );
    }

    // Sort the routes by a given element; definition keeps their order.
    protected function sortRoutes(
        string $sort,
        vec<RouteListRow> $routes,
    ): vec<RouteListRow> {
        if ($sort === 'definition') {
            return $routes;
        }

        $columns = Str\split($sort, ',');
        $keyed = Vec\map_with_key(
            $routes,
            ($index, $route) ==> tuple(
                Vec\map($columns, $column ==> self::column($route, $column)),
                $index,
                $route,
            ),
        );
        $sorted = Vec\sort($keyed, ($a, $b) ==> {
            foreach ($a[0] as $i => $value) {
                $compare = $value <=> $b[0][$i];
                if ($compare !== 0) return $compare;
            }
            return $a[1] <=> $b[1];
        });
        return Vec\map($sorted, $entry ==> $entry[2]);
    }

    // Hack-only: a row's column as text for sorting and filtering.
    private static function column(
        RouteListRow $route,
        string $column,
    ): string {
        switch (Str\trim($column)) {
            case 'domain':
                return $route['domain'] ?? '';
            case 'method':
                return $route['method'];
            case 'name':
                return $route['name'] ?? '';
            case 'action':
                return $route['action'];
            case 'middleware':
                return Str\join($route['middleware'], "\n");
            default:
                return $route['uri'];
        }
    }

    // Display the route information on the console.
    protected async function displayRoutes(
        vec<RouteListRow> $routes,
    ): Awaitable<void> {
        if ($this->option('json') is nonnull) {
            await $this->getOutput()->line($this->asJson($routes));
            return;
        }
        $output = $this->getOutput();
        foreach ($this->forCli($routes) as $line) {
            await $output->line(Component::formatFor($output, $line));
        }
    }

    // Get the route URI, with binding fields shown as {parameter:field}.
    protected function resolveUri(Route $route): string {
        $uri = $route->uri();
        $uri = $uri === '/' ? '/' : Str\trim_left($uri, '/');

        foreach ($route->bindingFields() as $parameter => $field) {
            if ($field is nonnull && $field !== '') {
                $uri = Str\replace(
                    $uri,
                    '{'.$parameter.'}',
                    '{'.$parameter.':'.$field.'}',
                );
            }
        }

        return $uri;
    }

    // Get the middleware for the route.
    protected function getMiddleware(Route $route): vec<string> {
        if ($this->getOutput()->verbosity >= 2) {
            return Vec\map(
                $this->router->gatherRouteMiddleware($route),
                $middleware ==> \get_class($middleware),
            );
        }

        return Vec\map(
            Router::uniqueMiddleware($route->gatherMiddleware()),
            $middleware ==> $middleware is MiddlewareReference
                ? $middleware->name()
                : \get_class($middleware),
        );
    }

    // Filter the route by URI and / or name.
    protected function filterRoute(RouteListRow $route): ?RouteListRow {
        $name = $this->option('name');
        $action = $this->option('action');
        $path = $this->option('path');
        $method = $this->option('method');
        $domain = $this->option('domain');
        $middleware = $this->option('middleware');
        if (
            ($name is nonnull && !Str\contains($route['name'] ?? '', $name)) ||
            ($action is nonnull && !Str\contains($route['action'], $action)) ||
            ($path is nonnull && !Str\contains($route['uri'], $path)) ||
            (
                $method is nonnull &&
                !Str\contains($route['method'], Str\uppercase($method))
            ) ||
            (
                $domain is nonnull &&
                !Str\contains($route['domain'] ?? '', $domain)
            ) ||
            (
                $middleware is nonnull &&
                !Str\contains(Str\join($route['middleware'], "\n"), $middleware)
            )
        ) {
            return null;
        }

        $except = $this->option('except-path');
        if ($except is nonnull) {
            foreach (Str\split($except, ',') as $exceptPath) {
                if (Str\contains($route['uri'], $exceptPath)) {
                    return null;
                }
            }
        }

        return $route;
    }

    // Convert the given routes to JSON.
    protected function asJson(vec<RouteListRow> $routes): string {
        return (string)\json_encode(
            Vec\map(
                $routes,
                $route ==> dict[
                    'domain' => $route['domain'],
                    'method' => $route['method'],
                    'uri' => $route['uri'],
                    'name' => $route['name'],
                    'action' => $route['action'],
                    'middleware' => $route['middleware'],
                    'path' => $route['path'],
                ],
            ),
            \JSON_UNESCAPED_SLASHES | \JSON_UNESCAPED_UNICODE,
        );
    }

    // Convert the given routes to regular CLI output.
    protected function forCli(vec<RouteListRow> $routes): vec<string> {
        $all = Str\join(
            vec['GET', 'HEAD', 'OPTIONS', 'POST', 'PUT', 'PATCH', 'DELETE'],
            '|',
        );
        $rows = Vec\map($routes, $route ==> {
            $method = $route['method'];
            $domain = $route['domain'];
            return shape(
                'action' => $this->formatActionForCli($route),
                'method' => $method === $all ? 'ANY' : $method,
                'uri' => $domain is nonnull && $domain !== ''
                    ? $domain.'/'.Str\trim_left($route['uri'], '/')
                    : $route['uri'],
                'middleware' => $route['middleware'],
            );
        });

        $maxMethod =
            Math\max(Vec\map($rows, $row ==> self::width($row['method']))) ?? 0;
        $terminalWidth = self::getTerminalWidth();
        $verbose = $this->getOutput()->verbosity >= 1;

        $lines = vec[''];
        foreach ($rows as $row) {
            $method = $row['method'];
            $uri = $row['uri'];
            $action = $row['action'];
            $spaces = Str\repeat(
                ' ',
                Math\maxva($maxMethod + 6 - self::width($method), 0),
            );
            $dots = Str\repeat('.', Math\maxva(
                $terminalWidth -
                    self::width($method.$spaces.$uri.$action) -
                    6 -
                    ($action !== '' ? 1 : 0),
                0,
            ));
            $dots = $dots === '' ? $dots : ' '.$dots;

            if (
                $action !== '' &&
                !$verbose &&
                self::width($method.$spaces.$uri.$action.$dots) >
                    $terminalWidth - 6
            ) {
                $action = Str\slice(
                    $action,
                    0,
                    Math\maxva(
                        $terminalWidth -
                            7 -
                            self::width($method.$spaces.$uri.$dots),
                        0,
                    ),
                ).
                    '…';
            }

            $coloured = Str\join(
                Vec\map(
                    Str\split($method, '|'),
                    $verb ==> Str\format(
                        '<fg=%s>%s</>',
                        $this->verbColors[$verb] ?? 'default',
                        $verb,
                    ),
                ),
                '<fg=#6C7280>|</>',
            );

            $lines[] = Str\format(
                '  <fg=white;options=bold>%s</> %s<fg=white>%s</><fg=#6C7280>%s %s</>',
                $coloured,
                $spaces,
                \preg_replace('#({[^}]+})#', '<fg=yellow>$1</>', $uri)
                    as string,
                $dots,
                Str\replace($action, '   ', ' › '),
            );

            if ($verbose && !C\is_empty($row['middleware'])) {
                $lines[] = '<fg=#6C7280>'.
                    Str\join(
                        Vec\map(
                            $row['middleware'],
                            $middleware ==> Str\format(
                                '         %s⇂ %s',
                                Str\repeat(' ', $maxMethod),
                                $middleware,
                            ),
                        ),
                        "\n",
                    ).
                    '</>';
            }
        }

        $lines[] = '';
        $lines[] =
            $this->determineRouteCountOutput(C\count($rows), $terminalWidth);
        $lines[] = '';
        return $lines;
    }

    // Get the formatted action for display on the CLI.
    protected function formatActionForCli(RouteListRow $route): string {
        $action = $route['action'];
        $name = $route['name'];
        if ($action === 'Closure') {
            return $name ?? '';
        }

        $prefix = $name is nonnull ? $name.'   ' : '';
        return $prefix.$action;
    }

    // Determine and return the output for displaying the number of routes
    // in the CLI output.
    protected function determineRouteCountOutput(
        int $count,
        int $terminalWidth,
    ): string {
        $routeCountText = 'Showing ['.$count.'] routes';

        $offset =
            Math\maxva($terminalWidth - Str\length($routeCountText) - 2, 0);

        return Str\repeat(' ', $offset).
            '<fg=blue;options=bold>Showing ['.
            $count.
            '] routes</>';
    }

    // Hack-only: the display width of a string.
    private static function width(string $text): int {
        return (int)\mb_strwidth($text);
    }

    // Get the terminal width.
    public static function getTerminalWidth(): int {
        $resolver = self::$terminalWidthResolver;
        if ($resolver is nonnull) return $resolver();
        $columns = \getenv('COLUMNS');
        return $columns is string && (int)$columns > 0 ? (int)$columns : 80;
    }

    // Set a callback that should be used when resolving the terminal width.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function resolveTerminalWidthUsing(
        ?(function(): int) $resolver,
    ): void {
        self::$terminalWidthResolver = $resolver;
    }
}
