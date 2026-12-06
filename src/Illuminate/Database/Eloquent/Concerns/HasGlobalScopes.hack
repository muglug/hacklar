namespace Illuminate\Database\Eloquent\Concerns;

use type Illuminate\Database\Eloquent\{
    GlobalScope,
    GlobalScopeKey,
    GlobalScopeRegistration,
    Scope,
};

trait HasGlobalScopes<TFields, TModel> {
    abstract public static function getAllGlobalScopes(
    ): dict<string, dict<string, GlobalScope<TFields, TModel>>>;
    abstract public static function setAllGlobalScopes(
        dict<string, dict<string, GlobalScope<TFields, TModel>>> $scopes,
    ): void;

    <<__NeedsConcrete>>
    public static function addGlobalScope(
        GlobalScopeRegistration<TFields, TModel> $scope,
        ?GlobalScope<TFields, TModel> $implementation = null,
    ): GlobalScope<TFields, TModel> {
        if ($scope is string) {
            if ($implementation is null)
                throw new \InvalidArgumentException(
                    'A named global scope requires an implementation',
                );
            $identifier = $scope;
        } else {
            $implementation = $scope;
            $identifier = $scope is Scope<_, _>
                ? \get_class($scope)
                : \spl_object_hash($scope) as string;
        }
        $registry = static::getAllGlobalScopes();
        $scopes = $registry[nameof static] ?? dict[];
        $scopes[$identifier] = $implementation;
        $registry[nameof static] = $scopes;
        static::setAllGlobalScopes($registry);
        return $implementation;
    }

    <<__NeedsConcrete>>
    public static function addGlobalScopes(
        KeyedContainer<arraykey, GlobalScopeRegistration<TFields, TModel>>
            $scopes,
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
        GlobalScopeKey<TFields, TModel> $scope,
    ): ?GlobalScope<TFields, TModel> {
        $identifier = $scope is string ? $scope : \get_class($scope);
        return static::getAllGlobalScopes()[nameof static][$identifier] ?? null;
    }

    <<__NeedsConcrete>>
    public static function hasGlobalScope(
        GlobalScopeKey<TFields, TModel> $scope,
    ): bool {
        return static::getGlobalScope($scope) is nonnull;
    }

    public function getGlobalScopes(
    ): dict<string, GlobalScope<TFields, TModel>> {
        return static::getAllGlobalScopes()[nameof static] ?? dict[];
    }
}
