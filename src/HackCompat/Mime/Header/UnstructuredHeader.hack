namespace HackCompat\Mime\Header;

// A header with a plain text body, as Symfony's UnstructuredHeader.
/* HAKANA_IGNORE[MissingFinalOrAbstract] The mailer's tag and metadata headers extend it. */
class UnstructuredHeader extends AbstractHeader {
    public function __construct(string $name, private string $value) {
        parent::__construct($name);
    }

    public function getValue(): string {
        return $this->value;
    }

    <<__Override>>
    public function getBodyAsString(): string {
        return $this->value;
    }
}
