namespace Illuminate\Routing\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Regex, Str};

/**
 * Laravel's make:controller. Controllers here extend
 * Illuminate\Routing\Controller (through the application's base
 * App\Http\Controllers\Controller when it exists; Laravel drops the
 * "extends Controller" instead), and every action takes the request and
 * returns Awaitable<Response>, as typed controller actions are
 * (function(T, Request): Awaitable<Response>). Hack cannot inject route
 * models as method arguments, so the model stubs read the bound model
 * from the request's route. Invokable controllers implement
 * Hacklar\InvokableController, whose method is invoke().
 *
 * Left out: the model-generation prompt when --model or --parent names a
 * missing model (the stub references the model either way), --requests
 * (form requests are typed FormRequest<T> objects rather than Request
 * subclasses, so they are not action parameters), the short option
 * aliases, and the interactive controller-type prompt.
 */
final class ControllerMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Controller';

    public function getName(): string {
        return 'make:controller';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'api',
                null,
                InputOption::VALUE_NONE,
                'Exclude the create and edit methods from the controller',
            ),
            new InputOption(
                'type',
                null,
                InputOption::VALUE_REQUIRED,
                'Manually specify the controller stub file to use',
            ),
            new InputOption(
                'force',
                null,
                InputOption::VALUE_NONE,
                'Create the class even if the controller already exists',
            ),
            new InputOption(
                'invokable',
                'i',
                InputOption::VALUE_NONE,
                'Generate a single method, invokable controller class',
            ),
            new InputOption(
                'model',
                'm',
                InputOption::VALUE_OPTIONAL,
                'Generate a resource controller for the given model',
            ),
            new InputOption(
                'parent',
                'p',
                InputOption::VALUE_OPTIONAL,
                'Generate a nested resource controller class',
            ),
            new InputOption(
                'resource',
                'r',
                InputOption::VALUE_NONE,
                'Generate a resource controller class',
            ),
            new InputOption(
                'singleton',
                's',
                InputOption::VALUE_NONE,
                'Generate a singleton resource controller class',
            ),
            new InputOption(
                'creatable',
                null,
                InputOption::VALUE_NONE,
                'Indicate that a singleton resource should be creatable',
            ),
        ]);
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        $stub = null;
        $type = $this->option('type');

        if ($type is nonnull) {
            $stub = '/stubs/controller.'.$type.'.stub';
        } else if ($this->option('parent') is nonnull) {
            $stub = $this->option('singleton') is nonnull
                ? '/stubs/controller.nested.singleton.stub'
                : '/stubs/controller.nested.stub';
        } else if ($this->option('model') is nonnull) {
            $stub = '/stubs/controller.model.stub';
        } else if ($this->option('invokable') is nonnull) {
            $stub = '/stubs/controller.invokable.stub';
        } else if ($this->option('singleton') is nonnull) {
            $stub = '/stubs/controller.singleton.stub';
        } else if ($this->option('resource') is nonnull) {
            $stub = '/stubs/controller.stub';
        }

        if ($this->option('api') is nonnull && $stub is null) {
            $stub = '/stubs/controller.api.stub';
        } else if (
            $this->option('api') is nonnull &&
            $stub is nonnull &&
            $this->option('invokable') is null
        ) {
            $stub = Str\replace($stub, '.stub', '.api.stub');
        }

        return $this->resolveStubPath($stub ?? '/stubs/controller.plain.stub');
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
        return $rootNamespace.'\\Http\\Controllers';
    }

    // Build the class with the given name. Laravel's replacements remove
    // the base controller import or the "extends Controller"; here the
    // class extends the framework's Controller when the application has
    // no base controller, and a base controller named Controller is
    // abstract.
    <<__Override>>
    protected function buildClass(string $name): string {
        $rootNamespace = $this->rootNamespace();
        $controllerNamespace = $this->getNamespace($name);

        $replace = dict[];

        $parent = $this->option('parent');
        if ($parent is nonnull)
            $replace = $this->buildParentReplacements($parent);

        $model = $this->option('model');
        if ($model is nonnull)
            $replace = $this->buildModelReplacements($replace, $model);

        if ($this->option('creatable') is nonnull)
            $replace["throw new \\Hacklar\\HttpError(404, 'Not Found');"] =
                'return new Response();';

        $baseImport =
            'use type '.$rootNamespace."Http\\Controllers\\Controller;\n";
        $baseControllerExists = \file_exists(
            $this->getPath($rootNamespace.'Http\\Controllers\\Controller'),
        );
        $class = Str\replace($name, $controllerNamespace.'\\', '');
        if ($class === 'Controller') {
            $replace[$baseImport] = '';
            $replace['final class Controller extends Controller'] =
                'abstract class Controller extends \\Illuminate\\Routing\\Controller';
        } else if ($baseControllerExists) {
            $replace['use type '.$controllerNamespace."\\Controller;\n"] = '';
        } else {
            $replace[$baseImport] =
                "use type Illuminate\\Routing\\Controller;\n";
        }

        return Str\replace_every(parent::buildClass($name), $replace);
    }

    // Build the replacements for a parent controller.
    protected function buildParentReplacements(
        string $parent,
    ): dict<string, string> {
        $parentModelClass = $this->parseModel($parent);
        $base = self::classBasename($parentModelClass);
        $variable = Str\lowercase(Str\slice($base, 0, 1)).Str\slice($base, 1);

        return dict[
            'ParentDummyFullModelClass' => $parentModelClass,
            '{{ namespacedParentModel }}' => $parentModelClass,
            '{{namespacedParentModel}}' => $parentModelClass,
            'ParentDummyModelClass' => $base,
            '{{ parentModel }}' => $base,
            '{{parentModel}}' => $base,
            'ParentDummyModelVariable' => $variable,
            '{{ parentModelVariable }}' => $variable,
            '{{parentModelVariable}}' => $variable,
        ];
    }

    // Build the model replacement values.
    protected function buildModelReplacements(
        dict<string, string> $replace,
        string $model,
    ): dict<string, string> {
        $modelClass = $this->parseModel($model);
        $base = self::classBasename($modelClass);
        $variable = Str\lowercase(Str\slice($base, 0, 1)).Str\slice($base, 1);

        $replace['DummyFullModelClass'] = $modelClass;
        $replace['{{ namespacedModel }}'] = $modelClass;
        $replace['{{namespacedModel}}'] = $modelClass;
        $replace['DummyModelClass'] = $base;
        $replace['{{ model }}'] = $base;
        $replace['{{model}}'] = $base;
        $replace['DummyModelVariable'] = $variable;
        $replace['{{ modelVariable }}'] = $variable;
        $replace['{{modelVariable}}'] = $variable;
        return $replace;
    }

    // Get the fully-qualified model class name.
    protected function parseModel(string $model): string {
        if (Regex\matches($model, re'/[^A-Za-z0-9_\/\\\\]/'))
            throw new \InvalidArgumentException(
                'Model name contains invalid characters.',
            );

        return $this->qualifyModel($model);
    }

    private static function classBasename(string $class): string {
        $parts = Str\split(Str\trim($class, '\\'), '\\');
        return $parts[C\count($parts) - 1];
    }
}
