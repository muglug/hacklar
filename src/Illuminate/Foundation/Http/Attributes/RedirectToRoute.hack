namespace Illuminate\Foundation\Http\Attributes;

// The named route a form request redirects to when validation fails.
final class RedirectToRoute implements \HH\ClassAttribute {
    public function __construct(public string $route)[] {}
}
