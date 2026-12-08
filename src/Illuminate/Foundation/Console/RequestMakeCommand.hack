namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

/**
 * Laravel's make:request. FormRequest is generic over its validated
 * input, and validate() returns that input where Laravel's rules()
 * returns rule strings.
 */
final class RequestMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Request';

    public function getName(): string {
        return 'make:request';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict['force' => OptionType::FLAG];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/request.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Http\\Requests';
    }
}
