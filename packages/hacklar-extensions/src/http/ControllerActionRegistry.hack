namespace Hacklar;

use type Illuminate\Container\Container;

/**
 * The application's controller actions by controller class, which
 * bin/controller-actions generates from the controllers' public methods.
 * Laravel's Route::controller(EditorController::class) calls the named
 * method through reflection; Hack has no runtime method lookup, so the
 * router asks the registry the application binds in its container.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Each application implements it with the registry bin/controller-actions generates. */
interface ControllerActionRegistry {
    // The controller's actions, or null when it is not a known controller.
    public function actions(
        Container $container,
        string $controller,
    ): ?ControllerActions;
}
