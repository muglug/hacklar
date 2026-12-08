namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

// Laravel's make:exception.
final class ExceptionMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Exception';

    public function getName(): string {
        return 'make:exception';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict[
            'force' => OptionType::FLAG,
            'render' => OptionType::FLAG,
            'report' => OptionType::FLAG,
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
