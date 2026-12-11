namespace Illuminate\Database\Console\Migrations;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Contracts\Database\Events\MigrationEvent;
use type Illuminate\Database\Events\DatabaseRefreshed;
use type Illuminate\Events\Dispatcher;

/**
 * Laravel's migrate:refresh: migrate:rollback --step or migrate:reset,
 * then migrate, DatabaseRefreshed and the seeders. DatabaseRefreshed goes to
 * the given migration event dispatcher, where Laravel uses the application
 * dispatcher. --database, --path and --realpath are not offered (see
 * BaseCommand).
 */
final class RefreshCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?Dispatcher<MigrationEvent> $dispatcher = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'migrate:refresh [--force] [--seed] [--seeder=NAME] [--step=N]',
            0,
            0,
            dict[
                'force' => \Hacklar\OptionType::FLAG,
                'seed' => \Hacklar\OptionType::FLAG,
                'seeder' => \Hacklar\OptionType::VALUE,
                'step' => \Hacklar\OptionType::VALUE,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle(
                    $input->integerBetween('step', 0, 0, \PHP_INT_MAX),
                );
            },
        );
    }

    public async function handle(int $step = 0): Awaitable<void> {
        if (await $this->isProhibited())
            throw new \Hacklar\CommandFailed('', 1);
        $confirmed = await $this->confirmToProceed();
        if (!$confirmed) throw new \Hacklar\CommandFailed('', 1);
        if ($step > 0) {
            await $this->runRollback($step);
        } else {
            await $this->runReset();
        }
        await $this->call('migrate', vec['--force']);
        await $this->dispatcher
            ?->dispatch(new DatabaseRefreshed(null, $this->needsSeeding()));
        if ($this->needsSeeding()) await $this->runSeeder();
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function runRollback(int $step): Awaitable<int> {
        return $this->call('migrate:rollback', vec['--step='.$step, '--force']);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function runReset(): Awaitable<int> {
        return $this->call('migrate:reset', vec['--force']);
    }

    protected function needsSeeding(): bool {
        return $this->hasOption('seed') || $this->option('seeder') is nonnull;
    }

    protected async function runSeeder(): Awaitable<void> {
        await $this->call(
            'db:seed',
            vec[
                '--class='.($this->option('seeder') ?? 'DatabaseSeeder'),
                '--force',
            ],
        );
    }
}
