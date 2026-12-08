namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\Str;

/**
 * Laravel's make:job. Workers resolve jobs by a registered name rather
 * than by unserializing an object, so a queued job carries a JOB name, a
 * register() method for the JobQueue and toQueuedCommand() for the bus;
 * the name is the class name in dotted lower case. A --sync job is a class
 * with an async handle().
 */
final class JobMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Job';

    public function getName(): string {
        return 'make:job';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the job already exists',
            ),
            new InputOption(
                'sync',
                null,
                InputOption::VALUE_NONE,
                'Indicates that the job should be synchronous',
            ),
        ]);
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('sync') is nonnull
            ? $this->resolveStubPath('/stubs/job.stub')
            : $this->resolveStubPath('/stubs/job.queued.stub');
    }

    <<__Override>>
    protected function buildClass(string $name): string {
        return Str\replace(
            parent::buildClass($name),
            '{{ jobName }}',
            Str\replace(Str\lowercase(Str\trim($name, '\\')), '\\', '.'),
        );
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Jobs';
    }
}
