namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;

/**
 * Laravel's make:job-middleware. Job middleware here wraps the payload
 * handler JobQueue::register() takes, so handle() receives the payload and
 * the next handler.
 */
final class JobMiddlewareMakeCommand
    extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Middleware';

    public function getName(): string {
        return 'make:job-middleware';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the job middleware already exists',
            ),
        ]);
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/job.middleware.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Jobs\\Middleware';
    }
}
