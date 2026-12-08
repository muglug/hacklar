namespace Illuminate\Validation;

// Laravel's presence verifier over a named database connection.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's presence verifier contract. */
interface DatabasePresenceVerifierInterface extends PresenceVerifierInterface {
    // Set the connection to be used.
    public function setConnection(?string $connection): void;
}
