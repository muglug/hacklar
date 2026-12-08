namespace Illuminate\View;

/**
 * Laravel's ViewException, which wraps an error thrown while rendering.
 * Laravel's report() and render() call the previous exception's methods
 * of those names when it has them; Hack cannot look methods up by name and
 * the exception handler has no reportable or renderable exception
 * protocol, so they are left out.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's exception is extended. */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
class ViewException extends \ErrorException {}
