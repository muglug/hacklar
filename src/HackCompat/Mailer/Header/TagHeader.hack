namespace HackCompat\Mailer\Header;

// Symfony Mailer's TagHeader: a provider tag, written as X-Tag.
final class TagHeader extends \HackCompat\Mime\Header\UnstructuredHeader {
    public function __construct(string $value) {
        parent::__construct('X-Tag', $value);
    }
}
