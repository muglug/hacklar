namespace Illuminate\Database\Console;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Console\Components;
use type HackCompat\Database\EloquentModel;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Eloquent\{ModelInfo, ModelInspector};

/**
 * Laravel's model:show. Laravel finds the model class by name under the
 * application namespace; here the models are registered by name (and are
 * also found by class name). The database connections come from the
 * DatabaseManager as for the other inspection commands, and models are
 * built on Model's connection resolver. The CLI output has no colors and
 * the missing-model prompt is left out.
 */
final class ShowModelCommand extends DatabaseInspectionCommand {
    public function __construct(
        \Illuminate\Database\DatabaseManager $connections,
        private dict<string, class<EloquentModel>> $models,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?ModelInspector $inspector = null,
    ) {
        parent::__construct($connections);
        $this->inspector = $inspector ?? new ModelInspector();
    }

    private ModelInspector $inspector;

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'model:show MODEL [--database=NAME] [--json]',
            1,
            1,
            dict[
                'database' => \Hacklar\OptionType::VALUE,
                'json' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $name = $this->argument(0) ?? '';
        $class = $this->modelClass($name);
        if ($class is null) {
            await Components::error(
                $this->getOutput(),
                Str\format('Model [%s] is not registered.', $name),
            );
            return;
        }
        $info = await $this->inspector
            ->inspect($class, $this->option('database'));
        if ($this->hasOption('json')) await $this->displayJson($info);
        else await $this->displayCli($info);
    }

    private function modelClass(string $name): ?class<EloquentModel> {
        $name = Str\strip_prefix($name, '\\');
        $class = $this->models[$name] ?? null;
        if ($class is nonnull) return $class;
        return C\find(
            $this->models,
            $model ==> \HH\class_to_classname($model) === $name,
        );
    }

    protected async function displayJson(
        ModelInfo $modelData,
    ): Awaitable<void> {
        await $this->getOutput()
            ->writeln((string)\json_encode($modelData->toArray()));
    }

    protected async function displayCli(ModelInfo $modelData): Awaitable<void> {
        $output = $this->getOutput();
        await $this->newLine();
        await Components::twoColumnDetail($output, $modelData->class);
        await Components::twoColumnDetail(
            $output,
            'Database',
            $modelData->database,
        );
        await Components::twoColumnDetail($output, 'Table', $modelData->table);
        $policy = $modelData->policy;
        if ($policy is nonnull)
            await Components::twoColumnDetail($output, 'Policy', $policy);
        await $this->newLine();
        await Components::twoColumnDetail($output, 'Attributes', 'type / cast');
        foreach ($modelData->attributes as $attribute) {
            $flags = vec[];
            if ($attribute['increments']) $flags[] = 'increments';
            if ($attribute['unique'] ?? false) $flags[] = 'unique';
            if ($attribute['nullable'] ?? false) $flags[] = 'nullable';
            if ($attribute['fillable']) $flags[] = 'fillable';
            if ($attribute['hidden']) $flags[] = 'hidden';
            if ($attribute['appended'] ?? false) $flags[] = 'appended';
            $first = Str\trim($attribute['name'].' '.Str\join($flags, ', '));
            $second = Str\join(
                Vec\filter_nulls(vec[$attribute['type'], $attribute['cast']]),
                ' / ',
            );
            await Components::twoColumnDetail($output, $first, $second);
            $default = $attribute['default'];
            if ($default is arraykey && $output->isVerbose())
                await Components::bulletList(
                    $output,
                    vec['default: '.(string)$default],
                );
        }
        await $this->newLine();
        await Components::twoColumnDetail($output, 'Relations');
        foreach ($modelData->relations as $relation)
            await Components::twoColumnDetail(
                $output,
                $relation['name'].' '.$relation['type'],
                $relation['related'],
            );
        await $this->newLine();
        await Components::twoColumnDetail($output, 'Events');
        foreach ($modelData->events as $event)
            await Components::twoColumnDetail(
                $output,
                $event['event'],
                $event['class'],
            );
        await $this->newLine();
        await Components::twoColumnDetail($output, 'Observers');
        foreach ($modelData->observers as $observer)
            await Components::twoColumnDetail(
                $output,
                $observer['event'],
                Str\join($observer['observer'], ', '),
            );
        await $this->newLine();
    }
}
