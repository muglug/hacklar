namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\Str;

/**
 * Laravel's make:enum. Hack enums always have a base type, so an enum
 * without --string or --int is string-backed, where Laravel writes a pure
 * enum.
 */
final class EnumMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Enum';

    public function getName(): string {
        return 'make:enum';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'string',
                's',
                InputOption::VALUE_NONE,
                'Generate a string backed enum.',
            ),
            new InputOption(
                'int',
                'i',
                InputOption::VALUE_NONE,
                'Generate an integer backed enum.',
            ),
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the enum even if the enum already exists',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        if (
            $this->option('string') is nonnull ||
            $this->option('int') is nonnull
        ) {
            return $this->resolveStubPath('/stubs/enum.backed.stub');
        }

        return $this->resolveStubPath('/stubs/enum.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        if (\is_dir($this->laravel->path('Enums')))
            return $rootNamespace.'\\Enums';
        if (\is_dir($this->laravel->path('Enumerations')))
            return $rootNamespace.'\\Enumerations';
        return $rootNamespace;
    }

    // Build the class with the given name.
    <<__Override>>
    protected function buildClass(string $name): string {
        if (
            $this->option('string') is nonnull ||
            $this->option('int') is nonnull
        ) {
            return Str\replace(
                parent::buildClass($name),
                '{{ type }}',
                $this->option('string') is nonnull ? 'string' : 'int',
            );
        }

        return parent::buildClass($name);
    }
}
