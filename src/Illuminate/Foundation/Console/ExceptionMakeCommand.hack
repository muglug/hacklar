namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;

// Laravel's make:exception.
final class ExceptionMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Exception';

    public function getName(): string {
        return 'make:exception';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the exception already exists',
            ),
            new InputOption(
                'render',
                null,
                InputOption::VALUE_NONE,
                'Create the exception with an empty render method',
            ),
            new InputOption(
                'report',
                null,
                InputOption::VALUE_NONE,
                'Create the exception with an empty report method',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        $render = $this->option('render') is nonnull;
        $report = $this->option('report') is nonnull;
        if ($render) {
            return $report
                ? $this->resolveStubPath('/stubs/exception-render-report.stub')
                : $this->resolveStubPath('/stubs/exception-render.stub');
        }

        return $report
            ? $this->resolveStubPath('/stubs/exception-report.stub')
            : $this->resolveStubPath('/stubs/exception.stub');
    }

    // Determine if the class already exists.
    <<__Override>>
    protected function alreadyExists(string $rawName): bool {
        return \class_exists($this->qualifyClass($rawName)) ||
            parent::alreadyExists($rawName);
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Exceptions';
    }
}
