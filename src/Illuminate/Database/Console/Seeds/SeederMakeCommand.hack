namespace Illuminate\Database\Console\Seeds;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\Str;

/**
 * Laravel's make:seeder: a Seeder subclass from the stub, written under
 * database/seeders (or database/seeds when that directory exists) in the
 * Database\Seeders namespace. Generated files are .hack files.
 */
final class SeederMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Seeder';

    public function getName(): string {
        return 'make:seeder';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                null,
                InputOption::VALUE_NONE,
                'Create the class even if the '.
                \HH\Lib\Str\lowercase($this->type).
                ' already exists',
            ),
        ];
    }

    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/seeder.stub');
    }

    // The application's stubs/ copy when it exists, otherwise this one.
    <<__Override>>
    protected function resolveStubPath(string $stub): string {
        $customPath = $this->laravel->basePath(Str\trim($stub, '/'));
        return \is_file($customPath) ? $customPath : __DIR__.$stub;
    }

    <<__Override>>
    protected function getPath(string $name): string {
        $name = Str\replace(
            \Illuminate\Support\Str::replaceFirst(
                $this->rootNamespace(),
                '',
                $name,
            ),
            '\\',
            '/',
        );
        if (\is_dir($this->laravel->databasePath().'/seeds'))
            return $this->laravel->databasePath().'/seeds/'.$name.'.hack';
        return $this->laravel->databasePath().'/seeders/'.$name.'.hack';
    }

    <<__Override>>
    protected function rootNamespace(): string {
        return 'Database\\Seeders\\';
    }
}
