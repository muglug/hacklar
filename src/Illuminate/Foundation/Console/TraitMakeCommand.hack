namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

// Laravel's make:trait.
final class TraitMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Trait';

    public function getName(): string {
        return 'make:trait';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict['force' => OptionType::FLAG];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/trait.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        if (\is_dir($this->laravel->path('Concerns')))
            return $rootNamespace.'\\Concerns';
        if (\is_dir($this->laravel->path('Traits')))
            return $rootNamespace.'\\Traits';
        return $rootNamespace;
    }
}
