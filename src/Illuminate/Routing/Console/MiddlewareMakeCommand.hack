namespace Illuminate\Routing\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\Str;

/**
 * Laravel's make:middleware. Route middleware here is a closure over the
 * request and the next handler (HackCompat\Middleware), so the generated
 * class's handle() takes a HackCompat\Handler where Laravel's takes a
 * Closure, and returns Awaitable<Response>.
 */
final class MiddlewareMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Middleware';

    public function getName(): string {
        return 'make:middleware';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'force',
                null,
                InputOption::VALUE_NONE,
                'Create the class even if the '.
                \HH\Lib\Str\lowercase($this->type).
                ' already exists',
            ),
        ]);
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/middleware.stub');
    }

    // Resolve the fully-qualified path to the stub.
    <<__Override>>
    protected function resolveStubPath(string $stub): string {
        $customPath = $this->laravel->basePath(Str\trim($stub, '/'));
        return \file_exists($customPath) ? $customPath : __DIR__.$stub;
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Http\\Middleware';
    }
}
