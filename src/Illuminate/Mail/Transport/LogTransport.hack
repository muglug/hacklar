namespace Illuminate\Mail\Transport;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Mailer\{Envelope, SentMessage};
use type HackCompat\Mailer\Transport\TransportInterface;
use type HackCompat\Mime\Email;

final class LogTransport implements TransportInterface {
    // Create a new log transport instance.
    public function __construct(protected \Illuminate\Log\Logger $logger) {}

    public async function send(
        Email $message,
        ?Envelope $envelope = null,
    ): Awaitable<?SentMessage> {
        $sent =
            new SentMessage($message, $envelope ?? Envelope::create($message));
        $string = $sent->toString();
        if (Str\contains($string, 'Content-Type: multipart/')) {
            $boundary = '--'.
                \Illuminate\Support\Str::before(
                    \Illuminate\Support\Str::after($string, 'boundary='),
                    "\r\n",
                ).
                "\r\n";
            $string = Str\join(
                Vec\map(
                    Str\split($string, $boundary),
                    $part ==> $this->decodeQuotedPrintableContent($part),
                ),
                $boundary,
            );
        } else if (
            Str\contains($string, 'Content-Transfer-Encoding: quoted-printable')
        ) {
            $string = $this->decodeQuotedPrintableContent($string);
        }
        $this->logger->debug($string);
        return $sent;
    }

    // Decode the given quoted printable content.
    protected function decodeQuotedPrintableContent(string $part): string {
        if (!Str\contains($part, 'Content-Transfer-Encoding: quoted-printable'))
            return $part;
        $pieces = Str\split($part, "\r\n\r\n", 2);
        if (C\count($pieces) < 2) return $part;
        return
            $pieces[0]."\r\n\r\n".(\quoted_printable_decode($pieces[1]) ?? '');
    }

    // Get the logger for the LogTransport instance.
    public function logger(): \Illuminate\Log\Logger {
        return $this->logger;
    }

    public function __toString(): string {
        return 'log';
    }
}
