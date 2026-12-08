namespace Illuminate\Contracts\Routing;

/**
 * Laravel's UrlRoutable contract. Laravel's resolveRouteBinding() and
 * resolveChildRouteBinding() query the model by a column name string; the
 * typed query builder takes column labels, so route model binding goes
 * through a Hacklar\RouteModelBinding resolver instead and those two
 * methods are not part of the contract.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract for routable objects. */
interface UrlRoutable {
    // Get the value of the model's route key.
    public function getRouteKey(): mixed;

    // Get the route key for the model.
    public function getRouteKeyName(): string;
}
