namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\C;
use type Illuminate\Database\Eloquent\ModelNotFoundException;

trait HasUniqueStringIds {
    abstract public function getKeyName(): string;
    abstract public function getRouteKeyName(): string;
    // A new unique id for the key: a UUID or ULID string.
    abstract public function newUniqueId(): string;
    abstract protected function isValidUniqueId(mixed $value): bool;

    // Laravel sets $usesUniqueIds in an initializer; the trait answers
    // directly here, since Hack models do not run trait initializers.
    public function usesUniqueIds(): bool {
        return true;
    }

    public function uniqueIds(): vec<string> {
        return $this->usesUniqueIds() ? vec[$this->getKeyName()] : vec[];
    }

    // Laravel validates the bound value in resolveRouteBindingQuery. Models
    // here have no implicit route binding, so code binding a route value
    // calls this before querying.
    public function validateRouteBindingValue(
        mixed $value,
        ?string $field = null,
    ): void {
        $column = $field ?? $this->getRouteKeyName();
        if (
            C\contains($this->uniqueIds(), $column) &&
            !$this->isValidUniqueId($value)
        )
            $this->handleInvalidUniqueId($value, $field);
    }

    protected function handleInvalidUniqueId(
        mixed $value,
        ?string $field,
    ): noreturn {
        throw (new ModelNotFoundException())->setModel(
            \get_class($this),
            vec[
                $value is arraykey
                    ? $value
                    : ($value is float ? (string)$value : ''),
            ],
        );
    }
}
