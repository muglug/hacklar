namespace Illuminate\Database\Eloquent\Attributes;

final class Connection implements \HH\ClassAttribute {
    public function __construct(public string $name)[] {}
}
