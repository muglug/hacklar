namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str};

/**
 * Laravel's make:command. A command registers its name, usage and typed
 * handler with the console application, so the stub holds the signature
 * and description as constants and a register() method in place of
 * Laravel's Signature and Description attributes.
 */
final class ConsoleMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Console command';

    public function getName(): string {
        return 'make:command';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the console command already exists',
            ),
            new InputOption(
                'command',
                null,
                InputOption::VALUE_REQUIRED,
                'The terminal command that will be used to invoke the class',
            ),
        ]);
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Replace the class name for the given stub.
    <<__Override>>
    protected function replaceClass(string $stub, string $name): string {
        $stub = parent::replaceClass($stub, $name);
        $command = $this->option('command');
        if ($command is null || $command === '') {
            $parts = Str\split($name, '\\');
            $command = 'app:'.
                \Illuminate\Support\Str::kebab($parts[C\count($parts) - 1]);
        }

        return Str\replace_every($stub, dict[
            'dummy:command' => $command,
            '{{ command }}' => $command,
        ]);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/console.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Console\\Commands';
    }
}
