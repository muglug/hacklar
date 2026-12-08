namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

// Laravel's make:interface.
final class InterfaceMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Interface';

    public function getName(): string {
        return 'make:interface';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict['force' => OptionType::FLAG];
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
