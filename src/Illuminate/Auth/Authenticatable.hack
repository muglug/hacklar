namespace Illuminate\Auth;

/**
 * Laravel's Authenticatable trait for Eloquent users: the identifier is
 * the model's key and the password its password attribute (named by
 * $authPasswordName), read through the model's attributes where Laravel
 * reads magic properties. A model key is a scalar, returned as a string,
 * since guards identify users by principal string. Remember tokens are
 * kept by Hacklar\BrowserAuth in its own table, so the remember-token
 * methods are not ported.
 */
trait Authenticatable {
    // The column name of the password field using during authentication.
    protected string $authPasswordName = 'password';

    // Supplied by Eloquent\Model: the primary key column.
    abstract public function getKeyName(): string;

    // Supplied by Eloquent\Model: an attribute by column name.
    abstract public function getAttributeByName(string $key): mixed;

    // Get the name of the unique identifier for the user.
    public function getAuthIdentifierName(): string {
        return $this->getKeyName();
    }

    // Get the unique identifier for the user.
    public function getAuthIdentifier(): string {
        $key = $this->getAttributeByName($this->getAuthIdentifierName());
        return $key is null ? '' : (string)($key as arraykey);
    }

    // Get the unique broadcast identifier for the user.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAuthIdentifierForBroadcasting(): string {
        return $this->getAuthIdentifier();
    }

    // Get the name of the password attribute for the user.
    public function getAuthPasswordName(): string {
        return $this->authPasswordName;
    }

    // Get the password for the user.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAuthPassword(): ?string {
        $password = $this->getAttributeByName($this->getAuthPasswordName());
        return $password is string ? $password : null;
    }
}
