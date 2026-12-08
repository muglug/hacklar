namespace HackCompat\Foundation;

/**
 * Laravel binds 'middleware.disable' to true to skip middleware in tests.
 * The container takes typed keys, so binding this marker does the same:
 * the application then skips the global and route middleware.
 */
final class MiddlewareDisabled {}
