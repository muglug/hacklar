namespace Illuminate\Pipeline;

use namespace HH\Lib\Vec;
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Pipeline\{Destination, Pipe};
use type Illuminate\Contracts\Pipeline\Pipeline as PipelineContract;

/**
 * Laravel's Illuminate\Pipeline\Pipeline. Pipes are typed async functions
 * rather than callables, class-name strings or objects, so Laravel's
 * via() and parsePipeString() (which resolve "Class:args" strings from the
 * container and call a method by name) are left out. withinTransaction()
 * is left out too: Hack database transactions pass the transaction
 * handle to an async callback, which a pipe has no way to receive.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's pipeline is extended (handleCarry, handleException). */
class Pipeline<TPassable, TResult>
    implements PipelineContract<TPassable, TResult> {
    use \Illuminate\Support\Traits\Conditionable;

    private ?shape('value' => TPassable) $passable = null;
    private vec<Pipe<TPassable, TResult>> $pipes = vec[];
    private ?(function(TPassable): Awaitable<void>) $finally = null;

    // Create a new class instance.
    public function __construct(protected ?Container $container = null) {}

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

        $stack = $this->prepareDestination($destination);
        foreach (Vec\reverse($this->pipes()) as $pipe) {
            $stack = $this->carry($stack, $pipe);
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
                return $passable;
            },
        );
    }

    // Get the final piece of the Closure onion.
    protected function prepareDestination(
        Destination<TPassable, TResult> $destination,
    ): Destination<TPassable, TResult> {
        return async (TPassable $passable): Awaitable<TResult> ==> {
            try {
                return await $destination($passable);
            } catch (\Throwable $e) {
                return await $this->handleException($passable, $e);
            }
        };
    }

    // Wrap the stack in one more layer of the onion. Laravel's carry()
    // returns the reducer; here it is the reducer step itself.
    protected function carry(
        Destination<TPassable, TResult> $stack,
        Pipe<TPassable, TResult> $pipe,
    ): Destination<TPassable, TResult> {
        return async (TPassable $passable): Awaitable<TResult> ==> {
            try {
                return $this->handleCarry(await $pipe($passable, $stack));
            } catch (\Throwable $e) {
                return await $this->handleException($passable, $e);
            }
        };
    }

    // Get the array of configured pipes.
    protected function pipes(): vec<Pipe<TPassable, TResult>> {
        return $this->pipes;
    }

    // Get the container instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getContainer(): Container {
        $container = $this->container;
        if ($container is null)
            throw new \RuntimeException(
                'A container instance has not been passed to the Pipeline.',
            );
        return $container;
    }

    // Set the container instance.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent setter. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setContainer(Container $container): this {
        $this->container = $container;
        return $this;
    }

    // Handle the value returned from each pipe before passing it to the
    // next.
    protected function handleCarry(TResult $carry): TResult {
        return $carry;
    }

    // Handle the given exception. Async, unlike Laravel's, so a subclass
    // can render it with an async handler.
    protected async function handleException(
        TPassable $passable,
        \Throwable $e,
    ): Awaitable<TResult> {
        throw $e;
    }
}
