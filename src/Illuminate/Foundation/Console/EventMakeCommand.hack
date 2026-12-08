namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

/**
 * Laravel's make:event. Events here are plain classes dispatched through
 * a typed Illuminate\Events\Dispatcher, so the stub has no broadcasting
 * or serialization traits.
 */
final class EventMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Event';

    public function getName(): string {
        return 'make:event';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict['force' => OptionType::FLAG];
    }

    // Determine if the class already exists.
    <<__Override>>
    protected function alreadyExists(string $rawName): bool {
        return \class_exists($this->qualifyClass($rawName)) ||
            parent::alreadyExists($rawName);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/event.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Events';
    }
}
