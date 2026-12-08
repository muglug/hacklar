namespace Illuminate\Console\Attributes;

// A command's help text.
final class Help implements \HH\ClassAttribute {
    public function __construct(public string $help)[] {}
}
