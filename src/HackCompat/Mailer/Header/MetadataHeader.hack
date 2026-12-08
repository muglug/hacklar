namespace HackCompat\Mailer\Header;

// Symfony Mailer's MetadataHeader: provider metadata, as X-Metadata-<key>.
final class MetadataHeader extends \HackCompat\Mime\Header\UnstructuredHeader {
    public function __construct(private string $key, string $value) {
        parent::__construct('X-Metadata-'.$key, $value);
    }

    public function getKey(): string {
        return $this->key;
    }
}
