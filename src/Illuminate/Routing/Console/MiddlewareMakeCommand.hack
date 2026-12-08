namespace Illuminate\Routing\Console;

use namespace HH\Lib\Str;
use type Hacklar\OptionType;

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
    protected function getOptions(): dict<string, OptionType> {
        return $this->addTestOptions(dict['force' => OptionType::FLAG]);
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
