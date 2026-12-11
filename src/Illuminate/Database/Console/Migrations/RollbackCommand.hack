namespace Illuminate\Database\Console\Migrations;

use type Illuminate\Console\Application as Artisan;

// Laravel's migrate:rollback over the manifest's migrations (see
// BaseCommand).
final class RollbackCommand extends BaseCommand {
    use \Illuminate\Console\ConfirmableTrait;
    use \Illuminate\Console\Prohibitable;

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'migrate:rollback [--force] [--pretend] [--step=N] [--batch=N]',
            0,
            0,
            dict[
                'force' => \Hacklar\OptionType::FLAG,
                'pretend' => \Hacklar\OptionType::FLAG,
                'step' => \Hacklar\OptionType::VALUE,
                'batch' => \Hacklar\OptionType::VALUE,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle(
                    $input->integerBetween('step', 0, 0, \PHP_INT_MAX),
                    $input->integerBetween('batch', 0, 0, \PHP_INT_MAX),
                );
            },
        );
    }

    public async function handle(
        int $step = 0,
        int $batch = 0,
    ): Awaitable<void> {
        if (await $this->isProhibited())
            throw new \Hacklar\CommandFailed('', 1);
        $confirmed = await $this->confirmToProceed();
        if (!$confirmed) throw new \Hacklar\CommandFailed('', 1);
        await $this->migrator
            ->setOutput($this->getOutput())
            ->rollback(
                $this->getMigrationPaths(),
                shape(
                    'pretend' => $this->hasOption('pretend'),
                    'step' => $step,
                    'batch' => $batch,
                ),
            );
    }
}
