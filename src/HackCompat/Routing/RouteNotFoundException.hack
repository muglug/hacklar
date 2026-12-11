namespace HackCompat\Routing;

/**
 * Symfony's Routing\Exception\RouteNotFoundException, which Laravel's URL
 * generator throws for an unknown route name: "Route [name] not defined."
 */
final class RouteNotFoundException extends \InvalidArgumentException {}
