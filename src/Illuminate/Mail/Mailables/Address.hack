namespace Illuminate\Mail\Mailables;

use namespace HH\Lib\Regex;

final class Address {
    // Create a new address instance.
    public function __construct(
        public string $address,
        public ?string $name = null,
    ) {
        if (Regex\matches($address, re'/[\r\n]/')) {
            throw new \InvalidArgumentException(
                'Email addresses may not contain line break characters.',
            );
        }
    }
}
