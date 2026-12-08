namespace App;

use type Illuminate\Contracts\Auth\Authenticatable;

/**
 * An email-password account: the example's user model over the
 * lara_accounts table, as Laravel's User is over users. It uses Laravel's
 * CanResetPassword and MustVerifyEmail traits and Notifiable's routing,
 * so the password broker and the verification listener send Laravel's
 * ResetPassword and VerifyEmail notifications to its address. The traits
 * cannot read model attributes, so the address and verification time are
 * read from this class, and markEmailAsVerified() writes the row itself.
 */
final class Account
    implements
        Authenticatable,
        \Illuminate\Contracts\Auth\CanResetPassword,
        \Illuminate\Contracts\Auth\MustVerifyEmail {
    use \Illuminate\Auth\Passwords\CanResetPassword;
    use \Illuminate\Auth\MustVerifyEmail;
    use \Illuminate\Notifications\RoutesNotifications;

    public function __construct(
        private \Hacklar\Executor $db,
        public string $email,
        private string $password,
        private ?string $emailVerifiedAt,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAuthIdentifierName(): string {
        return 'email';
    }

    public function getAuthIdentifier(): string {
        return $this->email;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAuthPasswordName(): string {
        return 'password';
    }

    public function getAuthPassword(): string {
        return $this->password;
    }

    public function getEmailForPasswordReset(): string {
        return $this->email;
    }

    public function getEmailForVerification(): string {
        return $this->email;
    }

    public function hasVerifiedEmail(): bool {
        return $this->emailVerifiedAt is nonnull;
    }

    public function markEmailAsVerified(): Awaitable<bool> {
        return $this->setVerifiedAt((string)\gmdate('Y-m-d H:i:s'));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function markEmailAsUnverified(): Awaitable<bool> {
        return $this->setVerifiedAt(null);
    }

    private async function setVerifiedAt(?string $time): Awaitable<bool> {
        $result = await $this->db->execute(
            \Hacklar\Sql::raw('UPDATE lara_accounts SET ')
                ->then(\Hacklar\Writes::assignments(dict[
                    'email_verified_at' => $time,
                    'updated_at' => (string)\gmdate('Y-m-d H:i:s'),
                ]))
                ->then(\Hacklar\Sql::raw(' WHERE email = '))
                ->then(\Hacklar\Sql::value($this->email)),
        );
        $this->emailVerifiedAt = $time;
        return $result['affected'] === 1;
    }

    <<__Override>>
    public function routeNotificationForMail(
        ?\Illuminate\Notifications\Notification $_notification,
    ): string {
        return $this->email;
    }
}
