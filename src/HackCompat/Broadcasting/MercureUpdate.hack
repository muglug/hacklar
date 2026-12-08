namespace HackCompat\Broadcasting;

/**
 * Symfony Mercure's Update: the topics an update is published on, its
 * data and whether only subscribers authorized for a topic receive it.
 */
final class MercureUpdate {
    public function __construct(
        private vec<string> $topics,
        private string $data = '',
        private bool $private = false,
    ) {}

    public function getTopics(): vec<string> {
        return $this->topics;
    }

    public function getData(): string {
        return $this->data;
    }

    public function isPrivate(): bool {
        return $this->private;
    }
}
