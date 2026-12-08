namespace Illuminate\View;

/**
 * Laravel's AppendableAttributeValue: an attribute default that merge()
 * prepends to the given value rather than replacing it.
 */
final class AppendableAttributeValue implements \StringishObject {
    // Create a new appendable attribute value.
    public function __construct(public mixed $value) {}

    // Get the string value.
    public function __toString(): string {
        return \HackCompat\View\string_value($this->value);
    }
}
