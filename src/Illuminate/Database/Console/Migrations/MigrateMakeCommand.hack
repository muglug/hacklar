namespace Illuminate\Database\Console\Migrations;

use namespace HH\Lib\Str;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Migrations\MigrationCreator;

/**
 * Laravel's make:migration. The creator writes a manifest migration (see
 * MigrationCreator) into the constructor's directory, or --path; register
 * an afterCreate() hook on the creator to refresh the manifest. --realpath
 * is accepted, as paths are used as given.
 */
final class MigrateMakeCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected MigrationCreator $creator,
        protected string $migrationPath,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'make:migration NAME [--create=TABLE] [--table=TABLE] [--path=PATH] [--realpath] [--fullpath]',
            1,
            1,
            dict[
                'create' => \Hacklar\OptionType::VALUE,
                'table' => \Hacklar\OptionType::VALUE,
                'path' => \Hacklar\OptionType::VALUE,
                'realpath' => \Hacklar\OptionType::FLAG,
                'fullpath' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $name =
            \Illuminate\Support\Str::snake(Str\trim($this->argument(0) ?? ''));
        $table = $this->option('table');
        $create = $this->option('create');
        $creates = $create is nonnull;
        if ($table is null && $create is nonnull) $table = $create;
        if ($table is null) {
            $guess = TableGuesser::guess($name);
            if ($guess is nonnull) list($table, $creates) = $guess;
        }
        await $this->writeMigration($name, $table, $creates);
    }

    protected async function writeMigration(
        string $name,
        ?string $table,
        bool $create,
    ): Awaitable<void> {
        $file = $this->creator
            ->create($name, $this->getMigrationPath(), $table, $create);
        await \HackCompat\Console\Components::info(
            $this->getOutput(),
            Str\format('Migration [%s] created successfully.', $file),
        );
    }

    protected function getMigrationPath(): string {
        return $this->option('path') ?? $this->migrationPath;
    }
}
