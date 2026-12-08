namespace App;

use type Illuminate\Mail\Mailables\{Content, Envelope};

/**
 * The account verification, password reset and email change notices: a
 * link and the token to enter if asked. The HTML body renders the
 * account_mail XHP view.
 */
final class AccountMail extends \Illuminate\Mail\Mailable {
    public function __construct(
        private string $email,
        private string $mailSubject,
        private string $url,
        private string $token,
    ) {}

    <<__Override>>
    public function envelope(): Envelope {
        return new Envelope(
            null,
            vec[$this->email],
            vec[],
            vec[],
            vec[],
            $this->mailSubject,
        );
    }

    <<__Override>>
    public function content(): Content {
        return new Content(
            null,
            async $_ ==> await \HackCompat\View\Engines\XhpEngine::renderNode(
                Views\account_mail::document(
                    $this->mailSubject,
                    $this->url,
                    $this->token,
                ),
            ),
            async $_ ==> 'Open '.
                $this->url.
                " within 30 minutes. If asked, enter this code:\n\n".
                $this->token,
        );
    }
}
