namespace Illuminate\Contracts\Auth;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract for application password broker factories. */
interface PasswordBrokerFactory<TUser as CanResetPassword> {
    // Get a password broker instance by name.
    public function broker(?string $name = null): PasswordBroker<TUser>;
}
