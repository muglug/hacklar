namespace Illuminate\Database\Console;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\DatabaseManager;
use type Illuminate\Database\Events\DatabaseBusy;
use type Illuminate\Events\Dispatcher;
use type HackCompat\Console\Components;
use type HackCompat\Database\DatabaseConsoleEvent;

type MonitoredDatabase = shape(
    'database' => string,
    'connections' => ?int,
    'status' => string,
);

// Laravel's db:monitor. SQLite reports no connection count, so it is never
// busy.
final class MonitorCommand extends DatabaseInspectionCommand {
    public function __construct(
        DatabaseManager $connections,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?Dispatcher<DatabaseConsoleEvent> $events = null,
    ) {
        parent::__construct($connections);
    }

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'db:monitor [--databases=NAMES] [--max=N]',
            0,
            0,
            dict[
                'databases' => \Hacklar\OptionType::VALUE,
                'max' => \Hacklar\OptionType::VALUE,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle(
                    $input->option('max') is null
                        ? null
                        : $input->integerBetween('max', 0, 0, \PHP_INT_MAX),
                );
            },
        );
    }

    public async function handle(?int $max = null): Awaitable<void> {
        $databases =
            await $this->parseDatabases($this->option('databases') ?? '', $max);
        await $this->displayConnections($databases);
        if ($max is nonnull && $max > 0)
            await $this->dispatchEvents($databases);
    }

    protected async function parseDatabases(
        string $databases,
        ?int $max,
    ): Awaitable<vec<MonitoredDatabase>> {
        $parsed = vec[];
        foreach (Str\split($databases, ',') as $database) {
            if ($database === '')
                $database = $this->connections->getDefaultConnection();
            $connections = await $this->getConnectionCount(
                $this->resolveConnection($database),
            );
            $parsed[] = shape(
                'database' => $database,
                'connections' => $connections,
                'status' => $max is nonnull &&
                    $max > 0 &&
                    $connections is nonnull &&
                    $connections >= $max
                    ? 'ALERT'
                    : 'OK',
            );
        }
        return $parsed;
    }

    protected async function displayConnections(
        vec<MonitoredDatabase> $databases,
    ): Awaitable<void> {
        $output = $this->getOutput();
        await $this->newLine();
        await Components::twoColumnDetail(
            $output,
            'Database name',
            'Connections',
        );
        foreach ($databases as $database)
            await Components::twoColumnDetail(
                $output,
                $database['database'],
                '['.($database['connections'] ?? 0).'] '.$database['status'],
            );
        await $this->newLine();
    }

    protected async function dispatchEvents(
        vec<MonitoredDatabase> $databases,
    ): Awaitable<void> {
        foreach (
            Vec\filter($databases, $d ==> $d['status'] !== 'OK') as $database
        )
            await $this->events?->dispatch(
                new DatabaseBusy(
                    $database['database'],
                    $database['connections'] ?? 0,
                ),
            );
    }
}
