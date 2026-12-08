namespace Illuminate\Database\Console;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Events\{
    ModelPruningFinished,
    ModelPruningStarting,
    ModelsPruned,
};
use type Illuminate\Events\Dispatcher;
use type HackCompat\Console\Components;
use type HackCompat\Database\DatabaseConsoleEvent;

/**
 * A model's pruning for model:prune: prune removes its prunable records
 * in chunks of the given size, calling the callback with the running
 * total after each chunk, and returns the total; count reports how many
 * records are prunable, for --pretend. The optional chunk size overrides
 * --chunk, as a model's $prunableChunkSize does.
 */
type PrunableModel = shape(
    'prune' => (function(
        int,
        (function(int): Awaitable<void>),
    ): Awaitable<int>),
    'count' => (function(): Awaitable<int>),
    ?'chunk_size' => int,
);

/**
 * Laravel's model:prune. Laravel finds the models using Prunable or
 * MassPrunable under app/Models by reflection; here the prunable models are
 * registered by class name with their pruning. --model and --except take
 * comma-separated names (Laravel repeats the option) and --path is not
 * offered. The ModelsPruned events Laravel's model traits dispatch are
 * dispatched for each chunk through the pruning callback.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class PruneCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected dict<string, PrunableModel> $prunable,
        protected ?Dispatcher<DatabaseConsoleEvent> $events = null,
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'model:prune [--model=NAMES] [--except=NAMES] [--chunk=N] [--pretend]',
            0,
            0,
            dict[
                'model' => \Hacklar\OptionType::VALUE,
                'except' => \Hacklar\OptionType::VALUE,
                'chunk' => \Hacklar\OptionType::VALUE,
                'pretend' => \Hacklar\OptionType::FLAG,
            ],
            $input ==> {
                $this->setInput($input);
                return $this->handle(
                    $input->integerBetween('chunk', 1000, 1, \PHP_INT_MAX),
                );
            },
        );
    }

    public async function handle(int $chunk = 1000): Awaitable<void> {
        $models = $this->models();
        $output = $this->getOutput();
        if (C\is_empty($models)) {
            await Components::info($output, 'No prunable models found.');
            return;
        }
        if ($this->hasOption('pretend')) {
            foreach ($models as $model)
                await $this->pretendToPrune($model);
            return;
        }
        $pruning = new \HH\Lib\Ref(keyset<string>[]);
        await $this->events?->dispatch(new ModelPruningStarting($models));
        foreach ($models as $model) {
            await $this->pruneModel($model, $chunk, async $count ==> {
                if (!C\contains_key($pruning->value, $model)) {
                    $pruning->value[] = $model;
                    await $this->newLine();
                    await Components::info(
                        $output,
                        Str\format('Pruning [%s] records.', $model),
                    );
                }
                await Components::twoColumnDetail(
                    $output,
                    $model,
                    $count.' records',
                );
                await $this->events
                    ?->dispatch(new ModelsPruned($model, $count));
            });
        }
        await $this->events?->dispatch(new ModelPruningFinished($models));
    }

    protected async function pruneModel(
        string $model,
        int $chunk,
        (function(int): Awaitable<void>) $pruned,
    ): Awaitable<void> {
        $prunable = $this->prunable[$model];
        $total = await $prunable['prune'](
            $prunable['chunk_size'] ?? $chunk,
            $pruned,
        );
        if ($total === 0)
            await Components::info(
                $this->getOutput(),
                'No prunable ['.$model.'] records found.',
            );
    }

    // The registered models to prune, after --model and --except.
    protected function models(): vec<string> {
        $models = self::names($this->option('model'));
        $except = self::names($this->option('except'));
        if (!C\is_empty($models) && !C\is_empty($except))
            throw new \InvalidArgumentException(
                'The --model and --except options cannot be combined.',
            );
        if (!C\is_empty($models))
            return Vec\filter(
                $models,
                $model ==> C\contains_key($this->prunable, $model),
            );
        return Vec\filter(
            Vec\keys($this->prunable),
            $model ==> !C\contains($except, $model),
        );
    }

    protected async function pretendToPrune(string $model): Awaitable<void> {
        $count = await $this->prunable[$model]['count']();
        await Components::info(
            $this->getOutput(),
            $count === 0
                ? 'No prunable ['.$model.'] records found.'
                : $count.' ['.$model.'] records will be pruned.',
        );
    }

    private static function names(?string $option): vec<string> {
        return $option is null
            ? vec[]
            : Vec\filter(
                Vec\map(Str\split($option, ','), $name ==> Str\trim($name)),
                $name ==> $name !== '',
            );
    }
}
