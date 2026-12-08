namespace Illuminate\Foundation\Console;

use type Hacklar\OptionType;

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
    protected function getOptions(): dict<string, OptionType> {
        return dict[
            'force' => OptionType::FLAG,
            'inbound' => OptionType::FLAG,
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
