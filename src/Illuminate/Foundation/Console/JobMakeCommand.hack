namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type Hacklar\OptionType;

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
    protected function getOptions(): dict<string, OptionType> {
        return $this->addTestOptions(dict[
            'force' => OptionType::FLAG,
            'sync' => OptionType::FLAG,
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
