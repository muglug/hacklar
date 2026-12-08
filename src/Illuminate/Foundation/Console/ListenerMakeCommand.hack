namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str};

/**
 * Laravel's make:listener. Listeners are registered on the event's typed
 * dispatcher, so the stub says how to register it; a queued listener
 * carries the job name the dispatcher's listenQueued() needs. Laravel's
 * prompt for the event is left out.
 */
final class ListenerMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Listener';

    public function getName(): string {
        return 'make:listener';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'event',
                'e',
                InputOption::VALUE_REQUIRED,
                'The event class being listened for',
            ),
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the listener already exists',
            ),
            new InputOption(
                'queued',
                null,
                InputOption::VALUE_NONE,
                'Indicates the event listener should be queued',
            ),
        ]);
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Build the class with the given name.
    <<__Override>>
    protected function buildClass(string $name): string {
        $event = $this->option('event') ?? '';

        if (
            !C\any(
                vec[$this->rootNamespace(), 'Illuminate', '\\'],
                $prefix ==> Str\starts_with($event, $prefix),
            )
        ) {
            $event = $this->rootNamespace().
                'Events\\'.
                Str\replace($event, '/', '\\');
        }

        $parts = Str\split($event, '\\');
        $stub = Str\replace(
            parent::buildClass($name),
            '{{ event }}',
            $parts[C\count($parts) - 1],
        );

        $stub = Str\replace(
            $stub,
            '{{ jobName }}',
            Str\replace(Str\lowercase(Str\trim($name, '\\')), '\\', '.'),
        );

        return
            Str\replace($stub, '{{ eventNamespace }}', Str\trim($event, '\\'));
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        $event = $this->option('event') is nonnull;
        if ($this->option('queued') is nonnull) {
            return $event
                ? $this->resolveStubPath('/stubs/listener.typed.queued.stub')
                : $this->resolveStubPath('/stubs/listener.queued.stub');
        }

        return $event
            ? $this->resolveStubPath('/stubs/listener.typed.stub')
            : $this->resolveStubPath('/stubs/listener.stub');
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
        return $rootNamespace.'\\Listeners';
    }
}
