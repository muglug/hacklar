namespace Illuminate\Database\Console;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\DatabaseManager;
use type HackCompat\Console\Components;

/**
 * Laravel's db:wipe. Types are PostgreSQL-only, so --drop-types fails as
 * Laravel's schema builder does on other drivers. Laravel disconnects
 * afterwards; connections here are not reopened once closed, so it stays
 * connected.
 */
final class WipeCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function __construct(protected DatabaseManager $connections) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'db:wipe [--database=NAME] [--drop-views] [--drop-types] [--force]',
            0,
            0,
            dict[
                'database' => \Hacklar\OptionType::VALUE,
                'drop-views' => \Hacklar\OptionType::FLAG,
                'drop-types' => \Hacklar\OptionType::FLAG,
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
        $database = $this->option('database');
        $output = $this->getOutput();
        if ($this->hasOption('drop-views')) {
            await $this->dropAllViews($database);
            await Components::info($output, 'Dropped all views successfully.');
        }
        await $this->dropAllTables($database);
        await Components::info($output, 'Dropped all tables successfully.');
        if ($this->hasOption('drop-types')) {
            $this->dropAllTypes($database);
        }
    }

    protected function dropAllTables(?string $database): Awaitable<void> {
        return
            $this->connection($database)->getSchemaBuilder()->dropAllTables();
    }

    protected function dropAllViews(?string $database): Awaitable<void> {
        return $this->connection($database)->getSchemaBuilder()->dropAllViews();
    }

    protected function dropAllTypes(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        ?string $database,
    ): noreturn {
        throw new \LogicException(
            'This database driver does not support dropping all types.',
        );
    }

    private function connection(
        ?string $database,
    ): \Illuminate\Database\Connection {
        return $this->connections->connection($database)->writer();
    }
}
