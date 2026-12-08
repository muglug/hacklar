namespace Illuminate\Database\Console\Seeds;

use namespace HH\Lib\Str;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Filesystem\Filesystem;

/**
 * Laravel's make:seeder, without the GeneratorCommand base: it writes a
 * Seeder subclass from the stub into the constructor's directory and
 * namespace. --force overwrites an existing seeder.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class SeederMakeCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected Filesystem $files,
        protected string $path,
        protected string $namespace = 'Database\\Seeders',
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'make:seeder NAME [--force]',
            1,
            1,
            dict['force' => \Hacklar\OptionType::FLAG],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $name =
            \Illuminate\Support\Str::studly(Str\trim($this->argument(0) ?? ''));
        $path = $this->getPath($name);
        if (!$this->hasOption('force') && $this->files->exists($path)) {
            await \HackCompat\Console\Components::error(
                $this->getOutput(),
                'Seeder already exists.',
            );
            return;
        }
        $this->files->ensureDirectoryExists(\dirname($path));
        $this->files->put($path, $this->buildClass($name));
        await \HackCompat\Console\Components::info(
            $this->getOutput(),
            Str\format('Seeder [%s] created successfully.', $path),
        );
    }

    protected function getStub(): string {
        return __DIR__.'/stubs/seeder.stub';
    }

    protected function getPath(string $name): string {
        return $this->path.'/'.$name.'.hack';
    }

    protected function buildClass(string $name): string {
        return Str\replace_every(
            $this->files->get($this->getStub()),
            dict['{{ namespace }}' => $this->namespace, '{{ class }}' => $name],
        );
    }
}
