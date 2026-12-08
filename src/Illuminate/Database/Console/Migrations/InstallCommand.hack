namespace Illuminate\Database\Console\Migrations;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Migrations\MigrationRepositoryInterface;

// Laravel's migrate:install: creates the migration ledger table.
final class InstallCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected MigrationRepositoryInterface $repository,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'migrate:install [--database=NAME]',
            0,
            0,
            dict['database' => \Hacklar\OptionType::VALUE],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $this->repository->setSource($this->option('database'));
        if (!await $this->repository->repositoryExists())
            await $this->repository->createRepository();
        await \HackCompat\Console\Components::info(
            $this->getOutput(),
            'Migration table created successfully.',
        );
    }
}
