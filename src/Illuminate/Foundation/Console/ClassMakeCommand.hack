namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

/**
 * Laravel's make:class. Hack does not call objects, so --invokable adds a
 * handle() method where Laravel adds __invoke().
 */
final class ClassMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Class';

    public function getName(): string {
        return 'make:class';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict[
            'invokable' => OptionType::FLAG,
            'force' => OptionType::FLAG,
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('invokable') is nonnull
            ? $this->resolveStubPath('/stubs/class.invokable.stub')
            : $this->resolveStubPath('/stubs/class.stub');
    }
}
