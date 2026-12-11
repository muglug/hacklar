namespace Illuminate\Contracts\Foundation;

// Laravel's ExceptionRenderer contract: renders the debug error page that
// Illuminate\Foundation\Exceptions\Handler serves when one is bound.
interface ExceptionRenderer {
    // Renders the given exception as HTML.
    public function render(\Throwable $throwable): string;
}
