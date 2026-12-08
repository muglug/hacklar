namespace Illuminate\Contracts\Mail;

interface Factory {
    // Get a mailer instance by name.
    public function mailer(?string $name = null): Mailer;
}
