namespace Illuminate\Console;

// Raised when a prompt's answer fails validation.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's exception is extensible. */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
class PromptValidationException extends \RuntimeException {}
