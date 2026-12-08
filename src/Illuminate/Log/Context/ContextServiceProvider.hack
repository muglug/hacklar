namespace Illuminate\Log\Context;

use type Illuminate\Contracts\Log\ContextLogProcessor as ContextLogProcessorContract
;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Log\Context\ContextServiceProvider: the context
 * Repository is scoped, and the ContextLogProcessor contract resolves to
 * ContextLogProcessor. In the console, the Repository is hydrated from the
 * __LARAVEL_CONTEXT environment variable when it holds dehydrated context.
 * Laravel's boot() adds the context to queued payloads and hydrates it
 * when a job runs; jobs here carry the context in their envelope
 * (Repository::encode and decode), so boot() is not ported.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class ContextServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $console = $this->app->runningInConsole();
        $this->app->withServices($services ==> {
            $services->scoped<Repository>($_ ==> {
                $repository = new Repository();
                if ($console) {
                    $context = self::environmentContext();
                    if ($context is nonnull)
                        \HH\Asio\join($repository->hydrate($context));
                }
                return $repository;
            });
            $services->bind<ContextLogProcessorContract>(
                $_ ==> new ContextLogProcessor(),
            );
        });
    }

    private static function decode(string $json): mixed {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
    }

    // The dehydrated context in __LARAVEL_CONTEXT, if it holds one.
    private static function environmentContext(): ?DehydratedContext {
        $raw = \Illuminate\Support\Env::get('__LARAVEL_CONTEXT', '');
        if ($raw === '') return null;
        $decoded = self::decode($raw);
        if (!($decoded is KeyedContainer<_, _>)) return null;
        $parts = dict['data' => dict[], 'hidden' => dict[]];
        foreach (vec['data', 'hidden'] as $part) {
            $values = $decoded[$part] ?? dict[];
            if (!($values is KeyedContainer<_, _>)) return null;
            foreach ($values as $key => $value) {
                if (!($key is string && $value is string)) return null;
                $parts[$part][$key] = $value;
            }
        }
        return shape('data' => $parts['data'], 'hidden' => $parts['hidden']);
    }
}
