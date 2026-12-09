namespace Hacklar;

use type HackCompat\{Scalar};

use type Illuminate\Database\Eloquent\{Builder, Scope};

type ScopedUpdate<TFields, TModel, TRelations> = (function(
    Builder<TFields, TModel, TRelations>,
    dict<string, Scalar>,
): Awaitable<int>);

interface ScopeExtension<TFields, TModel, TRelations>
    extends Scope<TFields, TModel, TRelations> {
    public function extend(
        Builder<TFields, TModel, TRelations> $builder,
        ScopedUpdate<TFields, TModel, TRelations> $update,
    ): void;
}
