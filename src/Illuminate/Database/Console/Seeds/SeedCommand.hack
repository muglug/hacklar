namespace Illuminate\Database\Console\Seeds;

use namespace HH\Lib\{C, Str};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Seeder;
use type HackCompat\Console\Components;

/**
 * Laravel's db:seed. Laravel resolves the seeder class through the
 * container; here seeders are registered by name (DatabaseSeeder by
 * default), and a namespaced class name also matches its short name. The
 * seeder runs unguarded in one transaction on the connection, BEGIN
 * IMMEDIATE on SQLite. --database is not offered.
 */
final class SeedCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function __construct(
        protected dict<string, (function(): Seeder)> $seeders,
        protected \Illuminate\Database\Connection $connection,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'db:seed [CLASS] [--class=NAME] [--force]',
            0,
            1,
            dict[
                'class' => \Hacklar\OptionType::VALUE,
                'force' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        if (await $this->isProhibited())
            throw new \Hacklar\CommandFailed('', 1);
        $confirmed = await $this->confirmToProceed();
        if (!$confirmed) throw new \Hacklar\CommandFailed('', 1);
        $output = $this->getOutput();
        await Components::info($output, 'Seeding database.');
        $seeder = $this->getSeeder();
        $requested = $this->requestedClass();
        $shouldReportProgress = !C\contains(
            vec['Database\\Seeders\\DatabaseSeeder', 'DatabaseSeeder'],
            $requested,
        );
        if ($shouldReportProgress)
            await Components::twoColumnDetail(
                $output,
                \get_class($seeder),
                'RUNNING',
            );
        $startTime = (float)\microtime(true);
        await $this->connection->transaction(
            $tx ==> \Illuminate\Database\Eloquent\Model::unguarded(
                () ==> $seeder->invoke($tx),
            ),
            1,
            $this->connection->dialect() === \Hacklar\Dialect::SQLITE,
        );
        if ($shouldReportProgress) {
            $runTime = Str\format_number(
                ((float)\microtime(true) - $startTime) * 1000.0,
            );
            await Components::twoColumnDetail(
                $output,
                \get_class($seeder),
                $runTime.' ms DONE',
            );
            await $this->newLine();
        }
    }

    private function requestedClass(): string {
        return $this->argument(0) ?? $this->option('class') ?? 'DatabaseSeeder';
    }

    protected function getSeeder(): Seeder {
        $class = $this->requestedClass();
        $factory = $this->seeders[$class] ?? null;
        if ($factory is null && Str\contains($class, '\\')) {
            $short =
                Str\slice($class, (Str\search_last($class, '\\') ?? -1) + 1);
            $factory = $this->seeders[$short] ?? null;
        }
        if ($factory is null)
            throw new \InvalidArgumentException(
                'Target class ['.$class.'] does not exist.',
            );
        return $factory()->setCommand($this);
    }
}
