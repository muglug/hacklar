namespace Illuminate\Support\Testing\Fakes;

use type Illuminate\Contracts\Mail\Mailable;
use type Illuminate\Mail\SentMessage;

/**
 * Laravel's pending mail for MailFake: the mailable, filled with the
 * recipients, goes to the fake.
 */
final class PendingMailFake extends \Illuminate\Mail\PendingMail {
    public function __construct(private MailFake $fake) {
        parent::__construct($fake);
    }

    <<__Override>>
    public function send(Mailable $mailable): Awaitable<?SentMessage> {
        return $this->fake->send($this->fill($mailable));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    <<__Override>>
    public function sendNow(Mailable $mailable): Awaitable<?SentMessage> {
        return $this->fake->sendNow($this->fill($mailable));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    <<__Override>>
    public function queue(Mailable $mailable): Awaitable<?string> {
        return $this->fake->queue($this->fill($mailable));
    }
}
