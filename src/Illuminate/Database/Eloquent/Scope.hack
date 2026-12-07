namespace Illuminate\Database\Eloquent;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications implement this contract to provide their own global scopes. */
interface Scope<TFields, TModel> {
    public function apply(
        Builder<TFields, TModel> $builder,
        TModel $model,
    ): void;
}

case type GlobalScope<TFields, TModel> = Scope<TFields, TModel>
| (function(Builder<TFields, TModel>): void);
case type GlobalScopeKey<TFields, TModel> = string | Scope<TFields, TModel>;
case type GlobalScopeRegistration<TFields, TModel> = string
    | Scope<TFields, TModel>
    | (function(Builder<TFields, TModel>): void);
case type RestorationKeys<T as \HackCompat\Scalar> = T | vec<T>;
