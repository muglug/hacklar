namespace Illuminate\Contracts\Auth;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications may define their own authenticatable users. */
interface Authenticatable {
    public function getAuthIdentifierName(): string;
    public function getAuthIdentifier(): string;
    public function getAuthPasswordName(): string;
    public function getAuthPassword(): ?string;
}
