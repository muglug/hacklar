namespace HackCompat\Mailer\Transport;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Mailer\{Envelope, SentMessage};
use type HackCompat\Mailer\Exception\TransportException;
use type HackCompat\Mime\Email;

/**
 * Symfony Mailer's RoundRobinTransport: each message goes to the next
 * transport in turn. A transport that fails is skipped for $retryPeriod
 * seconds and the message is tried on the next one.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] FailoverTransport extends it. */
class RoundRobinTransport implements TransportInterface {
    private dict<int, int> $deadTransports = dict[];
    private int $cursor = -1;

    public function __construct(
        private vec<TransportInterface> $transports,
        private int $retryPeriod = 60,
    ) {
        if (C\is_empty($transports)) {
            throw new \InvalidArgumentException(
                \get_class($this).
                ' must have at least one transport configured.',
            );
        }
    }

    public async function send(
        Email $message,
        ?Envelope $envelope = null,
    ): Awaitable<?SentMessage> {
        $errors = vec[];
        $index = $this->getNextTransport();
        while ($index is nonnull) {
            try {
                return
                    await $this->transports[$index]->send($message, $envelope);
            } catch (\Exception $e) {
                $errors[] = $e->getMessage();
                $this->deadTransports[$index] = \time();
            }
            $index = $this->getNextTransport();
        }
        throw new TransportException(
            'All transports failed: '.Str\join($errors, ' | '),
        );
    }

    public function __toString(): string {
        return $this->getNameSymbol().
            '('.
            Str\join(Vec\map($this->transports, $t ==> $t->__toString()), ' ').
            ')';
    }

    protected function getNameSymbol(): string {
        return 'roundrobin';
    }

    // The index of the next live transport, or null when all are dead.
    protected function getNextTransport(): ?int {
        $count = C\count($this->transports);
        if ($this->cursor < 0) $this->cursor = $this->getInitialCursor();
        for ($tried = 0; $tried < $count; $tried++) {
            $index = $this->cursor;
            $this->cursor = $this->moveCursor($this->cursor);
            $died = $this->deadTransports[$index] ?? null;
            if ($died is null) return $index;
            if (\time() - $died >= $this->retryPeriod) {
                unset($this->deadTransports[$index]);
                return $index;
            }
        }
        return null;
    }

    protected function getInitialCursor(): int {
        return \mt_rand(0, C\count($this->transports) - 1);
    }

    protected function moveCursor(int $cursor): int {
        return ($cursor + 1) % C\count($this->transports);
    }

    protected function isTransportDead(int $index): bool {
        return C\contains_key($this->deadTransports, $index);
    }
}
