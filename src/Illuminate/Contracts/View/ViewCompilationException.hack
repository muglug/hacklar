namespace Illuminate\Contracts\View;

// Laravel's ViewCompilationException. There is no Blade compiler, so
// nothing in the framework throws it; it is kept for applications.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's exception is extended. */
class ViewCompilationException extends \Exception {}
