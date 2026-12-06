namespace Illuminate\Pipeline;

use namespace HH\Lib\Vec;
use type Illuminate\Contracts\Pipeline\{Destination, Pipe};
use type Illuminate\Contracts\Pipeline\Pipeline as PipelineContract;

final class Pipeline<TPassable, TResult>
    implements PipelineContract<TPassable, TResult> {
    private ?shape('value' => TPassable) $passable = null;
    private vec<Pipe<TPassable, TResult>> $pipes = vec[];
    private ?(function(TPassable): Awaitable<void>) $finally = null;

    public function send(TPassable $passable): this {
        $this->passable = shape('value' => $passable);
        return $this;
    }

    public function through(vec<Pipe<TPassable, TResult>> $pipes): this {
        $this->pipes = $pipes;
        return $this;
    }

    public function pipe(vec<Pipe<TPassable, TResult>> $pipes): this {
        $this->pipes = Vec\concat($this->pipes, $pipes);
        return $this;
    }

    public function finally(
        (function(TPassable): Awaitable<void>) $callback,
    ): this {
        $this->finally = $callback;
        return $this;
    }

    public async function then(
        Destination<TPassable, TResult> $destination,
    ): Awaitable<TResult> {
        $passable = $this->passable;
        invariant(
            $passable is nonnull,
            'Send a value before running the pipeline.',
        );
        $input = $passable['value'];
        $finally = $this->finally;

        $stack = $destination;
        foreach (Vec\reverse($this->pipes) as $pipe) {
            $next = $stack;
            $stack = (TPassable $value) ==> $pipe($value, $next);
        }
        try {
            return await $stack($input);
        } finally {
            if ($finally is nonnull) await $finally($input);
        }
    }

    public function thenReturn(): Awaitable<TResult>
    where
        TPassable as TResult {
        return $this->then(
            async (TPassable $passable): Awaitable<TResult> ==> {
                /* HAKANA_IGNORE[InvalidReturnStatement] Hack checks the method's TPassable as TResult constraint. */
                return $passable;
            },
        );
    }
}
