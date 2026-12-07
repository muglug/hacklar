namespace Illuminate\Auth;

use type Illuminate\Contracts\Auth\Authenticatable;
use type HackCompat\RawRow;

final class GenericUser implements Authenticatable {
    public function __construct(
        private RawRow $attributes,
        private string $identifier = 'id',
        private string $password = 'password',
    ) {}

    public function getAuthIdentifierName(): string {
        return $this->identifier;
    }

    public function getAuthIdentifier(): string {
        $id = $this->getAttribute($this->identifier);
        invariant(
            $id is arraykey && $id !== '',
            'An authenticated user must have a nonempty identifier',
        );
        return (string)$id;
    }

    public function getAuthPasswordName(): string {
        return $this->password;
    }

    public function getAuthPassword(): ?string {
        $value = $this->getAttribute($this->password);
        return $value is string ? $value : null;
    }

    public function getAttribute(string $name): mixed {
        return $this->attributes[$name] ?? null;
    }
}
