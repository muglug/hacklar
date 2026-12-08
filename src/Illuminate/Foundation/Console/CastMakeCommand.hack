namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;

/**
 * Laravel's make:cast. Casts implement the generic CastsAttributes over
 * the stored and cast types (string to string in the stub). Hack has no
 * CastsInboundAttributes, so an --inbound cast is a CastsAttributes whose
 * get() returns the stored value.
 */
final class CastMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Cast';

    public function getName(): string {
        return 'make:cast';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the cast already exists',
            ),
            new InputOption(
                'inbound',
                null,
                InputOption::VALUE_NONE,
                'Generate an inbound cast class',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('inbound') is nonnull
            ? $this->resolveStubPath('/stubs/cast.inbound.stub')
            : $this->resolveStubPath('/stubs/cast.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Casts';
    }
}
