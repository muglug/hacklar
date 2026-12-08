namespace App;

use type Illuminate\Auth\Events\{PasswordReset, Registered, Verified};
use type Illuminate\Events\Dispatcher;

/**
 * The account events and their listeners, as a Laravel app's
 * EventServiceProvider registers them. Hack dispatchers are typed to one
 * event, so each event has its own. A registration sends Laravel's
 * verification email (SendEmailVerificationNotification), and a password
 * reset revokes the account's sessions, remembered logins and pending
 * email change, inside the transaction that stores the new password.
 */
final class AccountEvents {
    public Dispatcher<Registered<Account>> $registered;
    public Dispatcher<Verified<Account>> $verified;
    public Dispatcher<PasswordReset<Account>> $passwordReset;

    public function __construct() {
        $this->registered = new Dispatcher<Registered<Account>>();
        $this->registered
            ->listen(
                $event ==> (
                    new \Illuminate\Auth\Listeners\SendEmailVerificationNotification()
                )->handle($event),
            );
        $this->verified = new Dispatcher<Verified<Account>>();
        $this->passwordReset = new Dispatcher<PasswordReset<Account>>();
        $this->passwordReset->listenAtDispatch(
            async ($event, $tx) ==> {
                invariant(
                    $tx is nonnull,
                    'Dispatch PasswordReset in the reset transaction',
                );
                await revokeAccountSessions($tx, $event->user->email);
            },
        );
    }
}
