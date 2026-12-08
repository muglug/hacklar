namespace HackCompat\Mime;

use namespace HH\Lib\{Regex, Str};

// Symfony takes an Address or an address string wherever it takes one.
case type AddressValue = Address | string;

/**
 * Symfony Mime's Address: an email address and an optional display name.
 * Addresses are not checked against RFC 5322, only for control characters,
 * which could otherwise inject headers.
 */
final class Address {
    private string $name;

    public function __construct(private string $address, string $name = '') {
        if (Regex\matches($address, re'/[\x00-\x1f\x7f]/')) {
            throw new \InvalidArgumentException(
                'Email address contains control characters.',
            );
        }
        $this->name =
            Str\trim(Str\replace_every($name, dict["\r" => '', "\n" => '']));
    }

    public function getAddress(): string {
        return $this->address;
    }

    public function getName(): string {
        return $this->name;
    }

    public function getEncodedAddress(): string {
        return $this->address;
    }

    // "Name" <address>, or the bare address without a name, as Symfony does.
    public function toString(): string {
        $name = $this->getEncodedName();
        return $name === ''
            ? $this->getEncodedAddress()
            : $name.' <'.$this->getEncodedAddress().'>';
    }

    public function getEncodedName(): string {
        if ($this->name === '') return '';
        return '"'.Str\replace($this->name, '"', '\\"').'"';
    }

    // An Address, or a string in the form "Name <address>" or "address".
    public static function create(AddressValue $address): Address {
        if ($address is Address) return $address;
        $parts = Regex\first_match(
            $address,
            re'/^(?<name>[^<]*?)\s*<(?<addr>[^>]+)>\s*$/',
        );
        if ($parts is null) return new Address($address);
        return new Address($parts['addr'], Str\trim($parts['name'], " \t\""));
    }
}
