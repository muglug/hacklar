namespace Hacklar;

use type HackCompat\{Scalar};

use type Illuminate\Database\Eloquent\{Builder, Scope};

type ScopedUpdate<TFields, TModel> = (function(
    Builder<TFields, TModel>,
    dict<string, Scalar>,
): Awaitable<int>);

interface ScopeExtension<TFields, TModel> extends Scope<TFields, TModel> {
    public function extend(
        Builder<TFields, TModel> $builder,
        ScopedUpdate<TFields, TModel> $update,
    ): void;
}
