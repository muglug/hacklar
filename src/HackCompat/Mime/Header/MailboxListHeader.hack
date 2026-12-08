namespace HackCompat\Mime\Header;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Mime\Address;

// From, To and the other mailbox list headers.
final class MailboxListHeader extends AbstractHeader {
    public function __construct(string $name, private vec<Address> $addresses) {
        parent::__construct($name);
    }

    <<__Override>>
    public function getBodyAsString(): string {
        return Str\join(
            Vec\map(
                $this->addresses,
                $address ==> {
                    $name = $address->getName();
                    return $name === ''
                        ? $address->getEncodedAddress()
                        : AbstractHeader::phrase($name).
                        ' <'.
                        $address->getEncodedAddress().
                        '>';
                },
            ),
            ', ',
        );
    }

    <<__Override>>
    public function toString(): string {
        return $this->getName().': '.$this->getBodyAsString();
    }
}
