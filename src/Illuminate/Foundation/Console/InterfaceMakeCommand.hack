namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;

// Laravel's make:interface.
final class InterfaceMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Interface';

    public function getName(): string {
        return 'make:interface';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the interface even if the interface already exists',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/interface.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        if (\is_dir($this->laravel->path('Contracts')))
            return $rootNamespace.'\\Contracts';
        if (\is_dir($this->laravel->path('Interfaces')))
            return $rootNamespace.'\\Interfaces';
        return $rootNamespace;
    }
}
