namespace Illuminate\Foundation\Http\Attributes;

// The error bag a form request's validation errors go to.
final class ErrorBag implements \HH\ClassAttribute {
    public function __construct(public string $name)[] {}
}
