namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;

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
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'invokable',
                'i',
                InputOption::VALUE_NONE,
                'Generate a single method, invokable class',
            ),
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the class already exists',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('invokable') is nonnull
            ? $this->resolveStubPath('/stubs/class.invokable.stub')
            : $this->resolveStubPath('/stubs/class.stub');
    }
}
