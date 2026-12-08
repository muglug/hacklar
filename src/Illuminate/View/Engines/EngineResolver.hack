namespace Illuminate\View\Engines;

use namespace HH\Lib\C;
use type Illuminate\Contracts\View\Engine as EngineContract;

type EngineFactory = (function(): EngineContract);

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's resolver may be extended. */
class EngineResolver {
    // The array of engine resolvers.
    protected dict<string, EngineFactory> $resolvers = dict[];

    // The resolved engine instances.
    protected dict<string, EngineContract> $resolved = dict[];

    /**
     * Register a new engine resolver.
     *
     * The engine string typically corresponds to a file extension.
     */
    public function register(string $engine, EngineFactory $resolver): void {
        $this->forget($engine);

        $this->resolvers[$engine] = $resolver;
    }

    // Resolve an engine instance by name.
    public function resolve(string $engine): EngineContract {
        $resolved = $this->resolved[$engine] ?? null;
        if ($resolved is nonnull) return $resolved;

        if (C\contains_key($this->resolvers, $engine)) {
            $instance = $this->resolvers[$engine]();
            $this->resolved[$engine] = $instance;
            return $instance;
        }

        throw new \InvalidArgumentException('Engine ['.$engine.'] not found.');
    }

    // Remove a resolved engine.
    public function forget(string $engine): void {
        unset($this->resolved[$engine]);
    }
}
