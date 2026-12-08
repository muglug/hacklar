namespace HackCompat\Mime\Header;

use namespace HH\Lib\{Str, Vec};

// One id or a list of them.
case type HeaderIds = string | vec<string>;

// Message-ID and similar headers holding <id> values.
final class IdentificationHeader extends AbstractHeader {
    private vec<string> $ids;

    public function __construct(string $name, HeaderIds $ids) {
        parent::__construct($name);
        $this->ids = Vec\map(
            $ids is string ? vec[$ids] : $ids,
            $id ==> Str\strip_suffix(Str\strip_prefix($id, '<'), '>'),
        );
    }

    public function getId(): string {
        return $this->ids[0] ?? '';
    }

    <<__Override>>
    public function getBodyAsString(): string {
        return Str\join(Vec\map($this->ids, $id ==> '<'.$id.'>'), ' ');
    }
}
