namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

/**
 * Laravel's make:provider. Providers are listed in code here (for example
 * withProviders()), so the new provider is not added to a
 * bootstrap/providers.php file as Laravel does.
 */
final class ProviderMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Provider';

    public function getName(): string {
        return 'make:provider';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict['force' => OptionType::FLAG];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/provider.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Providers';
    }
}
