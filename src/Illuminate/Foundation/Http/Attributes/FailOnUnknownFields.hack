namespace Illuminate\Foundation\Http\Attributes;

// Whether a form request rejects input fields that no rule names.
final class FailOnUnknownFields implements \HH\ClassAttribute {
    public function __construct(public bool $value = true)[] {}
}
