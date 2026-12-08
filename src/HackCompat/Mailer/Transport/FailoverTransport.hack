namespace HackCompat\Mailer\Transport;

/**
 * Symfony Mailer's FailoverTransport: messages go to the first live
 * transport, moving to the next only when it fails.
 */
final class FailoverTransport extends RoundRobinTransport {
    private ?int $current = null;

    <<__Override>>
    protected function getNextTransport(): ?int {
        $current = $this->current;
        if ($current is null || $this->isTransportDead($current))
            $this->current = parent::getNextTransport();
        return $this->current;
    }

    <<__Override>>
    protected function getInitialCursor(): int {
        return 0;
    }

    <<__Override>>
    protected function getNameSymbol(): string {
        return 'failover';
    }
}
