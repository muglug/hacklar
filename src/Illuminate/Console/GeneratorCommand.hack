namespace Illuminate\Console;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application as Laravel;
use type Hacklar\OptionType;

/**
 * Laravel's base for the make:* commands: it qualifies the class name
 * under the application namespace, fills a stub and writes the class
 * under the application path.
 *
 * Hack differences:
 * - Generated files are .hack files holding one declaration each, and the
 *   stubs are Hack (src/Illuminate/Foundation/Console/stubs). A stub of
 *   the same name under the application's stubs/ directory takes
 *   precedence, as in Laravel (see stub:publish).
 * - The command name, options and type are methods and properties the
 *   subclass declares in place of a signature string. Options are long
 *   options only (--force, not -f).
 * - The root namespace comes from Application::getNamespace(), and is
 *   App\ when the application has no composer.json to read it from.
 * - A new class only joins the HHVM repo after the next build.
 * - The reserved names include Hack's own keywords and type names.
 * - Laravel's handle() returns false when nothing was written; here it
 *   returns whether the class was written, and the exit status is 0 in
 *   both cases, as in Laravel.
 */
abstract class GeneratorCommand
    extends Command
    implements \Illuminate\Contracts\Console\PromptsForMissingInput {
    use Concerns\FindsAvailableModels;

    // The type of class being generated.
    protected string $type = '';

    // Reserved names that cannot be used for generation.
    protected vec<string> $reservedNames = vec[
        '__halt_compiler',
        'abstract',
        'and',
        'array',
        'arraykey',
        'as',
        'async',
        'await',
        'break',
        'callable',
        'case',
        'catch',
        'class',
        'classname',
        'clone',
        'concurrent',
        'const',
        'continue',
        'declare',
        'default',
        'dict',
        'die',
        'do',
        'dynamic',
        'echo',
        'else',
        'elseif',
        'empty',
        'enddeclare',
        'endfor',
        'endforeach',
        'endif',
        'endswitch',
        'endwhile',
        'enum',
        'eval',
        'exit',
        'extends',
        'false',
        'final',
        'finally',
        'fn',
        'for',
        'foreach',
        'function',
        'global',
        'goto',
        'if',
        'implements',
        'include',
        'include_once',
        'inout',
        'instanceof',
        'insteadof',
        'interface',
        'isset',
        'keyset',
        'list',
        'match',
        'mixed',
        'namespace',
        'new',
        'newtype',
        'nonnull',
        'noreturn',
        'num',
        'or',
        'parent',
        'print',
        'private',
        'protected',
        'public',
        'readonly',
        'require',
        'require_once',
        'return',
        'self',
        'shape',
        'static',
        'super',
        'switch',
        'throw',
        'trait',
        'true',
        'try',
        'tuple',
        'type',
        'unset',
        'use',
        'var',
        'vec',
        'where',
        'while',
        'xhp',
        'xor',
        'yield',
        '__CLASS__',
        '__DIR__',
        '__FILE__',
        '__FUNCTION__',
        '__LINE__',
        '__METHOD__',
        '__NAMESPACE__',
        '__TRAIT__',
    ];

    public function __construct(
        protected Filesystem $files,
        protected Laravel $laravel,
    ) {
        $this->setLaravel($laravel);
    }

    // The command name, such as make:class; each generator overrides
    // Command::getName().

    // The stub file for the generator.
    abstract protected function getStub(): string;

    // The options the command accepts, as Laravel's getOptions() lists.
    protected function getOptions(): dict<string, OptionType> {
        return dict[];
    }

    public function register(Application $artisan): void {
        $this->setApplication($artisan);
        $options = $this->getOptions();
        $usage = Vec\map_with_key(
            $options,
            ($name, $kind) ==> $kind === OptionType::FLAG
                ? '[--'.$name.']'
                : '[--'.$name.'='.Str\uppercase($name).']',
        );
        $artisan->options(
            Str\join(Vec\concat(vec[$this->getName(), '[NAME]'], $usage), ' '),
            0,
            1,
            $options,
            async $input ==> {
                await $this->handle($input);
            },
        );
    }

    // Writes the class; false when the name is reserved or the class
    // already exists.
    public async function handle(CommandInput $input): Awaitable<bool> {
        $this->setInput($input);
        await $this->interact($input);

        // First we need to ensure that the given name is not a reserved word
        // and that the class name will actually be valid. If it is not valid
        // we can error now and prevent from polluting the filesystem.
        if ($this->isReservedName($this->getNameInput())) {
            await $this->components->error(
                'The name "'.$this->getNameInput().'" is reserved by Hack.',
            );
            return false;
        }

        $name = $this->qualifyClass($this->getNameInput());

        $path = $this->getPath($name);

        // Next, we will check to see if the class already exists. If it
        // does, we don't want to create the class and overwrite the user's
        // code.
        if (
            $this->option('force') is null &&
            $this->alreadyExists($this->getNameInput())
        ) {
            await $this->components->error($this->type.' already exists.');
            return false;
        }

        $this->makeDirectory($path);

        $this->files->put($path, $this->sortImports($this->buildClass($name)));

        await $this->afterClassCreated($path);

        await $this->components->info(
            Str\format('%s [%s] created successfully.', $this->type, $path),
        );
        return true;
    }

    // Hack-only: the hook CreatesMatchingTest uses, where Laravel checks
    // class_uses_recursive() for the trait.
    protected async function afterClassCreated(
        string $_path,
    ): Awaitable<void> {}

    // The name argument and the options, for PromptsForMissingInput.
    <<__Override>>
    public function getDefinition(): (
        string,
        vec<\HackCompat\Console\InputArgument>,
        vec<\HackCompat\Console\InputOption>,
    ) {
        return tuple(
            $this->getName(),
            vec[
                new \HackCompat\Console\InputArgument(
                    'name',
                    \HackCompat\Console\InputArgument::REQUIRED,
                    'The name of the '.Str\lowercase($this->type),
                ),
            ],
            Vec\map_with_key(
                $this->getOptions(),
                ($name, $kind) ==> new \HackCompat\Console\InputOption(
                    $name,
                    null,
                    $kind === OptionType::FLAG
                        ? \HackCompat\Console\InputOption::VALUE_NONE
                        : \HackCompat\Console\InputOption::VALUE_REQUIRED,
                ),
            ),
        );
    }

    // Parse the class name and format according to the root namespace.
    protected function qualifyClass(string $name): string {
        $name = Str\trim_left($name, '\\/');

        $name = Str\replace($name, '/', '\\');

        $rootNamespace = $this->rootNamespace();

        if (Str\starts_with($name, $rootNamespace)) {
            return $name;
        }

        return $this->qualifyClass(
            $this->getDefaultNamespace(Str\trim($rootNamespace, '\\')).
            '\\'.
            $name,
        );
    }

    // Qualify the given model class base name.
    protected function qualifyModel(string $model): string {
        $model = Str\trim_left($model, '\\/');

        $model = Str\replace($model, '/', '\\');

        $rootNamespace = $this->rootNamespace();

        if (Str\starts_with($model, $rootNamespace)) {
            return $model;
        }

        return \is_dir($this->laravel->path('Models'))
            ? $rootNamespace.'Models\\'.$model
            : $rootNamespace.$model;
    }

    // Get a list of possible model names.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function possibleModels(): vec<string> {
        return $this->findAvailableModels();
    }

    // Get a list of possible event names.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function possibleEvents(): vec<string> {
        $eventPath = $this->laravel->path('Events');

        if (!\is_dir($eventPath)) {
            return vec[];
        }

        return Vec\sort(Vec\map(
            Vec\filter(
                $this->files->files($eventPath),
                $file ==> Str\ends_with($file->getFilename(), '.hack'),
            ),
            $file ==> Str\strip_suffix($file->getFilename(), '.hack'),
        ));
    }

    // Get the default namespace for the class.
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace;
    }

    // Determine if the class already exists.
    protected function alreadyExists(string $rawName): bool {
        return
            $this->files->exists($this->getPath($this->qualifyClass($rawName)));
    }

    // Get the destination class path.
    protected function getPath(string $name): string {
        $name = Str\strip_prefix($name, $this->rootNamespace());

        return $this->laravel->path().'/'.Str\replace($name, '\\', '/').'.hack';
    }

    // Build the directory for the class if necessary.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function makeDirectory(string $path): string {
        if (!$this->files->isDirectory(\dirname($path))) {
            $this->files->makeDirectory(\dirname($path), 0777, true, true);
        }

        return $path;
    }

    // Build the class with the given name.
    protected function buildClass(string $name): string {
        $stub = $this->files->get($this->getStub());

        return
            $this->replaceClass($this->replaceNamespace($stub, $name), $name);
    }

    // Replace the namespace for the given stub. Laravel changes the stub in
    // place and returns $this; Hack has no reference parameters on
    // methods, so the changed stub is returned.
    protected function replaceNamespace(string $stub, string $name): string {
        $searches = vec[
            vec[
                'DummyNamespace',
                'DummyRootNamespace',
                'NamespacedDummyUserModel',
            ],
            vec[
                '{{ namespace }}',
                '{{ rootNamespace }}',
                '{{ namespacedUserModel }}',
            ],
            vec[
                '{{namespace}}',
                '{{rootNamespace}}',
                '{{namespacedUserModel}}',
            ],
        ];

        $replacements = vec[
            $this->getNamespace($name),
            $this->rootNamespace(),
            $this->userProviderModel() ?? '',
        ];
        foreach ($searches as $search) {
            foreach ($search as $index => $placeholder)
                $stub = Str\replace($stub, $placeholder, $replacements[$index]);
        }

        return $stub;
    }

    // Get the full namespace for a given class, without the class name.
    protected function getNamespace(string $name): string {
        $parts = Str\split($name, '\\');
        return Str\trim(
            Str\join(Vec\take($parts, C\count($parts) - 1), '\\'),
            '\\',
        );
    }

    // Replace the class name for the given stub.
    protected function replaceClass(string $stub, string $name): string {
        $class = Str\replace($name, $this->getNamespace($name).'\\', '');

        foreach (vec['DummyClass', '{{ class }}', '{{class}}'] as $placeholder)
            $stub = Str\replace($stub, $placeholder, $class);
        return $stub;
    }

    // Alphabetically sorts the imports for the given stub.
    protected function sortImports(string $stub): string {
        $match =
            Regex\first_match($stub, re"/(?P<imports>(?:^use [^;{]+;$\n?)+)/m");
        if ($match is null) return $stub;

        $imports = Str\trim($match['imports']);
        return Str\replace(
            $stub,
            $imports,
            Str\join(Vec\sort(Str\split($imports, "\n")), "\n"),
        );
    }

    // Get the desired class name from the input.
    protected function getNameInput(): string {
        $name = Str\trim($this->argument(0) ?? '');

        return Str\strip_suffix(Str\strip_suffix($name, '.hack'), '.php');
    }

    // Get the root namespace for the class.
    protected function rootNamespace(): string {
        try {
            return $this->laravel->getNamespace();
        } catch (\RuntimeException $_) {
            return 'App\\';
        }
    }

    // Get the model for the default guard's user provider. Configuration is
    // typed per service here, so this is the application's User model.
    protected function userProviderModel(): ?string {
        return $this->rootNamespace().'Models\\User';
    }

    // Checks whether the given name is reserved.
    protected function isReservedName(string $name): bool {
        $name = Str\lowercase($name);

        return C\any(
            $this->reservedNames,
            $reservedName ==> Str\lowercase($reservedName) === $name,
        );
    }

    // Get the first view directory path from the application configuration.
    protected function viewPath(string $path = ''): string {
        $views = $this->laravel->viewPath();

        return $views.($path !== '' ? \DIRECTORY_SEPARATOR.$path : $path);
    }

    // The resolved stub path: the application's stubs/ copy when it exists,
    // otherwise the framework's.
    protected function resolveStubPath(string $stub): string {
        $customPath = $this->laravel->basePath(Str\trim($stub, '/'));
        return \file_exists($customPath)
            ? $customPath
            : \dirname(__DIR__).'/Foundation/Console'.$stub;
    }

    // The question and placeholder for a missing name.
    <<__Override>>
    protected function promptForMissingArgumentsUsing(
    ): dict<string, Concerns\MissingArgumentPrompt> {
        $placeholders = dict[
            'Cast' => 'E.g. Json',
            'Channel' => 'E.g. OrderChannel',
            'Console command' => 'E.g. SendEmails',
            'Component' => 'E.g. Alert',
            'Controller' => 'E.g. UserController',
            'Event' => 'E.g. PodcastProcessed',
            'Exception' => 'E.g. InvalidOrderException',
            'Factory' => 'E.g. PostFactory',
            'Job' => 'E.g. ProcessPodcast',
            'Listener' => 'E.g. SendPodcastNotification',
            'Mailable' => 'E.g. OrderShipped',
            'Middleware' => 'E.g. EnsureTokenIsValid',
            'Model' => 'E.g. Flight',
            'Notification' => 'E.g. InvoicePaid',
            'Observer' => 'E.g. UserObserver',
            'Policy' => 'E.g. PostPolicy',
            'Provider' => 'E.g. ElasticServiceProvider',
            'Request' => 'E.g. StorePodcastRequest',
            'Resource' => 'E.g. UserResource',
            'Rule' => 'E.g. Uppercase',
            'Scope' => 'E.g. TrendingScope',
            'Seeder' => 'E.g. UserSeeder',
            'Test' => 'E.g. UserTest',
        ];
        return dict[
            'name' => shape(
                'label' =>
                    'What should the '.Str\lowercase($this->type).' be named?',
                'placeholder' => $placeholders[$this->type] ?? '',
            ),
        ];
    }
}
