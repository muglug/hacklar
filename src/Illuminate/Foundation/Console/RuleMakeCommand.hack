namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;

/**
 * Laravel's make:rule. An --implicit rule implements
 * HackCompat\Validation\HasImplicitFlag, where Laravel reads a public
 * $implicit property.
 */
final class RuleMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Rule';

    public function getName(): string {
        return 'make:rule';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'implicit',
                'i',
                InputOption::VALUE_NONE,
                'Generate an implicit rule',
            ),
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the rule already exists',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('implicit') is nonnull
            ? $this->resolveStubPath('/stubs/rule.implicit.stub')
            : $this->resolveStubPath('/stubs/rule.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Rules';
    }
}
