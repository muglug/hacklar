namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Support\Str as Strings;

/**
 * Laravel's make:view. Blade is not ported, so a view is an XHP class in
 * a .hack file under the view path: users.index becomes
 * resources/views/users/index.hack declaring App\Views\Users\index.
 * Hyphens in the last segment become underscores in the class name.
 * Register the class with the view registry's xhp() to render it by name.
 * Laravel's --extension option is left out, and the stub has no
 * inspiring quote.
 */
final class ViewMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'View';

    public function getName(): string {
        return 'make:view';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the view even if the view already exists',
            ),
        ]);
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Build the view class.
    <<__Override>>
    protected function buildClass(string $name): string {
        return Str\replace_every(
            $this->files->get($this->getStub()),
            dict[
                '{{ namespace }}' => $this->viewNamespace(),
                '{{ class }}' => $this->viewClassName(),
                '{{ name }}' => $this->viewName(),
            ],
        );
    }

    // Get the destination view path.
    <<__Override>>
    protected function getPath(string $name): string {
        return $this->viewPath($this->getNameInput().'.hack');
    }

    // Determine if the view already exists.
    <<__Override>>
    protected function alreadyExists(string $rawName): bool {
        return $this->files->exists($this->getPath($rawName));
    }

    // Get the desired view name from the input. As in Laravel, a .php
    // suffix is not chopped: it is a path segment (foo.php is foo/php).
    <<__Override>>
    protected function getNameInput(): string {
        $name = Str\strip_suffix(Str\trim($this->argument(0) ?? ''), '.hack');

        return Str\replace_every($name, dict['\\' => '/', '.' => '/']);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/view.stub');
    }

    // Hack-only: the view's segments.
    private function segments(): vec<string> {
        return Str\split($this->getNameInput(), '/');
    }

    // Hack-only: the namespace of the view's XHP class.
    private function viewNamespace(): string {
        $directories =
            Vec\take($this->segments(), C\count($this->segments()) - 1);
        return Str\join(
            Vec\concat(
                vec[Str\trim($this->rootNamespace(), '\\'), 'Views'],
                Vec\map($directories, $part ==> Strings::studly($part)),
            ),
            '\\',
        );
    }

    // Hack-only: the view's XHP class name.
    private function viewClassName(): string {
        $segments = $this->segments();
        return Str\replace($segments[C\count($segments) - 1], '-', '_');
    }

    // Hack-only: the view name, in dot notation.
    private function viewName(): string {
        return Str\lowercase(Str\replace($this->getNameInput(), '/', '.'));
    }

    // Get the destination test case path.
    protected function getTestPath(): string {
        return $this->laravel->basePath(
            Str\replace(
                Str\replace($this->testClassFullyQualifiedName(), '\\', '/'),
                'Tests/Feature',
                'tests/Feature',
            ).
            'Test.hack',
        );
    }

    // Create the matching test case if requested.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    <<__Override>>
    protected async function handleTestCreation(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $path,
    ): Awaitable<bool> {
        if ($this->option('test') is null) {
            return false;
        }

        $contents = Str\replace_every(
            $this->files->get($this->getTestStub()),
            dict[
                '{{ namespace }}' => $this->testNamespace(),
                '{{ class }}' => $this->testClassName(),
                '{{ name }}' => $this->viewName(),
                '{{ namespacedView }}' =>
                    $this->viewNamespace().'\\'.$this->viewClassName(),
                '{{ view }}' => $this->viewClassName(),
            ],
        );

        $path = $this->getTestPath();
        $this->files->ensureDirectoryExists(\dirname($path), 0755, true);
        $this->files->put($path, $contents);

        await $this->components
            ->info(Str\format('%s [%s] created successfully.', 'Test', $path));

        return true;
    }

    // Get the namespace for the test.
    protected function testNamespace(): string {
        return Strings::beforeLast($this->testClassFullyQualifiedName(), '\\');
    }

    // Get the class name for the test.
    protected function testClassName(): string {
        $parts = Str\split($this->testClassFullyQualifiedName(), '\\');
        return $parts[C\count($parts) - 1].'Test';
    }

    // Get the class fully qualified name for the test.
    protected function testClassFullyQualifiedName(): string {
        $name = Str\lowercase($this->getNameInput());
        $namespaced = Str\join(
            Vec\map(
                Str\split($name, '/'),
                $part ==> Str\join(
                    Vec\map(
                        Str\split(
                            Str\replace_every(
                                $part,
                                dict['-' => ' ', '_' => ' '],
                            ),
                            ' ',
                        ),
                        $word ==> Strings::ucfirst($word),
                    ),
                    '',
                ),
            ),
            '\\',
        );

        return 'Tests\\Feature\\View\\'.$namespaced;
    }

    // Get the test stub file for the generator.
    protected function getTestStub(): string {
        return $this->resolveStubPath('/stubs/view.test.stub');
    }
}
