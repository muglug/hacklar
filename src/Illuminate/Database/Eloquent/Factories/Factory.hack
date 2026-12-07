namespace Illuminate\Database\Eloquent\Factories;
final class Factory<TInput, TRow> {
    use \Illuminate\Support\Traits\Conditionable;

    public function __construct(
        private (function(int): TInput) $definition,
        private (function(
            \Hacklar\Transaction,
            TInput,
        ): Awaitable<TRow>) $persist,
    ) {}

    public function state(
        (function(TInput): TInput) $change,
    ): \Illuminate\Database\Eloquent\Factories\Factory<TInput, TRow> {
        $base = $this->definition;
        return new \Illuminate\Database\Eloquent\Factories\Factory(
            $i ==> $change($base($i)),
            $this->persist,
        );
    }

    public function make(int $count, int $first = 1): vec<TInput> {
        invariant($count >= 0, 'Factory count must be nonnegative');
        $define = $this->definition;
        $rows = vec[];
        for ($i = 0; $i < $count; $i++)
            $rows[] = $define($first + $i);
        return $rows;
    }

    public async function create(
        \Hacklar\Transaction $tx,
        int $count,
        int $first = 1,
    ): Awaitable<vec<TRow>> {
        $save = $this->persist;
        $rows = vec[];
        foreach ($this->make($count, $first) as $input)
            $rows[] = await $save($tx, $input);
        return $rows;
    }
}
