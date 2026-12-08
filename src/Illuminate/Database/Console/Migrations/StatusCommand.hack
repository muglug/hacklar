namespace Illuminate\Database\Console\Migrations;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type HackCompat\Console\Components;

/**
 * Laravel's migrate:status over the manifest's migrations (see
 * BaseCommand). --pending is a flag: Laravel's optional value, returned as
 * the exit code when migrations are pending, is not offered.
 */
final class StatusCommand extends BaseCommand {
    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'migrate:status [--pending]',
            0,
            0,
            dict['pending' => \Hacklar\OptionType::FLAG],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        if (!await $this->migrator->repositoryExists())
            $this->fail('Migration table not found.');
        $repository = $this->migrator->getRepository();
        $ran = await $repository->getRan();
        $batches = await $repository->getMigrationBatches();
        $pending = $this->hasOption('pending');
        $migrations = $this->getStatusFor($ran, $batches);
        if ($pending)
            $migrations = Vec\filter(
                $migrations,
                $migration ==> Str\contains($migration[1], 'Pending'),
            );
        $output = $this->getOutput();
        if (!C\is_empty($migrations)) {
            await $this->newLine();
            await Components::twoColumnDetail(
                $output,
                'Migration name',
                'Batch / Status',
            );
            foreach ($migrations as list($name, $status))
                await Components::twoColumnDetail($output, $name, $status);
            await $this->newLine();
        } else if ($pending) {
            await Components::info($output, 'No pending migrations');
        } else {
            await Components::info($output, 'No migrations found');
        }
    }

    // Each migration's ID and status: its batch and Ran, Skipped, or
    // Pending.
    protected function getStatusFor(
        vec<string> $ran,
        dict<string, int> $batches,
    ): vec<(string, string)> {
        $ran = keyset($ran);
        $hasPending = false;
        $statuses = vec[];
        foreach ($this->getMigrationPaths() as $migration) {
            $name = $migration['id'];
            $shouldRun = $migration['should_run'] ?? null;
            if (C\contains_key($ran, $name)) {
                $status = '['.($batches[$name] ?? 1).'] Ran';
            } else if (!$hasPending && $shouldRun is nonnull && !$shouldRun()) {
                $status = 'Skipped';
            } else {
                $hasPending = true;
                $status = 'Pending';
            }
            $statuses[] = tuple($name, $status);
        }
        return $statuses;
    }
}
