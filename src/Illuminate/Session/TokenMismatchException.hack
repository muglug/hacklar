namespace Illuminate\Session;

// Laravel's exception for a request whose CSRF token does not match the
// session's.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel API: applications may extend it. */
class TokenMismatchException extends \Exception {}
