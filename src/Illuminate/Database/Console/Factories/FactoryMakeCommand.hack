namespace Illuminate\Database\Console\Factories;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str};

/**
 * Laravel's make:factory. It writes a Factory<TModel> subclass into
 * database/factories with the typed definition() and the modelName() the
 * typed factory needs. The model comes from --model, or is guessed from
 * the factory name: the App\Models class when it exists, otherwise
 * App\Models\Model as in Laravel.
 */
final class FactoryMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Factory';

    public function getName(): string {
        return 'make:factory';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                null,
                InputOption::VALUE_NONE,
                'Create the class even if the '.
                \HH\Lib\Str\lowercase($this->type).
                ' already exists',
            ),
            new InputOption(
                'model',
                'm',
                InputOption::VALUE_REQUIRED,
                'The name of the model',
            ),
        ];
    }

    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/factory.stub');
    }

    // The application's stubs/ copy when it exists, otherwise this one.
    <<__Override>>
    protected function resolveStubPath(string $stub): string {
        $customPath = $this->laravel->basePath(Str\trim($stub, '/'));
        return \file_exists($customPath) ? $customPath : __DIR__.$stub;
    }

    <<__Override>>
    protected function buildClass(string $name): string {
        $factory = self::classBasename(
            Str\uppercase(Str\slice(Str\replace($name, 'Factory', ''), 0, 1)).
            Str\slice(Str\replace($name, 'Factory', ''), 1),
        );
        $model = $this->option('model');
        $namespaceModel = $model is nonnull && $model !== ''
            ? $this->qualifyModel($model)
            : $this->qualifyModel($this->guessModelName($name));
        $namespace = $this->getNamespace(
            \Illuminate\Support\Str::replaceFirst(
                $this->rootNamespace(),
                'Database\\Factories\\',
                $this->qualifyClass($this->getNameInput()),
            ),
        );
        return Str\replace_every(
            parent::buildClass($name),
            dict[
                '{{ factoryNamespace }}' => $namespace,
                'NamespacedDummyModel' => $namespaceModel,
                '{{ namespacedModel }}' => $namespaceModel,
                '{{namespacedModel}}' => $namespaceModel,
                'DummyModel' => self::classBasename($namespaceModel),
                '{{ model }}' => self::classBasename($namespaceModel),
                '{{model}}' => self::classBasename($namespaceModel),
                '{{ factory }}' => $factory,
                '{{factory}}' => $factory,
            ],
        );
    }

    <<__Override>>
    protected function getPath(string $name): string {
        $name = Str\strip_prefix($name, $this->rootNamespace());
        if (!Str\ends_with($name, 'Factory')) $name .= 'Factory';
        return $this->laravel->databasePath().
            '/factories/'.
            Str\replace($name, '\\', '/').
            '.hack';
    }

    protected function guessModelName(string $name): string {
        $name = Str\strip_suffix($name, 'Factory');
        $modelName = $this->qualifyModel(
            \Illuminate\Support\Str::after($name, $this->rootNamespace()),
        );
        if (\class_exists($modelName)) return $modelName;
        if (\is_dir($this->laravel->path('Models/')))
            return $this->rootNamespace().'Models\\Model';
        return $this->rootNamespace().'Model';
    }

    private static function classBasename(string $class): string {
        return C\lastx(Str\split($class, '\\'));
    }
}
