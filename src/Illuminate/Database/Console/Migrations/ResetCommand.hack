namespace Illuminate\Database\Console\Migrations;

use type Illuminate\Console\Application as Artisan;

// Laravel's migrate:reset over the manifest's migrations (see BaseCommand).
final class ResetCommand extends BaseCommand {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'migrate:reset [--force] [--pretend]',
            0,
            0,
            dict[
                'force' => \Hacklar\OptionType::FLAG,
                'pretend' => \Hacklar\OptionType::FLAG,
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
        if (!await $this->migrator->repositoryExists()) {
            await \HackCompat\Console\Components::warn(
                $this->getOutput(),
                'Migration table not found.',
            );
            return;
        }
        await $this->migrator
            ->setOutput($this->getOutput())
            ->reset($this->getMigrationPaths(), $this->hasOption('pretend'));
    }
}
