namespace Illuminate\Database\Console;

use namespace HH\Lib\{C, Math, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Builder;
use type Illuminate\Support\Number;
use type HackCompat\Console\Components;

type ShownTable = shape(
    'table' => string,
    'schema' => ?string,
    'schema_qualified_name' => string,
    'size' => ?int,
    'rows' => ?int,
    'engine' => ?string,
    'collation' => ?string,
    'comment' => ?string,
);
type ShownView = shape('view' => string, 'schema' => ?string, 'rows' => int);
type ShownPlatform = shape(
    'config' => dict<string, string>,
    'name' => string,
    'connection' => string,
    'version' => string,
    'open_connections' => ?int,
);

/**
 * Laravel's db:show. User-defined types are PostgreSQL-only, so --types
 * fails as Laravel's schema builder does on other drivers.
 */
final class ShowCommand extends DatabaseInspectionCommand {
    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'db:show [--database=NAME] [--json] [--counts] [--views] [--types]',
            0,
            0,
            dict[
                'database' => \Hacklar\OptionType::VALUE,
                'json' => \Hacklar\OptionType::FLAG,
                'counts' => \Hacklar\OptionType::FLAG,
                'views' => \Hacklar\OptionType::FLAG,
                'types' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $database = $this->option('database');
        $connection = $this->resolveConnection($database);
        $schema = $connection->getSchemaBuilder();
        if ($this->hasOption('types'))
            throw new \LogicException(
                'This database driver does not support user-defined types.',
            );
        $platform = shape(
            'config' => $this->getConfigFromDatabase($database),
            'name' => $connection->getDriverTitle(),
            'connection' => $connection->getName(),
            'version' => await $connection->getServerVersion(),
            'open_connections' => await $connection->threadCount(),
        );
        $tables = await $this->tables($connection, $schema);
        $views = null;
        if ($this->hasOption('views'))
            $views = await $this->views($connection, $schema);
        if ($this->hasOption('json')) {
            await $this->displayJson($platform, $tables, $views);
        } else {
            await $this->displayForCli($platform, $tables, $views);
        }
    }

    protected async function tables(
        Connection $connection,
        Builder $schema,
    ): Awaitable<vec<ShownTable>> {
        $tables = vec[];
        $counts = $this->hasOption('counts');
        foreach (await $schema->getTables() as $table) {
            $rows = null;
            if ($counts)
                $rows = await self::count(
                    $connection,
                    $table['schema'],
                    $table['name'],
                );
            $tables[] = shape(
                'table' => $table['name'],
                'schema' => $table['schema'],
                'schema_qualified_name' => $table['schema_qualified_name'],
                'size' => $table['size'],
                'rows' => $rows,
                'engine' => $table['engine'],
                'collation' => $table['collation'],
                'comment' => $table['comment'],
            );
        }
        return $tables;
    }

    protected async function views(
        Connection $connection,
        Builder $schema,
    ): Awaitable<vec<ShownView>> {
        $views = vec[];
        foreach (await $schema->getViews() as $view)
            $views[] = shape(
                'view' => $view['name'],
                'schema' => $view['schema'],
                'rows' => await self::count(
                    $connection,
                    $view['schema'],
                    $view['name'],
                ),
            );
        return $views;
    }

    private static async function count(
        Connection $connection,
        ?string $schema,
        string $table,
    ): Awaitable<int> {
        $from = $schema is null
            ? \Hacklar\Sql::identifier($table)
            : \Hacklar\Sql::column($schema, $table);
        $count = await $connection->scalar(
            \Hacklar\Sql::raw('SELECT COUNT(*) FROM ')->then($from),
        );
        return \Hacklar\Value::integer($count);
    }

    protected async function displayJson(
        ShownPlatform $platform,
        vec<ShownTable> $tables,
        ?vec<ShownView> $views,
    ): Awaitable<void> {
        $data = dict['platform' => $platform, 'tables' => $tables];
        if ($views is nonnull) $data['views'] = $views;
        await $this->getOutput()->writeln((string)\json_encode($data));
    }

    protected async function displayForCli(
        ShownPlatform $platform,
        vec<ShownTable> $tables,
        ?vec<ShownView> $views,
    ): Awaitable<void> {
        $output = $this->getOutput();
        $config = $platform['config'];
        await $this->newLine();
        await Components::twoColumnDetail(
            $output,
            $platform['name'],
            $platform['version'],
        );
        await Components::twoColumnDetail(
            $output,
            'Connection',
            $platform['connection'],
        );
        foreach (
            dict[
                'Database' => 'database',
                'Host' => 'host',
                'Port' => 'port',
                'Username' => 'username',
                'URL' => 'url',
            ] as $label => $key
        )
            await Components::twoColumnDetail(
                $output,
                $label,
                $config[$key] ?? null,
            );
        await Components::twoColumnDetail(
            $output,
            'Open Connections',
            $platform['open_connections'] is null
                ? null
                : (string)$platform['open_connections'],
        );
        await Components::twoColumnDetail(
            $output,
            'Tables',
            (string)C\count($tables),
        );
        $sizes = Vec\filter_nulls(Vec\map($tables, $table ==> $table['size']));
        $total = Math\sum($sizes);
        if ($total > 0)
            await Components::twoColumnDetail(
                $output,
                'Total Size',
                Number::fileSize($total, 2),
            );
        await $this->newLine();
        if (!C\is_empty($tables)) {
            $hasSchema = $tables[0]['schema'] is nonnull;
            $counts = $this->hasOption('counts');
            await Components::twoColumnDetail(
                $output,
                ($hasSchema ? 'Schema / ' : '').'Table',
                'Size'.($counts ? ' / Rows' : ''),
            );
            foreach ($tables as $table) {
                $size = $table['size'];
                $schema = $table['schema'];
                await Components::twoColumnDetail(
                    $output,
                    ($schema is nonnull ? $schema.' / ' : '').
                    $table['table'].
                    ($output->isVerbose() ? ' '.($table['engine'] ?? '') : ''),
                    ($size is null ? '—' : Number::fileSize($size, 2)).
                    ($counts ? ' / '.(string)($table['rows'] ?? 0) : ''),
                );
                $comment = $table['comment'];
                if (
                    $output->isVerbose() &&
                    $comment is nonnull &&
                    $comment !== ''
                )
                    await Components::bulletList($output, vec[$comment]);
            }
            await $this->newLine();
        }
        if ($views is nonnull && !C\is_empty($views)) {
            $hasSchema = $views[0]['schema'] is nonnull;
            await Components::twoColumnDetail(
                $output,
                ($hasSchema ? 'Schema / ' : '').'View',
                'Rows',
            );
            foreach ($views as $view) {
                $schema = $view['schema'];
                await Components::twoColumnDetail(
                    $output,
                    ($schema is nonnull ? $schema.' / ' : '').$view['view'],
                    (string)$view['rows'],
                );
            }
            await $this->newLine();
        }
    }
}
