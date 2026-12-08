namespace Illuminate\Console\Attributes;

// A command's description.
final class Description implements \HH\ClassAttribute {
    public function __construct(public string $description)[] {}
}
