namespace Illuminate\Contracts\Pipeline;

type Destination<TPassable, TResult> = (function(
    TPassable,
): Awaitable<TResult>);
type Pipe<TPassable, TResult> = (function(
    TPassable,
    Destination<TPassable, TResult>,
): Awaitable<TResult>);

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel pipeline contract. */
interface Pipeline<TPassable, TResult> {
    public function send(TPassable $passable): this;

    public function through(vec<Pipe<TPassable, TResult>> $pipes): this;

    public function then(
        Destination<TPassable, TResult> $destination,
    ): Awaitable<TResult>;
}
