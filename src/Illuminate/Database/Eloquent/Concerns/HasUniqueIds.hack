namespace Illuminate\Database\Eloquent\Concerns;

trait HasUniqueIds {
    public bool $usesUniqueIds = false;

    abstract public function getAttributes(
    )[]: dict<string, \HackCompat\Scalar>;
    abstract protected function setRawAttribute(
        string $name,
        \HackCompat\Scalar $value,
    )[write_props]: void;

    public function usesUniqueIds(): bool {
        return $this->usesUniqueIds;
    }

    // Fills each unique ID column that is unset, null or empty.
    public function setUniqueIds(): void {
        $attributes = $this->getAttributes();
        foreach ($this->uniqueIds() as $column) {
            $value = $attributes[$column] ?? null;
            if ($value is null || $value === '' || $value === 0) {
                $id = $this->newUniqueId();
                if ($id is nonnull) $this->setRawAttribute($column, $id);
            }
        }
    }

    public function newUniqueId(): ?string {
        return null;
    }

    public function uniqueIds(): vec<string> {
        return vec[];
    }
}
