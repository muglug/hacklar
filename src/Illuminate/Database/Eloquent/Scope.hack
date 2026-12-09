namespace Illuminate\Database\Eloquent;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications implement this contract to provide their own global scopes. */
interface Scope<TFields, TModel, TRelations> {
    public function apply(
        Builder<TFields, TModel, TRelations> $builder,
        TModel $model,
    ): void;
}

case type GlobalScope<
    TFields,
    TModel,
    TRelations,
> = Scope<TFields, TModel, TRelations>
| (function(Builder<TFields, TModel, TRelations>): void);
case type GlobalScopeKey<TFields, TModel, TRelations> = string
    | Scope<TFields, TModel, TRelations>;
case type GlobalScopeRegistration<TFields, TModel, TRelations> = string
    | Scope<TFields, TModel, TRelations>
    | (function(Builder<TFields, TModel, TRelations>): void);
case type RestorationKeys<T as \HackCompat\Scalar> = T | vec<T>;
