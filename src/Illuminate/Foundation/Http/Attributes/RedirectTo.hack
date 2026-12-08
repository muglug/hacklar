namespace Illuminate\Foundation\Http\Attributes;

// The URL a form request redirects to when validation fails.
final class RedirectTo implements \HH\ClassAttribute {
    public function __construct(public string $url)[] {}
}
