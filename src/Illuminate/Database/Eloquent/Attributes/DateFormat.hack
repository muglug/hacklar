namespace Illuminate\Database\Eloquent\Attributes;

final class DateFormat implements \HH\ClassAttribute {
    public function __construct(public string $format)[] {}
}
