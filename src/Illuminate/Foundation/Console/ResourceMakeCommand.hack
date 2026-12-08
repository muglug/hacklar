namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type Hacklar\OptionType;

/**
 * Laravel's make:resource. A resource declares the type it wraps as its
 * TResource type constant (mixed in the stub). JSON:API resources are not
 * ported, so --json-api is left out.
 */
final class ResourceMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Resource';

    public function getName(): string {
        return 'make:resource';
    }

    <<__Override>>
    protected function getOptions(): dict<string, OptionType> {
        return dict[
            'force' => OptionType::FLAG,
            'collection' => OptionType::FLAG,
        ];
    }

    // Execute the console command.
    <<__Override>>
    public async function handle(
        \Illuminate\Console\CommandInput $input,
    ): Awaitable<bool> {
        $this->type =
            $this->collection($input) ? 'Resource collection' : 'Resource';

        return await parent::handle($input);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->collection()
            ? $this->resolveStubPath('/stubs/resource-collection.stub')
            : $this->resolveStubPath('/stubs/resource.stub');
    }

    // Determine if the command is generating a resource collection.
    protected function collection(
        ?\Illuminate\Console\CommandInput $input = null,
    ): bool {
        $flag = $input is null
            ? $this->option('collection') is nonnull
            : $input->flag('collection');
        $name = $input is null
            ? $this->getNameInput()
            : ($input->arguments[0] ?? '');
        return $flag || Str\ends_with($name, 'Collection');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Http\\Resources';
    }
}
