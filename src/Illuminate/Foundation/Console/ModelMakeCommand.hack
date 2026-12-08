namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str};
use type Illuminate\Console\CommandInput;
use type Illuminate\Process\Factory as Process;
use type Illuminate\Support\Str as Strings;
use type Hacklar\CommandFailed;

/**
 * Laravel's make:model. Models are generated from SQL schema snapshots,
 * so the command writes database/schema/<table>.sql, from the model stub,
 * and a JSON sidecar naming the class, then runs bin/models for that
 * table to write the model under generated/<table>. The table is the
 * snake-case plural of the class name, as Laravel's getTable() derives
 * it. Generated models live in App\Models, whatever the name's
 * namespace.
 *
 * --policy and --test call make:policy and make:test as in Laravel. The
 * migration, factory, seeder, controller, resource, request and pivot
 * options are left out: migrations and seeders belong to the database
 * commands, and the schema snapshot stands in for the migration. The
 * process factory comes from the container when one is bound, as
 * Laravel's Process facade resolves it, so tests can fake bin/models.
 */
final class ModelMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Model';

    public function getName(): string {
        return 'make:model';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                null,
                InputOption::VALUE_NONE,
                'Create the class even if the model already exists',
            ),
            new InputOption(
                'policy',
                null,
                InputOption::VALUE_NONE,
                'Create a new policy for the model',
            ),
            new InputOption(
                'test',
                null,
                InputOption::VALUE_NONE,
                'Generate an accompanying Test test for the Model',
            ),
        ];
    }

    // Execute the console command.
    <<__Override>>
    public async function handle(CommandInput $input): Awaitable<bool> {
        $created = await parent::handle($input);
        if (!$created && $this->option('force') is null) {
            return false;
        }

        if ($this->option('policy') is nonnull) {
            await $this->createPolicy();
        }
        if ($this->option('test') is nonnull) {
            await $this->call(
                'make:test',
                vec['Models/'.$this->modelClass().'Test'],
            );
        }
        return $created;
    }

    // Writes the schema sidecar and generates the model.
    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        $table = $this->tableName();
        $this->files->put(
            \dirname($path).'/'.$table.'.json',
            \json_encode(
                dict['class_name' => $this->modelClass()],
                \JSON_PRETTY_PRINT,
            ).
            "\n",
        );

        $services = $this->laravel->container();
        $process = $services->bound<Process>()
            ? $services->get<Process>()
            : new Process();
        $result = await $process->run(vec[
            $this->modelGenerator(),
            '--table',
            $table,
            '--source',
            \dirname($path),
            '--output',
            $this->laravel->basePath('generated'),
        ]);
        if (!$result->successful())
            throw new CommandFailed(
                'Model generation failed: '.Str\trim($result->errorOutput()),
                1,
            );
        await $this->components->info(Str\format(
            '%s [%s] generated successfully.',
            'Model',
            $this->laravel->basePath('generated/'.$table),
        ));
    }

    // Create a policy file for the model.
    protected async function createPolicy(): Awaitable<void> {
        $policy = $this->modelClass().'Policy';

        await $this->call(
            'make:policy',
            vec[$policy, '--model='.$this->qualifyModel($this->modelClass())],
        );
    }

    // The schema snapshot path.
    <<__Override>>
    protected function getPath(string $_name): string {
        return
            $this->laravel->databasePath('schema/'.$this->tableName().'.sql');
    }

    // The schema snapshot for the table.
    <<__Override>>
    protected function buildClass(string $_name): string {
        return Str\replace(
            $this->files->get($this->getStub()),
            '{{ table }}',
            $this->tableName(),
        );
    }

    // Qualify the given model class base name; generated models live in
    // Models under the root namespace.
    <<__Override>>
    protected function qualifyModel(string $model): string {
        return $this->rootNamespace().'Models\\'.$model;
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/model.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Models';
    }

    // Hack-only: the model's class name, without its namespace.
    private function modelClass(): string {
        $parts = Str\split(Str\replace($this->getNameInput(), '/', '\\'), '\\');
        return $parts[C\count($parts) - 1];
    }

    // Hack-only: the model's table.
    private function tableName(): string {
        return Strings::snake(Strings::pluralStudly($this->modelClass()));
    }

    // Hack-only: the bin/models generator next to the framework sources.
    private function modelGenerator(): string {
        return \dirname(\dirname(\dirname(\dirname(__DIR__)))).'/bin/models';
    }
}
