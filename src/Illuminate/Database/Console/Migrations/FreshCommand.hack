namespace Illuminate\Database\Console\Migrations;

use namespace HH\Lib\Vec;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Events\DatabaseRefreshed;
use type Illuminate\Database\Migrations\Migrator;
use type HackCompat\Console\Components;

/**
 * Laravel's migrate:fresh: db:wipe, then migrate, then DatabaseRefreshed
 * and the seeders. Laravel dispatches DatabaseRefreshed on the application
 * dispatcher; it is a migration event, so here it goes to the migrator's.
 * --database, --path and --realpath are not offered (see BaseCommand).
 */
final class FreshCommand extends \Illuminate\Console\Command {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function __construct(protected Migrator $migrator) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'migrate:fresh [--force] [--drop-views] [--drop-types] [--schema-path=PATH] [--schema-only] [--seed] [--seeder=NAME] [--step]',
            0,
            0,
            dict[
                'force' => \Hacklar\OptionType::FLAG,
                'drop-views' => \Hacklar\OptionType::FLAG,
                'drop-types' => \Hacklar\OptionType::FLAG,
                'schema-path' => \Hacklar\OptionType::VALUE,
                'schema-only' => \Hacklar\OptionType::FLAG,
                'seed' => \Hacklar\OptionType::FLAG,
                'seeder' => \Hacklar\OptionType::VALUE,
                'step' => \Hacklar\OptionType::FLAG,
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
        try {
            $repositoryExists = await $this->migrator->repositoryExists();
        } catch (\Throwable $_) {
            $repositoryExists = false;
        }
        if ($repositoryExists) {
            await $this->newLine();
            await Components::task(
                $this->getOutput(),
                'Dropping all tables',
                async () ==> await $this->callSilent(
                    'db:wipe',
                    Vec\concat(
                        $this->flags(vec['drop-views', 'drop-types']),
                        vec['--force'],
                    ),
                ) ===
                    0,
                $ok ==> $ok ? 'DONE' : 'FAIL',
            );
        }
        await $this->newLine();
        $arguments = vec['--force'];
        $schemaPath = $this->option('schema-path');
        if ($schemaPath is nonnull) $arguments[] = '--schema-path='.$schemaPath;
        await $this->call(
            'migrate',
            Vec\concat($arguments, $this->flags(vec['schema-only', 'step'])),
        );
        await $this->migrator->fireMigrationEvent(
            new DatabaseRefreshed(null, $this->needsSeeding()),
        );
        if ($this->needsSeeding()) await $this->runSeeder();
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

    // The given flags this run was passed, as arguments.
    private function flags(vec<string> $names): vec<string> {
        return Vec\filter_nulls(
            Vec\map(
                $names,
                $name ==> $this->hasOption($name) ? '--'.$name : null,
            ),
        );
    }
}
