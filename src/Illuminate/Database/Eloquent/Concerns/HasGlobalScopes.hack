namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Eloquent\Attributes\ScopedBy;
use type Illuminate\Database\Eloquent\{
    GlobalScope,
    GlobalScopeKey,
    GlobalScopeRegistration,
    Model,
    Scope,
};
use type Hacklar\ModelScopeProvider;

trait HasGlobalScopes<TFields, TModel, TRelations> {
    private static keyset<string> $bootedScopedModels = keyset[];
    private static keyset<string> $bootingScopedModels = keyset[];
    // Each generated class keeps its own typed scope registry, so the
    // classes that registered scopes leave a reset for clearBootedModels().
    private static dict<string, (function(): void)> $globalScopeResets = dict[];

    abstract public static function getAllGlobalScopes(
    ): dict<string, dict<string, GlobalScope<TFields, TModel, TRelations>>>;
    abstract public static function setAllGlobalScopes(
        dict<string, dict<string, GlobalScope<TFields, TModel, TRelations>>>
            $scopes,
    ): void;

    // Laravel's clearBootedModels() empties static::$globalScopes.
    protected static function clearGlobalScopes(): void {
        foreach (self::$globalScopeResets as $reset)
            $reset();
        self::$globalScopeResets = dict[];
        self::$bootedScopedModels = keyset[];
    }

    protected function bootHasGlobalScopes(): void {
        $model = nameof static;
        if (C\contains(self::$bootedScopedModels, $model)) return;
        invariant(
            !C\contains(self::$bootingScopedModels, $model),
            'Circular global scope registration for %s',
            $model,
        );
        self::$bootingScopedModels[] = $model;
        try {
            $providers = static::resolveGlobalScopeAttributes();
            if (!C\is_empty($providers)) {
                $previous = static::getAllGlobalScopes()[$model] ?? null;
                try {
                    $register = Vec\map(
                        $providers,
                        $provider ==>
                            $provider::registration()->prepareFor($this),
                    );
                    foreach ($register as $install)
                        $install();
                } catch (\Throwable $error) {
                    $registry = static::getAllGlobalScopes();
                    if ($previous is null) {
                        unset($registry[$model]);
                    } else {
                        $registry[$model] = $previous;
                    }
                    static::setAllGlobalScopes($registry);
                    throw $error;
                }
            }
            self::$bootedScopedModels[] = $model;
        } finally {
            unset(self::$bootingScopedModels[$model]);
        }
    }

    <<__NeedsConcrete>>
    public static function resolveGlobalScopeAttributes(
    ): vec<class<ModelScopeProvider>> {
        $providers = vec[];
        $reflection = new \ReflectionClass(static::class);
        while (
            $reflection is \ReflectionClass &&
            $reflection->getName() !== (string)(nameof Model)
        ) {
            $local =
                $reflection->getAttributeClass(ScopedBy::class)?->classes ??
                vec[];
            foreach ($reflection->getTraits() as $trait) {
                $attribute = $trait->getAttributeClass(ScopedBy::class);
                if ($attribute is nonnull)
                    $local = Vec\concat($local, $attribute->classes);
            }
            $providers = Vec\concat($local, $providers);
            $reflection = $reflection->getParentClass();
        }
        return $providers;
    }

    <<__NeedsConcrete>>
    public static function addGlobalScope(
        GlobalScopeRegistration<TFields, TModel, TRelations> $scope,
        ?GlobalScope<TFields, TModel, TRelations> $implementation = null,
    ): GlobalScope<TFields, TModel, TRelations> {
        if ($scope is string) {
            if ($implementation is null)
                throw new \InvalidArgumentException(
                    'A named global scope requires an implementation',
                );
            $identifier = $scope;
        } else {
            $implementation = $scope;
            $identifier = $scope is Scope<_, _, _>
                ? \get_class($scope)
                : \spl_object_hash($scope) as string;
        }
        $registry = static::getAllGlobalScopes();
        $scopes = $registry[nameof static] ?? dict[];
        $scopes[$identifier] = $implementation;
        $registry[nameof static] = $scopes;
        static::setAllGlobalScopes($registry);
        self::$globalScopeResets[nameof static] = () ==>
            static::setAllGlobalScopes(dict[]);
        return $implementation;
    }

    <<__NeedsConcrete>>
    public static function addGlobalScopes(
        KeyedContainer<
            arraykey,
            GlobalScopeRegistration<TFields, TModel, TRelations>,
        > $scopes,
    ): void {
        foreach ($scopes as $identifier => $scope) {
            if ($identifier is int) {
                static::addGlobalScope($scope);
            } else {
                invariant(
                    !($scope is string),
                    'A named global scope requires an implementation',
                );
                static::addGlobalScope($identifier, $scope);
            }
        }
    }

    <<__NeedsConcrete>>
    public static function getGlobalScope(
        GlobalScopeKey<TFields, TModel, TRelations> $scope,
    ): ?GlobalScope<TFields, TModel, TRelations> {
        $identifier = $scope is string ? $scope : \get_class($scope);
        return static::getAllGlobalScopes()[nameof static][$identifier] ?? null;
    }

    <<__NeedsConcrete>>
    public static function hasGlobalScope(
        GlobalScopeKey<TFields, TModel, TRelations> $scope,
    ): bool {
        return static::getGlobalScope($scope) is nonnull;
    }

    public function getGlobalScopes(
    ): dict<string, GlobalScope<TFields, TModel, TRelations>> {
        return static::getAllGlobalScopes()[nameof static] ?? dict[];
    }
}
