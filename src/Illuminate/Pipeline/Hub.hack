namespace Illuminate\Pipeline;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Pipeline\Hub as HubContract;

// A named pipeline: given a fresh Pipeline and the object, runs it.
type HubPipeline = (function(Pipeline<mixed, mixed>, mixed): Awaitable<mixed>);

// Laravel's Illuminate\Pipeline\Hub. Pipelines are async, so each named
// pipeline callback returns an Awaitable and pipe() awaits it.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's hub is extensible. */
class Hub implements HubContract {
    // All of the available pipelines.
    protected dict<string, HubPipeline> $pipelines = dict[];

    // Create a new Hub instance.
    public function __construct(protected ?Container $container = null) {}

    // Define the default named pipeline.
    public function defaults(HubPipeline $callback): void {
        $this->pipeline('default', $callback);
    }

    // Define a new named pipeline.
    public function pipeline(string $name, HubPipeline $callback): void {
        $this->pipelines[$name] = $callback;
    }

    // Send an object through one of the available pipelines.
    public function pipe(
        mixed $object,
        ?string $pipeline = null,
    ): Awaitable<mixed> {
        $pipeline =
            $pipeline is null || $pipeline === '' ? 'default' : $pipeline;
        if (!C\contains_key($this->pipelines, $pipeline))
            throw new \InvalidArgumentException(
                'Pipeline ['.$pipeline.'] is not defined.',
            );
        return $this->pipelines[$pipeline](
            new Pipeline<mixed, mixed>($this->container),
            $object,
        );
    }

    // Get the container instance used by the hub.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getContainer(): ?Container {
        return $this->container;
    }

    // Set the container instance used by the hub.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setContainer(Container $container): this {
        $this->container = $container;
        return $this;
    }
}
